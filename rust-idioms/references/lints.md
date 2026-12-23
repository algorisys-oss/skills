# Standard Rust lint setup

This is the Algorisys company standard (from `AGENTS.md` in
[dev-exp](https://github.com/Algorisys-Technologies/dev-exp)). Check a workspace against it in
step 1. A repo with its own stricter setup keeps it.

## Workspace `Cargo.toml`

Every member crate also needs `[lints] workspace = true`.

```toml
[workspace.lints.rust]
unsafe_code = "forbid"

[workspace.lints.clippy]
all = { level = "deny", priority = -1 }
unwrap_used = "deny"                      # everywhere, tests too; return the error with `?`
expect_used = "deny"
panic = "deny"
todo = "deny"
unimplemented = "deny"
unreachable = "deny"
indexing_slicing = "deny"                 # v[i] panics; use .get(i) and handle None
string_slice = "deny"                     # &s[a..b] panics inside a UTF-8 character
let_underscore_must_use = "deny"          # `let _ = save()` throws the error away
cast_possible_truncation = "deny"         # `as` silently truncates, wraps or loses sign;
cast_possible_wrap = "deny"               # use TryFrom and handle the error
cast_sign_loss = "deny"
cast_precision_loss = "deny"
wildcard_enum_match_arm = "deny"          # `_ =>` hides a new variant from the compiler
dbg_macro = "deny"
print_stdout = "deny"                     # log with `tracing`
print_stderr = "deny"
mem_forget = "deny"
exit = "deny"                             # return from main so destructors and shutdown run
allow_attributes = "deny"                 # use #[expect], which fails once it's no longer needed
allow_attributes_without_reason = "deny"

[profile.release]
overflow-checks = true                    # overflow panics (and becomes a 500) instead of wrapping
```

## `clippy.toml` (workspace root)

```toml
# Rust repos: copy into the root of the Cargo workspace. See "Rust + axum" in AGENTS.md.
# Tests may index and print. Nothing may unwrap(), expect() or panic!(), tests included:
# tests return Result and use `?` (assert! and assert_eq! are fine).
allow-indexing-slicing-in-tests = true
allow-dbg-in-tests = true
allow-print-in-tests = true
```

## Why `unwrap_used` and `expect_used` are `deny`, not `forbid`

`forbid` would also block `#[expect(clippy::unwrap_used)]`, which is what we want. But
`#[tokio::test]` expands to code carrying `#[allow(clippy::expect_used)]`, and rustc rejects an
`allow` under `forbid` (E0453), so every async test would fail to build. The lints stay `deny`,
and the review treats any `#[expect]` or `#[allow]` for them as a finding (R-PANIC-06). A quick
check:

```sh
grep -rnE "clippy::(unwrap_used|expect_used)|allow-(unwrap|expect)-in-tests|(unwrap|expect)_used *= *\"(allow|warn)\"" \
  --include='*.rs' --include=Cargo.toml --include=clippy.toml .   # must be empty
```

## Escape hatch for the other lints

`#[expect(clippy::<lint>, reason = "<why this can't fail>")]` on the smallest item that needs it.
Never `#[allow]`, never a crate-level `#![allow]`, never a relaxed setting in `Cargo.toml` or
`clippy.toml`.
