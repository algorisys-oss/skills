# Rust — signatures & fixes

axum / actix-web / rocket / warp, sqlx / diesel / sea-orm, reqwest, askama / tera / maud, Leptos / Yew.
Triage `scan.sh` hits here. Second opinions: `cargo audit` and `cargo deny check` (A03), `cargo geiger`
(how much `unsafe` you pull in), and `cargo clippy` with the security-relevant lints listed at the end.

**The mental model.** Safe Rust removes memory-corruption bugs (use-after-free, buffer overflow, data
races), and it does not remove logic bugs. Every web-class vulnerability still exists: injection, IDOR,
SSRF, path traversal, weak crypto. Rust adds four traps of its own: **panics as DoS**, **silent integer
wraparound in release builds**, **`Path::join` with an absolute path**, and **compile-time code execution**
(`build.rs`, proc macros). Memory bugs come back inside `unsafe` and FFI.

## A05 Injection — SQL
- **Look for:** `format!` into `sqlx::query(...)` / `query_as(...)`, diesel `sql_query(format!(..))`,
  sea-orm `Statement::from_string` with interpolation, `.execute(&*format!(...))`.
- **Fix:** bind parameters. Prefer the compile-time checked macros.
  ```rust
  // BAD
  sqlx::query(&format!("SELECT * FROM users WHERE email = '{email}'")).fetch_one(&pool).await?;
  // GOOD (checked against the schema at compile time)
  sqlx::query_as!(User, "SELECT * FROM users WHERE email = $1", email).fetch_one(&pool).await?;
  // GOOD (runtime)
  sqlx::query("SELECT * FROM users WHERE email = $1").bind(&email).fetch_one(&pool).await?;
  // diesel
  diesel::sql_query("SELECT * FROM users WHERE email = $1").bind::<Text, _>(&email)
  ```
  Dynamic `ORDER BY` / column names cannot be bound: map user input to an allowlisted `&'static str`.

## A05 Injection — Command
- **Look for:** `Command::new("sh").arg("-c").arg(user)`, `Command::new("bash")`, `cmd /C`.
- **Why:** `std::process::Command` does **not** use a shell. Arguments go to the program as-is, so the
  classic injection needs you to add a shell yourself. Argument injection is still possible: a user
  value that starts with `-` becomes an option (`--output=/etc/...`).
- **Fix:** call the binary directly with `.arg()` per argument; put `--` before user-supplied
  positional args; validate the value.
  ```rust
  // BAD
  Command::new("sh").arg("-c").arg(format!("convert {name} out.png")).status()?;
  // GOOD
  Command::new("convert").arg("--").arg(&name).arg("out.png").status()?;
  ```

## A05/12 XSS & templates
- **Look for:** askama `|safe`, tera `| safe` or `autoescape false`, maud `PreEscaped(user)`, building
  HTML with `format!` and returning `Html(...)`, Leptos `inner_html=` / Yew
  `Html::from_html_unchecked` with user data.
- **Why:** askama and tera auto-escape `.html` templates; maud escapes by default. These APIs opt out.
- **Fix:** let the engine escape. For user-supplied rich HTML, sanitize with `ammonia` first, then mark
  it safe.

## A01/14 Path traversal
- **Look for:** `Path::new(base).join(user)`, `PathBuf::push(user)`, `fs::read`/`File::open`/
  `fs::remove_file` with request data, archive extraction with `zip`/`tar` that writes entry names
  as paths (zip-slip).
- **The Rust trap:** `Path::join` with an **absolute** path **replaces** the base:
  `Path::new("/srv/uploads").join("/etc/passwd")` is `/etc/passwd`. `..` components also pass through.
- **Fix:** reject absolute paths and `..`, then canonicalize and check the prefix.
  ```rust
  use std::path::{Component, Path};
  fn safe_join(base: &Path, user: &str) -> Option<std::path::PathBuf> {
      let rel = Path::new(user);
      if rel.components().any(|c| !matches!(c, Component::Normal(_))) { return None; }
      let full = base.join(rel).canonicalize().ok()?;          // resolves symlinks
      full.starts_with(base.canonicalize().ok()?).then_some(full)
  }
  ```
  For serving static files use `tower_http::services::ServeDir` / `actix_files`, which already handle
  this. For tar use `Entry::unpack_in` (it refuses `..`); for zip use `ZipFile::enclosed_name()`.

## A01 SSRF
- **Look for:** `reqwest::get(user_url)`, `client.get(url_from_request)`, `hyper` clients with a
  user-controlled URI.
- **Note:** reqwest follows up to 10 redirects by default, so a "safe" first URL can redirect to
  `169.254.169.254`.
- **Fix:** parse with `url::Url`, allowlist scheme and host, resolve DNS yourself and reject
  private/loopback/link-local IPs (`ip.is_loopback()`, `is_private()`, `is_link_local()`), then connect
  to that resolved IP; set `redirect::Policy::none()` or re-validate each hop.

## A04 Crypto / randomness
- **Look for:** `md5`, `sha1` crates for passwords or signatures; `rand::rngs::StdRng::seed_from_u64` /
  `SmallRng` for tokens; homemade crypto; comparing secrets/HMACs with `==`.
- **Fix:** passwords with `argon2` (argon2id) or `bcrypt`; tokens from `rand::rngs::OsRng` or
  `rand::thread_rng()` (`rand::rng()` in rand 0.9), which are CSPRNGs; AEAD with `aes-gcm` /
  `chacha20poly1305` (from RustCrypto) or `ring`; constant-time comparison with
  `subtle::ConstantTimeEq` (a plain `==` on bytes returns early and leaks timing).

## A07 Auth — JWT / sessions
- **Look for:** `jsonwebtoken` `Validation` with `insecure_disable_signature_validation()`,
  `validate_exp = false`, or algorithms taken from the token header; `dangerous_insecure_decode*`
  helpers; session cookies built without `.secure(true).http_only(true)`.
- **Fix:** `Validation::new(Algorithm::RS256)` (one pinned algorithm), keep `exp` validation, set
  `aud`/`iss`; `tower-sessions` / `actix-session` with secure cookie flags.

## A02 Misconfiguration
- **Look for:** `danger_accept_invalid_certs(true)` / `danger_accept_invalid_hostnames(true)` on
  reqwest, `CorsLayer::permissive()` / `very_permissive()` (tower-http) or `Cors::permissive()`
  (actix-cors) in production, missing body-size limits, `RUST_LOG=debug` in prod logging bodies.
- **Fix:** keep TLS verification on (add a custom root CA instead), an explicit CORS origin allowlist,
  explicit body limits (`DefaultBodyLimit` in axum, `JsonConfig::limit` / `PayloadConfig` in actix).

## A08/17 Deserialization
- serde cannot run code while deserializing, so there is no pickle-style RCE. The risks are
  **resource exhaustion** and **trusting the result**:
  - `bincode` / `postcard` / `rmp-serde` from untrusted input with no size limit: a length prefix of
    2^32 makes the program allocate gigabytes. Set a limit (`bincode::options().with_limit(n)` or the
    config limit in bincode 2).
  - Deeply nested JSON: `serde_json` limits recursion to 128 by default; do not call
    `disable_recursion_limit()` on untrusted input.
  - Deserializing straight into a domain type (see mass assignment).
- Unsigned webhooks: verify the HMAC (`hmac` + `sha2`, constant-time compare) before parsing the body.

## A06/13 Mass assignment
- **Look for:** `Json<User>` / `web::Json<User>` where `User` is the database model with `role`,
  `is_admin`, `balance`, `kyc_status`.
- **Fix:** a separate request DTO with only client-settable fields and
  `#[serde(deny_unknown_fields)]`; copy the allowed fields onto the model on the server.

## A10 Exceptional conditions — panics, overflow, swallowed errors
> **Triage note:** `A10-PANIC-UNWRAP`, `A10-SILENT-TRUNCATION` and `MEM-UNSAFE` are deliberately noisy.
> Report a hit only when untrusted input (request body, headers, uploaded files, network bytes,
> parsed documents) can reach it. An `unwrap()` on a constant regex or on startup config is fine.
> Summarize the rest as one finding per module ("23 unwraps on request paths in `api/`").

- **Panics as DoS:** `.unwrap()`, `.expect()`, `v[i]`, `&s[a..b]` (also panics on a non-char
  boundary in a `str`), `/ 0` and `RefCell::borrow_mut` on request data all panic.
  - In tokio-based servers (axum, actix) a handler panic usually kills only that task or connection.
    With `panic = "abort"` in the Cargo profile it **kills the whole process**.
  - A panic while holding a `std::sync::Mutex` **poisons** it; every later `.lock().unwrap()` panics
    too, which turns one bad request into a cascade. Use `parking_lot::Mutex` (no poisoning) or
    handle `PoisonError`.
  - Fix: return `Result` and map errors to responses (`?` with an `IntoResponse` error type); use
    `.get(i)` instead of indexing; add `tower_http::catch_panic::CatchPanicLayer`.
- **Integer overflow:** debug builds panic on overflow, **release builds wrap silently**
  (`u64::MAX + 1 == 0`). For money, quantities, lengths and offsets use `checked_add`/`checked_mul`
  (or `saturating_*`), and `u32::try_from(x)?` instead of `x as u32` (an `as` cast truncates silently).
  Or enable `overflow-checks = true` in the release profile.
- **Swallowed errors:** `let _ = fallible();`, `.ok();` or `.unwrap_or_default()` on a security check
  (a failed signature verification that becomes `false`, then is ignored). `#[must_use]` warnings
  being silenced is a smell.
- **Leaky errors:** returning `format!("{e:?}")` (SQL, file paths) in a response body. Log the detail,
  return a generic message.
- **Fail open:** an authz extractor or middleware that maps an error from the policy check to "allow".

## Memory safety — `unsafe` and FFI
- **Look for:** `unsafe` blocks, `std::mem::transmute`, `slice::from_raw_parts`, `get_unchecked`,
  `set_len`, `MaybeUninit::assume_init`, `static mut`, `extern "C"` / bindgen FFI, `unsafe impl Send/Sync`.
- **Review:** each `unsafe` block needs a `// SAFETY:` comment that states the invariant, and the
  invariant must hold for **every** input the safe wrapper accepts (a safe function that is
  unsound with some input is a bug, even if today's callers are fine). Run tests under Miri
  (`cargo +nightly miri test`) for code with `unsafe`.
- **Fix:** `#![forbid(unsafe_code)]` in crates that do not need it; `cargo geiger` to see how much
  `unsafe` your dependencies bring in.

## A03 Software supply chain
- **Auditors:** `cargo audit` (RustSec advisory DB against `Cargo.lock`) and `cargo deny check`
  (advisories plus license, banned-crate, duplicate-version and **source** allowlist policies).
  `cargo vet` / `cargo crev` record human audits of dependencies.
- **Compile-time code execution:** `build.rs` scripts and proc macros run arbitrary code when you
  build, and rust-analyzer runs them when the project is opened in an editor. A malicious crate needs
  no runtime call to compromise a developer machine or CI runner.
- **Look for:** `Cargo.lock` not committed (commit it for applications **and** libraries, as the
  Cargo team now recommends); CI without `--locked`; `git =` dependencies without `rev =`; typosquatted
  crate names; `[patch]` sections pointing at forks; CI actions not pinned by SHA.
- **Fix:** `cargo build --locked` in CI, `cargo deny` with `[sources] unknown-registry = "deny"` and
  `unknown-git = "deny"`, `cargo auditable build` so release binaries carry their dependency list for
  later scanning.

## Clippy lints worth enabling for security-sensitive crates
```toml
# Cargo.toml (Rust 1.74+)
[lints.clippy]
unwrap_used = "deny"                 # panics on request data
expect_used = "warn"
indexing_slicing = "warn"            # v[i] / &s[a..b] panics
arithmetic_side_effects = "warn"     # overflow that wraps in release
cast_possible_truncation = "warn"    # silent `as` truncation
undocumented_unsafe_blocks = "deny"  # every unsafe needs // SAFETY:
[lints.rust]
unsafe_code = "forbid"               # remove where FFI genuinely needs it
```
