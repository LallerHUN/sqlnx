# Roadmap

What is planned, what has to be decided before 1.0, and what was set aside. What shipped is in
[CHANGELOG.md](../CHANGELOG.md); why things are the way they are is in [decisions.md](decisions.md). Edit this file as
the plan changes; move an item out when it ships (to the changelog) or is decided (to decisions.md).

Every item is judged by the [design goal](decisions.md#design-goal): easy to pick up, difficult to misuse.

## Next: 0.9.0

Misuse holes found by the review of 0.5.0-0.7.0 (2026-11-26), still open:

- **Derived structs inherit their base's fields.** `sqlnx_fields(const T*)` is found through the derived-to-base
  pointer conversion, so `struct derived : base` with `SQLNX_FIELDS(base, ...)` reads as a `base` record and leaves
  its own members empty. Fix: look the list up through a tag type with no conversions; this changes the signature of
  a hand-written `sqlnx_fields`.
- **Dangling views from `statement::first<T>()` and `begin()`.** `statement::first()` has no `&&` overload rejecting
  views, as `results::first()` has, and `results::begin()` / `rows::begin()` are not `&`-qualified, so
  `db.query<T>(sql).begin()` points into a destroyed object.
- **Hand-written records with views.** `record_traits<T>::reads_view` is opt-in; a `read` that builds a record from
  `string_view` columns without declaring it dangles in `all()` and `next()`. Fix: `record_builder::build<T>()`
  knows the column types and can require the declaration.
- **`record_binder::done()` counts binds, not parameters.** Binding the same name twice satisfies the count and
  leaves another parameter NULL. Fix: track which parameters were bound.

New features:

- Busy handler, authorizer and WAL hook (the other hooks shipped in 0.4.0).

## Before 1.0: to decide

- **`results` re-runs write statements.** Every use of a `results` runs its statement again, so
  `INSERT ... RETURNING` read with `first()` twice inserts twice. Reject a second run of a statement that is not
  read-only, or document it on `query()`.
- **A named `results` keeps its read transaction after `first()`.** `auto r = db.query<int>(...); r.first();` keeps
  the statement running while `r` lives, so a later `DROP TABLE` fails as locked. Reset after `first()` for non-view
  types, or document it.
- **`execute(sql)` versus `execute(sql, args...)`.** The argument count switches between a script (any number of
  statements, no parameter check) and one cached statement, so `db.execute("DELETE FROM t WHERE n = ?")` with the
  argument forgotten runs with NULL and succeeds. A separate name for scripts (`execute_script`) would close it.
- **A threading rule.** The statement cache is unsynchronized, and nothing says which objects may be used from which
  thread. Either document "one thread at a time per database, its results included" or lock the cache.
- **Usability smoke test.** The maintainer plans to try the whole API by hand, as a new user would, before 1.0.

Lower priority, from the same review:

- Native escape hatches (`native_connection()`, `native_statement()`) can leave the statement cache and the record
  column lookups describing a connection or statement that was replaced. Document it, or drop the caches when the
  handle changes.
- The record column lookup key (`type_key<T>::id`) could in theory hit falsely after a plugin is unloaded and
  reloaded at the same address; checking the cached size as well closes it cheaply.

## Set aside

- **A query builder** (`db.select(...).from(...).where(...)`), raised 2026-11-25: a big topic, prone to injection
  with string `where()`, and it would need typed tables to add safety. If ever, an optional header or a separate
  library after 1.0.
- **Other databases.** The `sqlnx::sqlite` namespace leaves room for siblings (an ODBC backend could reach SQL Server,
  Oracle and others). An idea, not a plan: a second backend would share only the core (open, prepare, bind, query,
  records, transactions). Nothing is built for it before someone asks.
- **C++26 reflection** could make `SQLNX_FIELDS` optional for plain structs, once compilers have it.
