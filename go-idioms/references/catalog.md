# Go idiom catalog

Each entry: the smell, the idiomatic form, and why. Levels: **M** must fix, **S** should fix,
**N** nit. Where `go vet`, staticcheck or a golangci-lint linter checks it, the checker is named;
cite it instead of restating it. Sources: Effective Go, Go Code Review Comments, Go Proverbs.

## G-ERR: errors

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| G-ERR-01 | M | `_ = f()` or `f()` where `f` returns an error (`errcheck`) | `if err := f(); err != nil { return fmt.Errorf("f: %w", err) }` | The error vanishes and the code carries on with a zero value. |
| G-ERR-02 | M | `defer f.Close()` on a file or writer you wrote to | Check it: a named return and `defer func() { err = errors.Join(err, f.Close()) }()` | Buffered writes can fail at `Close`; the data is lost silently. Read-only closes may be deferred plainly. |
| G-ERR-03 | M | `return err` across a layer with no context | `return fmt.Errorf("load order %d: %w", id, err)` | The log says "no rows" with no hint which query. |
| G-ERR-04 | S | `fmt.Errorf("...: %v", err)` | `%w` | `%v` breaks `errors.Is` and `errors.As` up the stack. |
| G-ERR-05 | M | `err.Error() == "..."`, `strings.Contains(err.Error(), ...)` | `errors.Is(err, ErrNotFound)`, `errors.As(err, &target)` | Messages change; sentinels and types don't. |
| G-ERR-06 | M | `err == sql.ErrNoRows` / `err == io.EOF` on a wrapped error (`errorlint`) | `errors.Is(err, sql.ErrNoRows)` (pgx: `pgx.ErrNoRows`) | `==` misses a wrapped error. |
| G-ERR-07 | S | Error strings capitalised or ending in punctuation (staticcheck ST1005) | `errors.New("order not found")` | They get wrapped: "load: Order not found." reads badly. |
| G-ERR-08 | S | `if err != nil { ... } else { ... }` with the happy path indented | Return early; keep the happy path at the left margin | Go Code Review Comments: indent error flow. |
| G-ERR-09 | S | `err` shadowed with `:=` in an inner scope, outer `err` returned (`govet shadow`) | `=` or a distinct name | The outer function returns `nil` after a failure. |
| G-ERR-10 | S | Logging an error and also returning it | Do one: return it wrapped, and log once at the top (the handler or `ErrorHandler`) | The same failure appears three times in the logs. |

## G-PANIC: panics and Must

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| G-PANIC-01 | M | `panic(...)` outside `main` or package init on constants | Return an error | A panic in a request path kills the request at best, the process at worst. |
| G-PANIC-02 | M | `regexp.MustCompile(x)`, `template.Must(...)`, any `MustX` on input or inside a function body | `regexp.Compile` and handle the error; `Must` only for package-level vars built from constants | `Must` is Go's `unwrap()`. |
| G-PANIC-03 | M | `log.Fatal`, `os.Exit` outside `main` | Return the error to `main` | Skips deferred calls and graceful shutdown. |
| G-PANIC-04 | M | Index or slice on input without a bounds check; type assertion `x.(T)` without `, ok` | `if i < len(s)`, `v, ok := x.(T)` | Out-of-range and failed assertions panic. |
| G-PANIC-05 | M | Write to a nil map; method call on a possibly nil pointer from input | `make(map...)`; check nil at the boundary | Runtime panic. |

## G-CTX: context and deadlines

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| G-CTX-01 | M | `context.Background()` or `context.TODO()` in a request path | The request's context (`c.UserContext()` in Fiber v2, `c.Context()` in v3, `r.Context()` in net/http) | Cancellation and deadlines stop at that line. |
| G-CTX-02 | M | DB, cache, queue or HTTP call without a `ctx` (`Query` instead of `QueryContext`, pgx call without ctx) | Pass `ctx` | No deadline reaches the call. |
| G-CTX-03 | S | `ctx` not the first parameter, or stored in a struct field | `func (s *Service) Load(ctx context.Context, id OrderID)` | Go convention; a stored context outlives its request. |
| G-CTX-04 | M | `context.WithTimeout` / `WithCancel` without `defer cancel()` (`govet lostcancel`) | `ctx, cancel := context.WithTimeout(ctx, loadTimeout); defer cancel()` | Leaks the timer and the context. |
| G-CTX-05 | S | Business data passed through `context.WithValue` | Function parameters; `WithValue` only for request-scoped metadata (trace ID, auth principal) | Hidden, untyped dependencies. |

## G-CONC: goroutines and sharing

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| G-CONC-01 | M | `go func() { ... }()` that nothing waits for, in a request path | `errgroup.WithContext` (if the project uses it), `sync.WaitGroup` (`wg.Go` from 1.25), or the queue for slow work | The error is lost, and the goroutine can outlive the request or the process. |
| G-CONC-02 | M | Goroutine with no way to stop (no `ctx.Done()` case, blocked send on an unbuffered channel) | `select` on `ctx.Done()`; the sender owns and closes the channel | Goroutine leak. |
| G-CONC-03 | M | Map or slice written from several goroutines without a lock | A `sync.Mutex` next to the data it guards, or one owner goroutine | Data race; `go test -race` finds it, production finds it worse. |
| G-CONC-04 | M | Struct containing `sync.Mutex`/`WaitGroup` passed or returned by value (`govet copylocks`) | Pointer receiver and pointer passing | The copy has its own lock. |
| G-CONC-05 | S | Channel used where a mutex is simpler, or a mutex guarding a whole struct "just in case" | Mutex for state, channels for handing off work and signals | "Share memory by communicating" is advice, not a rule. Pick the simpler one. |
| G-CONC-06 | S | Unbounded fan-out: one goroutine per item from input | A worker pool or `errgroup.SetLimit` | Memory and connections are finite. |
| G-CONC-07 | S | `time.Sleep` to wait for another goroutine | A channel, `WaitGroup`, or condition | Slow and still racy. |

## G-TYPE: types, zero values and nil

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| G-TYPE-01 | M | Function returns a typed nil pointer as `error` (`var e *MyErr; return e`) | `return nil` explicitly | A typed nil in an interface is not `== nil`; callers see a failure. |
| G-TYPE-02 | S | `type Status int` with `iota` where zero is a real status | Start at `iota + 1`, or make zero `StatusUnknown`; or `type Status string` with named constants | An unset field silently means the first status. |
| G-TYPE-03 | M | `switch` on a status or role without a `default` that returns an error (`exhaustive`) | Add the `default` | A new or bad value falls through silently. |
| G-TYPE-04 | S | IDs, emails, amounts as bare `int64`/`string` across packages | Named types with a `NewX(...) (X, error)` constructor and unexported fields | Swapped arguments compile; invalid values travel. |
| G-TYPE-05 | M | `float64` for money | Integer minor units, or `shopspring/decimal` | Floats can't represent 0.10. |
| G-TYPE-06 | S | Constructor needed only to set fields to their zero values | Make the zero value useful (`var b bytes.Buffer`, `sync.Mutex{}`) | Effective Go: zero value should be ready to use. |
| G-TYPE-07 | S | Slice built with `append` in a loop of known length | `make([]T, 0, n)` | Repeated reallocation. |
| G-TYPE-08 | N | Returning `nil` vs empty slice inconsistently in JSON responses | Decide once: `[]T{}` where clients need `[]`, not `null` | Clients break on `null`. |
| G-TYPE-09 | S | Struct holding a secret or personal data printed with `%v`/`%+v` or logged whole | `String()`/`LogValue()` that redacts, or log named fields only | Logs leak it. |

## G-IFACE: interfaces

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| G-IFACE-01 | S | Interface with one implementation that isn't a test seam | The concrete type | Indirection with no second user. |
| G-IFACE-02 | S | Interface declared next to its implementation, exported "for mocking" | Declare it in the consuming package, with only the methods it calls | Go interfaces are satisfied implicitly; the consumer owns the contract. |
| G-IFACE-03 | S | Large interface (`Repository` with 15 methods) | Small interfaces per use, often one method | "The bigger the interface, the weaker the abstraction." |
| G-IFACE-04 | S | Constructor returns an interface | Return the concrete type; accept interfaces | Callers keep access to the full type; tests can still substitute. |
| G-IFACE-05 | S | `interface{}`/`any` parameter where the type is known | The concrete type or a generic constraint | Type safety lost for nothing. |

## G-STRUCT: packages and structure

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| G-STRUCT-01 | S | Package-level `var` holding a DB, client, config or cache | Struct fields set in `main` and passed in | Hidden dependencies, tests that interfere. |
| G-STRUCT-02 | S | `init()` that does I/O, reads env or connects | Explicit setup called from `main` | Runs on import, can't return an error, can't be tested. |
| G-STRUCT-03 | S | Packages named `util`, `common`, `helpers`, `base`, `models` | Name by what it provides: `money`, `order`, `postgres` | A grab-bag package grows forever and imports everything. |
| G-STRUCT-04 | S | Name stutter: `order.OrderService`, `user.NewUserRepo` | `order.Service`, `user.NewRepo` | The package name is part of every call. |
| G-STRUCT-05 | S | Embedding a type to reuse code, exposing all its methods | A named field | Embedding makes the embedded API part of yours. |
| G-STRUCT-06 | S | Mixed value and pointer receivers on one type | Pick one; pointer if any method mutates or the type holds a lock | Method sets differ; consistency avoids surprises. |
| G-STRUCT-07 | S | `defer` inside a loop | Move the body into a function, or close explicitly | Defers run at function return; resources pile up. |
| G-STRUCT-08 | N | Literal that means something used inline | A named `const` next to its owner | One place to change, greppable. |

## G-HTTP: HTTP and I/O

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| G-HTTP-01 | M | `http.Get`, `http.Post`, `http.DefaultClient`, `&http.Client{}` without `Timeout` | One shared client with `Timeout` set from a named constant | The default client has no timeout. |
| G-HTTP-02 | M | `resp.Body` not closed, or closed before the error check | `if err != nil { return }` then `defer resp.Body.Close()` | Connection leak. |
| G-HTTP-03 | M | `io.ReadAll` on a body from outside without a cap | `io.LimitReader(r, maxBody)` or `http.MaxBytesReader` | Memory is an input-controlled resource. |
| G-HTTP-04 | M | `http.Server` without `ReadHeaderTimeout` (gosec G112); Fiber app without `ReadTimeout`/`WriteTimeout` | Set them from named constants | Slowloris. |
| G-HTTP-05 | M | `json.Unmarshal`, or Fiber body binding (`c.BodyParser` in v2, `c.Bind().Body` in v3), into a request struct with unknown fields allowed | `json.NewDecoder(r)` with `DisallowUnknownFields()`, then `Validate()` | A typo in a field name is silently ignored. |
| G-HTTP-06 | S | `rows` from a query not closed, or `rows.Err()` unchecked | `defer rows.Close()` and check `rows.Err()` after the loop | Leaked connections; a mid-iteration error looks like the end of data. |

## G-NAME: naming and docs

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| G-NAME-01 | N | `user_id`, `UserId`, `HttpClient`, `parseUrl` | MixedCaps with initialisms in one case: `userID`, `HTTPClient`, `parseURL` | Go Code Review Comments: initialisms. |
| G-NAME-02 | N | `GetName()` getter | `Name()`; setter `SetName()` | Effective Go: getters. |
| G-NAME-03 | N | Receiver named `this`, `self`, or different names on one type | One or two letters, the same on every method | Go convention. |
| G-NAME-04 | N | Long names in small scopes, short names in large ones | `i` in a three-line loop; a descriptive name for a package-level identifier | Name length follows scope. |
| G-NAME-05 | N | Exported identifier without a doc comment starting with its name | `// Load returns the order with the given ID.` | `go doc` and linters expect it. |

## G-TEST: tests

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| G-TEST-01 | S | Copy-pasted test functions differing only in input | One table-driven test with `t.Run(tc.name, ...)`, names carrying the rule ID | Adding a case is one line. |
| G-TEST-02 | M | Test ignores an error from setup (`db, _ := open()`) | `if err != nil { t.Fatalf("open: %v", err) }` | The failure shows up later as a confusing nil dereference. |
| G-TEST-03 | S | Helper that calls `t.Fatal` without `t.Helper()` | Add `t.Helper()` | The failure points at the helper, not the test. |
| G-TEST-04 | S | Assertions that print only "failed" | `t.Errorf("Total() = %d, want %d", got, want)` | Go Code Review Comments: useful test failures. |
| G-TEST-05 | S | `time.Sleep` in a test | Wait on a channel, or `testing/synctest` (1.25+) | Slow and flaky. |
| G-TEST-06 | M | `t.Skip()` with no reason, or a test that can't fail | Fix or delete it | Skipped tests hide bugs. |
| G-TEST-07 | S | Tests not run with `-race` | `go test -race ./...` | Races are invisible otherwise. |

## G-LINT: lint setup

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| G-LINT-01 | M | No `.golangci.yml`, or one that disables a linter the standard in `lints.md` enables | Use the standard config | The other checks lean on it. |
| G-LINT-02 | M | Bare `//nolint`, or `//nolint:x` without a reason (`nolintlint`) | `//nolint:errcheck // Close on a read-only file can't lose data` | A silenced linter is still a problem; the reason is what the reviewer checks. |
| G-LINT-03 | S | `//nolint` used to get past `errcheck`, `forbidigo` or `wrapcheck` in a request path | Handle the error or wrap it | Those are the rules the lint exists for. |

## G-MOD: modern Go

Use `references/versions.md`. A finding here is always **S** or **N**, and only when the `go` line
in `go.mod` allows the newer form.
