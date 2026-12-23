# Standard library by Go version

Read the `go` line in `go.mod`. Suggest a feature only if that version has it. Each version below
was checked against `$GOROOT/api/go1.N.txt`.

| Since | Use | Instead of |
|---|---|---|
| 1.16 | `os.ReadFile`, `os.WriteFile`, `io.ReadAll`, `os.MkdirTemp` | `io/ioutil` (deprecated) |
| 1.18 | `any`; generics for real reuse across types | `interface{}`; copy-pasted functions per type |
| 1.20 | `errors.Join`, multiple `%w` in one `fmt.Errorf` | hand-rolled multi-error types |
| 1.21 | `log/slog` | `log.Printf`, third-party loggers in new code |
| 1.21 | `slices.Contains`, `slices.Sort`, `slices.Index`, `maps.Clone` | hand-written loops and `sort.Slice` |
| 1.21 | built-in `min`, `max`, `clear` | `if a < b` helpers, delete loops |
| 1.21 | `context.WithoutCancel`, `context.AfterFunc`, `context.WithTimeoutCause` | detaching with `context.Background()` and losing values |
| 1.22 | Loop variables are per-iteration | `v := v` copies inside loops (now noise; remove them) |
| 1.22 | `for i := range n` | `for i := 0; i < n; i++` when `i` only counts |
| 1.22 | `cmp.Or(a, b, c)` | chains of `if a == "" { a = b }` |
| 1.23 | Range over functions (`iter.Seq`), `slices.Collect`, `maps.Keys` returning an iterator | building a slice only to range over it |
| 1.24 | `t.Context()` in tests, `b.Loop()` in benchmarks | `context.Background()` in tests, `for i := 0; i < b.N; i++` |
| 1.24 | `omitzero` struct tag | `omitempty` on structs and `time.Time`, where it never omits |
| 1.24 | `os.Root` for file access confined to a directory | `filepath.Join` with a user-supplied name |
| 1.24 | `strings.Lines`, `strings.SplitSeq` | `strings.Split` when you only range over the parts |
| 1.25 | `sync.WaitGroup.Go(f)` | `wg.Add(1); go func() { defer wg.Done(); ... }()` |
| 1.25 | `testing/synctest` for code that uses time and goroutines | `time.Sleep` in tests |
| 1.26 | `errors.AsType[*MyErr](err)` | `var e *MyErr; errors.As(err, &e)` |

A feature newer than `go.mod` is a finding only if the code already uses it (the build will tell
you). Raising the `go` line is a dependency change: suggest it, don't make it.
