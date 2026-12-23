# Standard golangci-lint setup

This is the Algorisys company standard `.golangci.yml` (from
[dev-exp](https://github.com/Algorisys-Technologies/dev-exp)), for golangci-lint v2. It goes in the
Go module root, next to `go.mod`. Check a repo against it in step 1. A repo with its own stricter
setup keeps it.

```yaml
# Go repos: copy into the Go module root (next to go.mod). See "Go + Fiber" in AGENTS.md.
# Written for golangci-lint v2. Don't relax a linter here to get a change through; a
# //nolint needs the linter's name and a reason, and the reviewer sees each one.
version: "2"

linters:
  default: standard            # errcheck, govet, ineffassign, staticcheck, unused
  enable:
    - bodyclose                # resp.Body closed
    - containedctx             # no context.Context in struct fields
    - contextcheck             # the caller's ctx is passed on, not a fresh one
    - copyloopvar              # no `v := v` copies (Go 1.22+)
    - errname                  # sentinels are ErrX, error types are XError
    - errorlint                # %w, errors.Is and errors.As, never == or a type switch
    - exhaustive               # a switch on our own enum type covers it or has a default
    - fatcontext               # no context growing inside a loop
    - forbidigo                # see the list below
    - gochecknoglobals         # no package-level mutable state
    - gochecknoinits           # no init()
    - gosec                    # includes G112: http.Server without ReadHeaderTimeout
    - intrange                 # for i := range n (Go 1.22+)
    - modernize                # newer standard-library forms the go.mod version allows
    - musttag                  # structs marshalled to JSON have tags
    - nilerr                   # returning nil when err != nil
    - nilnil                   # returning nil, nil
    - noctx                    # HTTP requests and SQL calls carry a ctx
    - nolintlint               # every //nolint names the linter and says why
    - rowserrcheck             # rows.Err() checked
    - sloglint                 # consistent log/slog arguments
    - sqlclosecheck            # rows and statements closed
    - usestdlibvars            # http.MethodGet, http.StatusOK
    - wrapcheck                # errors from other packages are wrapped with context

  settings:
    errcheck:
      check-blank: true            # `_ = f()` is an ignored error too
      check-type-assertions: true  # v := x.(T) without `, ok`
    exhaustive:
      default-signifies-exhaustive: true
    govet:
      enable-all: true
      disable:
        - fieldalignment       # struct field order for memory; noise in services
    staticcheck:
      checks: ["all", "-ST1000"]   # ST1000 wants a comment on every package
    nolintlint:
      require-explanation: true
      require-specific: true
    forbidigo:
      analyze-types: true
      forbid:
        - pattern: ^fmt\.Print(f|ln)?$
          msg: log with log/slog
        - pattern: ^panic$
          msg: return an error
        - pattern: ^log\.(Fatal|Panic)(f|ln)?$
          msg: return the error to main
        - pattern: ^os\.Exit$
          msg: return the error to main
        - pattern: ^http\.(Get|Head|Post|PostForm)$
          msg: use the shared http.Client, which has a timeout
        - pattern: ^http\.DefaultClient$
          msg: use the shared http.Client, which has a timeout
        - pattern: ^context\.(Background|TODO)$
          msg: pass the request's context
    wrapcheck:
      ignore-sigs:             # constructors, not errors passed through (the first nine are the defaults)
        - .Errorf(
        - errors.New(
        - errors.Unwrap(
        - errors.Join(
        - .Wrap(
        - .Wrapf(
        - .WithMessage(
        - .WithMessagef(
        - .WithStack(
        - github.com/gofiber/fiber/v2.NewError(   # an HTTP status for the ErrorHandler
        - github.com/gofiber/fiber/v3.NewError(
    gosec:
      excludes:
        - G104                 # unchecked errors: errcheck reports these

  exclusions:
    generated: strict
    rules:
      # main builds the root context and turns a startup error into an exit code.
      - path: (^|/)main\.go$
        linters: [forbidigo]
        text: (os\.Exit|context\.(Background|TODO))
      # Test tables may be package-level, and tests start from their own context.
      - path: _test\.go$
        linters: [gochecknoglobals, wrapcheck]
      - path: _test\.go$
        linters: [forbidigo]
        text: context\.(Background|TODO)

formatters:
  enable:
    - gofmt
    - goimports
```

## Notes

- `golangci-lint run` reports issues from the formatters too, so a `gofmt` or `goimports` problem
  fails it.
- By default it shows one issue per line. Pass `--uniq-by-line=false` when reviewing, or a second
  problem on the same line stays hidden until the first is resolved.
- `exhaustive` accepts a `switch` that lists every value *or* has a `default`. The house rule is
  stricter (a `default` that returns an error); check that by reading (G-TYPE-03).
- No linter catches `float64` for money or magic numbers without flooding a codebase (`mnd` is
  off for that reason). Those stay review checks (G-TYPE-05, G-STRUCT-08).
