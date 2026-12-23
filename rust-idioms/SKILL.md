---
name: rust-idioms
description: Review Rust code for idiomatic style and the panics, lossy casts and dropped errors that slip past a quick read, and (on request) fix them. Covers error handling (no unwrap/expect anywhere, tests included; thiserror at boundaries, ? with context), ownership and borrowing (needless clone, &String/&Vec params, owned vs borrowed returns), types (newtypes, enums over bools and strings, exhaustive matches, TryFrom over as), iterators, traits and generics, async on tokio (blocking calls, locks across .await, unowned spawns), modules and visibility, naming, tests and the workspace lint block. Use when the user asks to "run rust-idioms", "is this idiomatic Rust", "Rust review", "clean up this Rust", "check for unwraps", or invokes /rust-idioms.
user-invocable: true
---

# rust-idioms

Review Rust code the way an experienced Rust reviewer would: first for code that can panic, lose
data or drop an error, then for code that works but fights the language. Explain each finding in
context and fix it when asked.

The idiom catalog, with IDs, the smell, the idiomatic form and why, lives in
`references/catalog.md`. The standard workspace lint block and `clippy.toml` live in
`references/lints.md`.

## Default behavior

- **Report, do not auto-modify.** Apply fixes only when the user passes `--fix` or asks.
- **Default scope is the whole repository.** A path or flag narrows it.
- **The repo's own rules win where they are stricter.** Read `AGENTS.md`, `CLAUDE.md` and any
  `CONTRIBUTING.md` first. If they forbid something this catalog allows, report it.

## Invocation

```
/rust-idioms                 Review the whole repo, report findings
/rust-idioms <path>          Review a crate, directory or file
/rust-idioms --diff          Review only changed files (PR use)
/rust-idioms --staged        Review only staged files
/rust-idioms --fix [scope]   Review, then apply fixes (confirm the risky ones, see step 6)
```

## Workflow

### 1. Read the setup
Read `Cargo.toml` (workspace and members), `rust-toolchain.toml`, `clippy.toml`, `deny.toml` and
the edition. Note the async runtime, the web framework and the error crates in use. Check whether
the workspace carries the lint block in `references/lints.md`. A missing block, or one that has
been relaxed, is a finding of its own (R-LINT-01), because every later check depends on it.

### 2. Run the tools
Run these and keep their output. Don't change config to make them pass.

```sh
cargo fmt --all --check
cargo clippy --workspace --all-targets --all-features --locked -- -D warnings
cargo clippy --workspace --all-targets --all-features --locked -- -W clippy::pedantic   # advisory
cargo test --workspace --all-features --locked
```

If a command can't run (no toolchain, offline, missing system library), say which and carry on
with the rest. Never claim a clean clippy run you did not see.

### 3. Run the pre-filter
```sh
scripts/scan.sh [PATH]        # or --diff / --staged
```
Output is `ID \t file:line:text`. It is high-recall and low-precision: it finds `unwrap()`,
`expect(`, `as` casts, `let _ =`, `#[allow`, `unsafe`, `static mut`, blocking calls in async
files, `.clone()` and similar. It cannot tell whether a clone is needed or a cast is lossless.
Triage each hit in step 4.

### 4. Review in context
Read the code around every hit, then read the files in scope for what no grep finds. Work through
`references/catalog.md` in order:

1. **Panics and data loss** (R-PANIC, R-CAST, R-ERR-01..03). `unwrap()` and `expect()` are
   findings everywhere, tests included: the fix is `?`, `ok_or`, or `let ... else` that returns an
   error. A test returns `Result<(), Box<dyn std::error::Error>>` and uses `ok_or("why")?`.
2. **Errors** (R-ERR). One error enum per crate boundary, context on every `?` that crosses a
   layer, no `anyhow` in libraries, no stringly errors.
3. **Types** (R-TYPE). Newtypes for IDs and money, enums instead of bools and strings, no `_` arm on
   our own enums, `TryFrom` over `as`.
4. **Ownership** (R-OWN). Borrow in parameters, clone only where ownership is really needed.
5. **Async** (R-ASYNC). Nothing blocking on the runtime, no sync lock across `.await`, every spawn
   owned, cancellation safety.
6. **Structure** (R-STRUCT). Traits only with two implementations or a test seam, no
   `macro_rules!` in application code, small public surface.
7. **Naming and docs** (R-NAME). Rust API Guidelines naming, `///` on public items.
8. **Tests** (R-TEST). Named after the behaviour, `?` instead of `unwrap()`, no sleeps.

### 5. Report
Lead with one line: how many findings at each level, and whether fmt, clippy and tests passed.
Then group:

- **Must fix**: can panic, truncate, wrap, lose an error or block the runtime.
- **Should fix**: works, but a Rust reviewer would send it back.
- **Nit**: style the formatter and clippy don't enforce.

For each finding: ID, `file:line`, what is wrong in this code, and the idiomatic version as a short
snippet. Say when the scope was narrowed. Never imply a full review you didn't do.

### 6. Fix (only with `--fix` or when asked)
- Apply mechanical fixes directly: `unwrap()` to `?` where the function already returns a
  compatible `Result`, `&String` to `&str`, `as` to `try_from` with the error mapped, a missing
  `#[serde(deny_unknown_fields)]`, iterator rewrites with the same output.
- Explain and confirm first anything that changes behaviour or a signature: a new error variant,
  a public function's return type, making a function `async`, replacing a lock, moving work to
  `spawn_blocking`.
- Never add `#[allow]`, an `#[expect]` for `unwrap_used` or `expect_used`, or relax a lint to make
  a finding go away.
- Re-run step 2 after fixing and show the output.

## Boundaries

- This is a code-quality review. Security issues go to `owasp`, money arithmetic to
  `money-safety`, timeouts and retries to `resilience`. Say so when you see one and name the skill.
- `clippy` is the source of truth for anything it lints. Don't restate a clippy warning as your
  own finding; point at the lint name.
- Prefer the project's existing patterns over the catalog when both are sound. Consistency inside
  one codebase beats a better idiom used once.

## Resources

- `references/catalog.md`: the idiom catalog with IDs, smells, fixes and reasons.
- `references/lints.md`: the workspace lint block and `clippy.toml`, and why each lint is there.
- `scripts/scan.sh`: the grep pre-filter.
