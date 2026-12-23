---
name: go-idioms
description: Review Go code for idiomatic style and the dropped errors, leaked goroutines and nil traps that slip past a quick read, and (on request) fix them. Covers error handling (every error checked, %w wrapping, errors.Is/As, no Must on input, no panic in request paths), context and deadlines, goroutine ownership and races, interfaces (small, consumer-side, only when needed), zero values and typed nil, HTTP clients and servers with timeouts, package layout and naming (Effective Go, Go Code Review Comments), modern standard library use for the go.mod version, and table-driven tests. Use when the user asks to "run go-idioms", "is this idiomatic Go", "Go review", "clean up this Go", "check for ignored errors", or invokes /go-idioms.
user-invocable: true
---

# go-idioms

Review Go code the way an experienced Go reviewer would: first for code that drops an error,
leaks a goroutine, races or panics, then for code that works but isn't how Go is written. Explain
each finding in context and fix it when asked.

The idiom catalog, with IDs, the smell, the idiomatic form and why, lives in
`references/catalog.md`. Which standard-library features each Go version allows lives in
`references/versions.md`. The standard golangci-lint config lives in `references/lints.md`.

## Default behavior

- **Report, do not auto-modify.** Apply fixes only when the user passes `--fix` or asks.
- **Default scope is the whole repository.** A path or flag narrows it.
- **The repo's own rules win where they are stricter.** Read `AGENTS.md`, `CLAUDE.md` and any
  `CONTRIBUTING.md` first. If they forbid something this catalog allows, report it.
- **Match the `go` line in `go.mod`.** Don't suggest an API newer than it (see
  `references/versions.md`); do suggest the modern form when the version allows it.

## Invocation

```
/go-idioms                 Review the whole repo, report findings
/go-idioms <path>          Review a package, directory or file
/go-idioms --diff          Review only changed files (PR use)
/go-idioms --staged        Review only staged files
/go-idioms --fix [scope]   Review, then apply fixes (confirm the risky ones, see step 6)
```

## Workflow

### 1. Read the setup
Read `go.mod` (the `go` and `toolchain` lines, the web framework, the database driver), the
`.golangci.yml`, and the package layout. Compare the `.golangci.yml` with the standard one in
`references/lints.md`. A missing config, or one that disables a linter the standard enables, is a
finding of its own (G-LINT-01), because the later checks lean on it. Note whether Fiber is v2 or v3: the request context is
`c.UserContext()` in v2 and `c.Context()` in v3.

### 2. Run the tools
Run these and keep their output. Don't change config to make them pass.

```sh
gofmt -l .                  # must print nothing
go vet ./...
go test -race ./...
golangci-lint run --uniq-by-line=false   # v2, if installed
staticcheck ./...           # if installed and golangci-lint isn't
govulncheck ./...           # if installed
```

If a tool isn't installed, say so and carry on. Never claim a clean run you did not see.

### 3. Run the pre-filter
```sh
scripts/scan.sh [PATH]        # or --diff / --staged
```
Output is `ID \t file:line:text`. It is high-recall and low-precision: it finds `_ =`,
`panic(`, `Must` calls, `context.Background()`, `http.Get`, bare `go func`, `interface{}`,
`ioutil`, `err.Error() ==` and similar. It can't see whether an error is checked two lines later
or a goroutine is waited on elsewhere. Triage each hit in step 4.

### 4. Review in context
Read the code around every hit, then read the files in scope for what no grep finds. Work through
`references/catalog.md` in order:

1. **Errors and panics** (G-ERR, G-PANIC). Every error checked, wrapped with `%w` and context,
   compared with `errors.Is`/`errors.As`. `Must` only on constants at package level. No `panic`
   or `log.Fatal` outside `main`.
2. **Context** (G-CTX). The request context reaches every call, first parameter, with a deadline.
3. **Concurrency** (G-CONC). Every goroutine has an owner that waits and sees its error; nothing
   shared without a lock or a channel; no `sync` value copied.
4. **Types and nil** (G-TYPE). Useful zero values, no typed-nil errors, enums with an invalid zero.
5. **Interfaces and structure** (G-IFACE, G-STRUCT). Small interfaces declared by the consumer,
   only with two implementations or a test seam. No package-level mutable state, no `init()` I/O.
6. **HTTP and I/O** (G-HTTP). Timeouts on clients and servers, bodies closed, sizes capped.
7. **Naming and docs** (G-NAME). MixedCaps, initialisms, no stutter, no `Get` prefix.
8. **Tests** (G-TEST). Table-driven, `t.Run` with the rule ID, `-race`, no sleeps.
9. **Modern Go** (G-MOD). The version-appropriate form from `references/versions.md`.
10. **Lint setup** (G-LINT). The config matches `references/lints.md`; every `//nolint` names a
    linter and says why.

### 5. Report
Lead with one line: how many findings at each level, and whether gofmt, vet, the linters and the
race-enabled tests passed. Then group:

- **Must fix**: drops an error, panics on input, leaks a goroutine, races, or has no timeout.
- **Should fix**: works, but a Go reviewer would send it back.
- **Nit**: style gofmt and vet don't enforce.

For each finding: ID, `file:line`, what is wrong in this code, and the idiomatic version as a short
snippet. Say when the scope was narrowed. Never imply a full review you didn't do.

### 6. Fix (only with `--fix` or when asked)
- Apply mechanical fixes directly: check an ignored error and return it wrapped, `interface{}` to
  `any`, `ioutil` to `io`/`os`, `err.Error() == "..."` to `errors.Is` with a sentinel, add
  `defer resp.Body.Close()`, set a client timeout from a named constant.
- Explain and confirm first anything that changes behaviour or a signature: adding a `ctx`
  parameter, a new sentinel or error type, changing a goroutine's lifetime, replacing a mutex with
  a channel, removing an interface.
- Never add `//nolint`, `_ =`, or a blank-identifier assignment to make a finding go away.
- Re-run step 2 after fixing and show the output.

## Boundaries

- This is a code-quality review. Security issues go to `owasp`, money arithmetic to
  `money-safety`, retries and circuit breakers to `resilience`. Say so when you see one and name
  the skill.
- `go vet` and the linters are the source of truth for what they check. Point at the analyzer
  name instead of restating it.
- Prefer the project's existing patterns over the catalog when both are sound. Consistency inside
  one codebase beats a better idiom used once.

## Resources

- `references/catalog.md`: the idiom catalog with IDs, smells, fixes and reasons.
- `references/versions.md`: standard-library features by Go version, and what each replaces.
- `references/lints.md`: the standard `.golangci.yml` and what it can't check.
- `scripts/scan.sh`: the grep pre-filter.
