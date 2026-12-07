# Runs the Windows MSVC jobs of .github/workflows/ci.yml locally, against the working tree as it is (uncommitted
# changes included), with the compiler, CMake, Ninja and clang-format that ship with Visual Studio. Build directories
# are kept between runs, so later runs only rebuild what changed. The Windows counterpart of tools/check.sh.
#
#   powershell -ExecutionPolicy Bypass -File tools\check-msvc.ps1                  all jobs
#   powershell -ExecutionPolicy Bypass -File tools\check-msvc.ps1 msvc14 format    the named jobs only
#   powershell -ExecutionPolicy Bypass -File tools\check-msvc.ps1 --list           the job names
#
# Needs Visual Studio 2022 or newer with the C++ workload ("C++ CMake tools" and "C++ Clang tools" for CMake, Ninja
# and clang-format); the newest installation is used. SQLNX_VS sets another installation folder. SQLNX_CHECK_DIR sets
# where the build directories go (default: build\msvc in the repository; build\ is ignored by git).
# Written for Windows PowerShell 5.1, which every Windows has; PowerShell 7 runs it too.

$ErrorActionPreference = 'Continue'
Set-StrictMode -Version 2

$root = Split-Path -Parent $PSScriptRoot
$work = if ($env:SQLNX_CHECK_DIR) { $env:SQLNX_CHECK_DIR } else { Join-Path $root 'build\msvc' }

# The same names as in ci.yml, shortened; msvc23 has no CI job, it is the C++23 build with exceptions
$allJobs = @(
    'msvc-debug', 'msvc-release', 'msvc14', 'msvc23',
    'msvc-noexc17', 'msvc-noexc23',
    'install-msvc',
    'format'
)

# MSVC's default flags with /EHsc replaced, as in ci.yml
$noExceptions = '-DCMAKE_CXX_FLAGS=/DWIN32 /D_WINDOWS /EHs-c- /D_HAS_EXCEPTIONS=0'

if ($args.Count -gt 0 -and $args[0] -eq '--list')
{
    $allJobs
    exit 0
}

# --- Visual Studio ----------------------------------------------------------------------------------------------------

function Find-VisualStudio
{
    if ($env:SQLNX_VS)
    {
        return $env:SQLNX_VS
    }
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path $vswhere))
    {
        return $null
    }
    # -prerelease too, so a preview of a new Visual Studio counts
    $found = & $vswhere -latest -prerelease -products * `
        -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    return $found | Select-Object -First 1
}

# Imports the environment of vcvars64.bat into this process, so Ninja builds with cl.exe and finds the SDK
function Import-VcVars([string]$vs)
{
    $vcvars = Join-Path $vs 'VC\Auxiliary\Build\vcvars64.bat'
    $lines = & cmd.exe /c "call `"$vcvars`" >nul 2>&1 && set"
    if ($LASTEXITCODE -ne 0)
    {
        return $false
    }
    foreach ($line in $lines)
    {
        $eq = $line.IndexOf('=')
        if ($eq -gt 0)
        {
            [Environment]::SetEnvironmentVariable($line.Substring(0, $eq), $line.Substring($eq + 1), 'Process')
        }
    }
    return $true
}

$vs = Find-VisualStudio
if (-not $vs -or -not (Test-Path $vs))
{
    Write-Output 'Visual Studio with the C++ workload not found (vswhere); SQLNX_VS sets its folder.'
    exit 2
}
$cmakeBin = Join-Path $vs 'Common7\IDE\CommonExtensions\Microsoft\CMake'
$cmake = Join-Path $cmakeBin 'CMake\bin\cmake.exe'
$ctest = Join-Path $cmakeBin 'CMake\bin\ctest.exe'
$ninja = Join-Path $cmakeBin 'Ninja\ninja.exe'
$clangFormat = Join-Path $vs 'VC\Tools\Llvm\x64\bin\clang-format.exe'

Write-Output "Visual Studio: $vs"
if (-not (Import-VcVars $vs))
{
    Write-Output 'vcvars64.bat failed'
    exit 2
}

# --- Jobs -------------------------------------------------------------------------------------------------------------

# Runs a program, appending its output to $script:log; returns whether it exited with 0
function Invoke-Logged
{
    $program = $args[0]
    $rest = @($args | Select-Object -Skip 1)
    Add-Content -Path $script:log -Value "> $program $($rest -join ' ')" -Encoding UTF8
    # "$_" turns the stderr lines (error records in Windows PowerShell) back into plain text
    & $program @rest 2>&1 | ForEach-Object { "$_" } | Add-Content -Path $script:log -Encoding UTF8
    return $LASTEXITCODE -eq 0
}

# A build job from ci.yml: configure, build and test
function Invoke-Build([string]$job, [string]$type, [string]$std, [string[]]$extra)
{
    $dir = Join-Path $work $job
    $configure = @(
        '-S', $root, '-B', $dir, '-G', 'Ninja', "-DCMAKE_MAKE_PROGRAM=$ninja",
        "-DCMAKE_BUILD_TYPE=$type",
        "-DCMAKE_CXX_STANDARD=$std",
        '-DCMAKE_CXX_STANDARD_REQUIRED=ON',
        '-DSQLNX_WARNINGS_AS_ERRORS=ON'
    ) + $extra
    return (Invoke-Logged $cmake @configure) -and
        (Invoke-Logged $cmake '--build' $dir '--parallel') -and
        (Invoke-Logged $ctest '--test-dir' $dir '--output-on-failure')
}

# The install job from ci.yml: install sqlnx, then build and run tests\install against the installed package
function Invoke-Install([string]$job)
{
    $dir = Join-Path $work $job
    $prefix = Join-Path $dir 'prefix'
    if (Test-Path $prefix)
    {
        Remove-Item -Recurse -Force $prefix
    }
    # Arguments starting with '-' are quoted, so PowerShell passes them on instead of reading them as parameters
    $generator = @('-G', 'Ninja', "-DCMAKE_MAKE_PROGRAM=$ninja", '-DCMAKE_BUILD_TYPE=Release')
    return (Invoke-Logged $cmake '-S' $root '-B' "$dir\build" @generator `
            '-DSQLNX_BUILD_TESTS=OFF' '-DSQLNX_BUILD_EXAMPLES=OFF') -and
        (Invoke-Logged $cmake '--build' "$dir\build" '--parallel') -and
        (Invoke-Logged $cmake '--install' "$dir\build" '--prefix' $prefix) -and
        (Invoke-Logged $cmake '-S' "$root\tests\install" '-B' "$dir\consumer" @generator "-DCMAKE_PREFIX_PATH=$prefix") -and
        (Invoke-Logged $cmake '--build' "$dir\consumer") -and
        (Invoke-Logged $ctest '--test-dir' "$dir\consumer" '--output-on-failure')
}

# The format job: clang-format --dry-run --Werror over the tracked and new C++ files
function Invoke-Format
{
    if (-not (Test-Path $clangFormat))
    {
        Add-Content -Path $script:log -Value "clang-format not found: $clangFormat" -Encoding UTF8
        return $false
    }
    $version = & $clangFormat '--version'
    Add-Content -Path $script:log -Value $version -Encoding UTF8
    if ($version -notmatch ' 22\.1\.3')
    {
        Add-Content -Path $script:log -Encoding UTF8 `
            -Value 'warning: CI uses clang-format 22.1.3, other versions can format differently'
    }
    # Tracked and new files, so a file not yet added is checked too
    $files = @(& git -C $root ls-files --cached --others --exclude-standard '*.hpp' '*.cpp' '*.h')
    Push-Location $root
    try
    {
        return Invoke-Logged $clangFormat '--dry-run' '--Werror' @files
    }
    finally
    {
        Pop-Location
    }
}

function Invoke-Job([string]$job)
{
    switch ($job)
    {
        'msvc-debug' { return Invoke-Build $job Debug 17 @() }
        'msvc-release' { return Invoke-Build $job Release 17 @() }
        'msvc14' { return Invoke-Build $job Release 14 @() }
        'msvc23' { return Invoke-Build $job Release 23 @() }
        'msvc-noexc17' { return Invoke-Build $job Release 17 @($noExceptions) }
        'msvc-noexc23' { return Invoke-Build $job Release 23 @($noExceptions) }
        'install-msvc' { return Invoke-Install $job }
        'format' { return Invoke-Format }
        default
        {
            Add-Content -Path $script:log -Value "unknown job: $job (--list shows the names)" -Encoding UTF8
            return $false
        }
    }
}

# --- Main -------------------------------------------------------------------------------------------------------------

# @() around the if: as an expression it would turn a single job name into a string
$jobs = @(if ($args.Count -gt 0) { $args } else { $allJobs })

New-Item -ItemType Directory -Force -Path $work | Out-Null
$failed = @()
foreach ($job in $jobs)
{
    Write-Output ''
    Write-Output "=== $job"
    $script:log = Join-Path $work "$job.log"
    New-Item -ItemType File -Force -Path $script:log | Out-Null
    if (Invoke-Job $job)
    {
        Write-Output 'passed'
    }
    else
    {
        $failed += $job
        Get-Content $script:log -Tail 40
        Write-Output "FAILED (full log: $script:log)"
    }
}

Write-Output ''
if ($failed.Count -eq 0)
{
    Write-Output "All $($jobs.Count) jobs passed."
    exit 0
}
Write-Output "$($failed.Count) of $($jobs.Count) jobs failed: $($failed -join ' ')"
exit 1
