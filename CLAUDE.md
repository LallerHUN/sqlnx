# sqlnx: notes for Claude Code sessions

Short pointers for anyone (human or Claude) picking up the work. What the library is and how to use it: README.md.
How to build, the code rules and the release steps: CONTRIBUTING.md. This file adds the local setup and the traps.

## Checking a change

- **Linux jobs** (GCC, Clang sanitizers, no-exceptions, system SQLite, install, clang-format): `tools/check.sh` in
  WSL. From PowerShell: `wsl --cd /mnt/c/Work/sqlitexx -e bash tools/check.sh [jobs]` (`--list` shows the names).
  From Git Bash, prefix `MSYS_NO_PATHCONV=1`, or Git Bash rewrites the `/mnt/c/...` path. Builds go to
  `~/.cache/sqlnx-check` inside WSL, one folder and one log per job.
- **MSVC jobs** (C++14, 17, 23, Debug and Release, no-exceptions, install, clang-format):
  `powershell -ExecutionPolicy Bypass -File tools\check-msvc.ps1 [jobs]` (`--list` shows the names). It finds Visual
  Studio with vswhere and uses its compiler, CMake, Ninja and clang-format; builds and logs go to `build\msvc\<job>`.
  The bypass is needed because the execution policy is the default (Restricted) on this PC.
- **API reference**: `tools/docs.sh` in WSL, into `build/docs/html`; a Doxygen warning fails it, as in CI:
  `wsl --cd /mnt/c/Work/sqlitexx -e bash -c 'DOXYGEN=~/.local/opt/doxygen-1.15.0/bin/doxygen tools/docs.sh'`.
- Keep every build, log and draft (PR bodies, release notes) under `build\` (ignored by git), never in TEMP or a
  session scratchpad: those are lost between sessions, and the tools then get rebuilt from scratch.

## Local environment (this PC)

- Visual Studio 2026 (`%ProgramFiles%\Microsoft Visual Studio\18\Community`; 2022 is installed too). Under it:
  CMake 4.3 in `Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin`, Ninja in `...\CMake\Ninja`, clang-format
  22.1.3 (the version CI pins) in `VC\Tools\Llvm\x64\bin`. None of them is on the PATH; `tools\check-msvc.ps1` finds
  them.
- WSL: Ubuntu 26.04 with gcc, clang, cmake, ninja from apt; clang-format 22.1.3 from pipx in `~/.local/bin`; Doxygen
  1.15.0 (the version CI uses) in `~/.local/opt/doxygen-1.15.0/bin`, not on the PATH.
- `gh` is installed and signed in as the repository owner.
- The local folder is still `C:\Work\sqlitexx`, from before the rename to sqlnx (0.8.0).

## Files and line endings

- Every text file is LF, in the repository and the working tree (`.gitattributes`: `* text=auto eol=lf`; `.bat` and
  `.cmd` stay CRLF). Keep it that way: write files with an editor or the Write/Edit tools, not with shell heredocs,
  `sed -i` or `echo` (they ate backslashes, wrote NUL bytes and mixed line endings before).
- Format C++ with clang-format 22.1.3 (`tools\check-msvc.ps1 format` or `tools/check.sh format` check it).
  `.clang-format` has `NamespaceIndentation: Inner`: in `namespace sqlnx { namespace sqlite {` only the inner
  namespace's body is indented, so code in `sqlnx::sqlite` starts four spaces in. The rename (910eba4) re-indented
  and moved every file, so `git blame` stops there: for older history use
  `git blame 910eba4^ -- include/sqlitexx/<file>` (the old paths).

## Branches and releases

Work goes on `<kind>/<topic>` branches (`feature`, `fix`, `docs`, `ci`, `refactor`) from `develop`, one concern per
pull request, merged with a merge commit once CI is green and only when the maintainer says so. Users can see a
change? Then it adds a line to `## [Unreleased]` in CHANGELOG.md. Releases go `develop` -> `release/vX.Y.Z` -> pull
request into `main` (notes reviewed before the merge) -> annotated tag and GitHub release -> pull request back into
`develop` -> delete the branch on both sides. CONTRIBUTING.md "Branches and releases" has the full steps, patch
releases and `support/X.Y`.

## Where decisions live

- What shipped and when: CHANGELOG.md. The rules a contributor must follow: CONTRIBUTING.md.
- What is planned, open before 1.0 or set aside: `docs/roadmap.md`. Move an item out when it ships or is decided.
- Why things are as they are, with dates: `docs/decisions.md`. A decision taken in a session goes there before the
  session ends; a reversed one gets a new entry. Check it before reopening a question.
- The guiding goal: easy to pick up, difficult to misuse; prefer a compile error over a documented rule.
