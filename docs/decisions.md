# Decisions

The design decisions behind sqlnx, newest last, each with its date, its reason and what it rules out. Add an entry
when a decision is taken; when one is reversed, add a new entry that says so rather than editing the old one. Open
questions and plans are in [roadmap.md](roadmap.md); the rules contributors follow are in
[CONTRIBUTING.md](../CONTRIBUTING.md).

## Design goal

**2026-11-25.** SQLite is well established, so sqlnx does not aim for new features; it aims to be easy to pick up and
difficult to misuse. Its value over other wrappers is in how it behaves: errors as values, `noexcept`, safe callback
lifetimes. Every API proposal is judged by both halves: can a newcomer guess it from one sample, and does the wrong
use fail to compile or fail loudly? A compile-time rejection (`static_assert`, `[[nodiscard]]`) beats a documented
rule.

## Foundations (2026-11-23)

- **Errors are values.** Functions that can fail return `expected<T, error>` (`std::expected` from C++23, a backport
  before). sqlnx never throws, and CI builds it with exceptions disabled.
- **C++11 to C++23.** Library code, tests and examples are C++11; the choice between a standard type and its backport
  never changes between translation units of one program.
- **SQLite linked statically by default**: the pinned amalgamation is downloaded and built, so every user gets the
  same, known SQLite. `SQLNX_USE_SYSTEM_SQLITE=ON` uses an installed SQLite (3.37 or newer) instead, for packagers
  and applications that already have one: two SQLite copies in one process can corrupt databases on POSIX.
- **Two layers**: a thin `native` layer, one-to-one with the C API with RAII handles, and the typed layer on top.
- **Layout**: the usual open-source `include/` and `src/`.
- **Formatting is the tool's**: `.clang-format` decides, so trailing commas rather than leading ones (clang-format
  cannot produce leading commas), and every declaration with two or more parameters breaks one per line, so all
  functions look alike when browsing.

## Typed layer

- **2026-11-25: out of memory is an error too.** With exceptions enabled, sqlnx catches `std::bad_alloc` where it
  allocates and returns `primary_code::nomem`, so the API can be `noexcept` honestly.
- **2026-11-25: `[[nodiscard]]` on the public functions returning `expected`**, from C++17; before it, Clang's
  `warn_unused_result`. Not GCC's: no cast to void silences it.
- **2026-11-25: `native::result` is not `[[nodiscard]]`.** The native layer is for doing everything by hand, as in the
  C API, so handling its results is up to its user.
- **2026-11-25: `query` gets data, `prepare` is mechanics.** `db.query<T...>(sql, args...)` returns `results`, run
  again on every use; `execute(sql, args...)` runs SQL whose rows are not wanted. A `query_row` was built and dropped:
  `db.first<T>` read as "the first column".
- **2026-11-25: `all()` and `next()` never take view types**: a vector of views would dangle.
- **2026-11-26: records read by column name.** `SQLNX_FIELDS` maps fields to columns by name; extra columns are
  ignored, a field without a column is an error. `record_traits<T>` is the record-sized counterpart of
  `value_traits<T>`, for types that cannot use the macro.
- **2026-11-26: a statement cache for `query` and `execute(sql, args...)`**: least recently used, 16 statements by
  default, at most two idle copies of one SQL text. `prepare()` is never cached: a statement from `prepare()` is the
  caller's own.
- **2026-11-28: arguments bound in order must match the parameters one for one.** Too few used to leave the rest
  NULL silently. `statement::bind` is strict too; `bind_at` and `bind_named` bind some parameters only.

## Name and namespaces (2026-11-28)

- **sqlnx** ("SQL, noexcept"): about ten other C++ SQLite wrappers are called sqlitexx. Everything SQLite-specific is
  in `sqlnx::sqlite`, which leaves room for other databases under `sqlnx`; the field list for records (`sqlnx::field`,
  `sqlnx::fields`, `SQLNX_FIELDS`) does not depend on a database and lives in `sqlnx`.
- Macros: `SQLNX_` for project-wide ones, `SQLNX_SQLITE_` for SQLite-only ones and include guards.
- Binding record fields in struct order (for databases without named parameters) was rejected: a reordered struct
  would bind silently wrong.
- The nested namespace is indented one level (`NamespaceIndentation: Inner`); the rename re-indented every file.

## Process

- **2026-11-23: pull requests into `develop`, merge commits, `main` holds tagged releases only.** The merge is always
  a person's decision, never automatic: missing API has been spotted in the last look before a merge.
- **2026-11-26: a release is reviewed before it reaches `main`.** The release notes are written while the release
  pull request's CI runs and reviewed with it; then merge, tag and publish follow one another, so `main` never holds
  an untagged commit (CONTRIBUTING.md "Making a release").
- **2026-11-28: the rename shipped on its own minor version (0.8.0)** instead of waiting for the planned 0.8.0
  contents, which moved to 0.9.0.
