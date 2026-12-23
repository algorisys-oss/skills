# Rust idiom catalog

Each entry: the smell, the idiomatic form, and why. Levels: **M** must fix, **S** should fix,
**N** nit. Where clippy has a lint for it, the lint is named; cite it instead of restating it.

## R-PANIC: code that can panic

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| R-PANIC-01 | M | `x.unwrap()` or `x.unwrap_err()` anywhere, tests included (`unwrap_used`) | `x?`, `x.ok_or(Error::Missing)?`, `let Some(v) = x else { return Err(..) }` | A panic in a handler is a 500 at best and a dropped connection at worst. In a test it hides which step failed. |
| R-PANIC-02 | M | `x.expect("...")` anywhere, tests included (`expect_used`) | Same as R-PANIC-01. In a test, `let v = x.ok_or("why it must exist")?;` | `expect` is `unwrap` with a message. The message doesn't stop the panic. |
| R-PANIC-03 | M | `v[i]`, `&s[a..b]` on input (`indexing_slicing`, `string_slice`) | `v.get(i)`, `s.get(a..b)`, `s.char_indices()`, `split_once` | Out of range panics; a byte slice inside a UTF-8 character panics. |
| R-PANIC-04 | M | `panic!`, `todo!`, `unimplemented!`, `unreachable!` anywhere, tests included (`assert!` is fine) | Return an error. For a truly impossible state, an error variant that says so | They ship. |
| R-PANIC-05 | M | Arithmetic on input or money with `+ - *` | `checked_add` etc. returning an error; `saturating_*` only when saturating is the business rule | Overflow panics in debug and wraps in release unless `overflow-checks = true`. |
| R-PANIC-06 | M | `#[expect(clippy::unwrap_used)]` or `#[allow(...)]` to silence any of the above | Rewrite without the panic | A silenced lint is still a panic. `unwrap_used` and `expect_used` take no exception. |

## R-CAST: lossy conversions

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| R-CAST-01 | M | `x as u32` / `as i64` / `as usize` between integer types (`cast_possible_truncation`, `cast_sign_loss`, `cast_possible_wrap`) | `u32::try_from(x).map_err(..)?`; `From`/`into()` when it's lossless | `as` truncates and wraps silently. |
| R-CAST-02 | M | Integer to float or float to integer with `as` (`cast_precision_loss`) | Keep integers; for money use minor units or `rust_decimal` | `as f64` loses precision above 2^53; `f64 as i64` saturates and maps NaN to 0. |
| R-CAST-03 | S | `as` to convert between enums and integers | `TryFrom<i32> for Status` with an error for unknown values | A new variant or a bad value goes unnoticed. |

## R-ERR: errors

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| R-ERR-01 | M | `let _ = do_thing();` on a `Result` (`let_underscore_must_use`) | `do_thing()?`, or handle and log the error | The error vanishes. |
| R-ERR-02 | M | `.ok()` or `.unwrap_or_default()` used to make an error go away | Propagate, or match on the specific error that is fine to ignore | A default value hides a failure and shows up later as wrong data. |
| R-ERR-03 | M | `Err(_) =>` that discards the error without logging or mapping | Bind it: `Err(e) => return Err(Error::Load { source: e })` | No trace of why it failed. |
| R-ERR-04 | S | `Result<T, String>` or `Box<dyn Error>` in a library or service API | A `thiserror` enum per crate or boundary, with `#[source]` | Callers can't match on a string. `Box<dyn Error>` is fine in tests and `main`. |
| R-ERR-05 | S | `anyhow` in a library, handler, service or repository | `thiserror` there; `anyhow` only in `main.rs`, binaries and one-off tools | `anyhow` erases the type the caller needs to decide what to do. |
| R-ERR-06 | S | Bare `?` across a layer where the caller can't tell which operation failed | `.map_err(\|e\| Error::Db { op: "load order", source: e })?` | The log says "row not found" with no hint which query. |
| R-ERR-07 | S | Error type implements `Display` by hand with `format!` of `Debug` | `#[error("load order {id}")]` from `thiserror` | Less code, consistent messages. |
| R-ERR-08 | N | `match r { Ok(v) => Ok(f(v)), Err(e) => Err(e) }` | `r.map(f)` | Combinators say it in one line. |

## R-TYPE: types

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| R-TYPE-01 | S | IDs, emails, amounts passed as `i64`/`String` | Newtypes with private fields and a `parse`/`TryFrom` constructor: `OrderId(i64)`, `Email(String)` | Swapped arguments compile; invalid values travel. A newtype is valid by construction. |
| R-TYPE-02 | S | `status: String`, `role: &str` compared against literals | `enum Status { .. }` with `serde` renames and `FromStr`/`TryFrom` | The compiler checks every use. |
| R-TYPE-03 | S | `fn send(x, true, false)` | An enum per flag, or a small options struct | Bool arguments are unreadable at the call site. |
| R-TYPE-04 | M | `_ =>` arm on an enum this crate owns (`wildcard_enum_match_arm`) | List every variant | A new variant should break the build where it matters. Use `if let`/`matches!` for foreign enums. |
| R-TYPE-05 | S | `Option<Option<T>>`, `Result<Option<T>, E>` used to encode three business states | An enum naming the states | The meaning lives in the type, not a comment. |
| R-TYPE-06 | M | `f32`/`f64` for money | `i64` minor units in a newtype, or `rust_decimal::Decimal` | Floats can't represent 0.10. |
| R-TYPE-07 | S | `#[derive(Debug)]` on a struct holding a secret or personal data | Hand-written `Debug` that redacts the field | `tracing` and error messages print `Debug`. |
| R-TYPE-08 | S | `Deserialize` request struct without `#[serde(deny_unknown_fields)]` | Add it | A typo in a field name is silently ignored. |

## R-OWN: ownership and borrowing

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| R-OWN-01 | S | Parameter `&String`, `&Vec<T>`, `&Box<T>` (`ptr_arg`) | `&str`, `&[T]`, `&T` | Accepts more callers, one less indirection. |
| R-OWN-02 | S | `.clone()` to get past the borrow checker | Borrow, restructure the scope, or move | Each clone is an allocation and often a sign the data flow is unclear. Cloning an `Arc` or a small `Copy` type is fine. |
| R-OWN-03 | S | `fn new(name: &str)` that immediately does `name.to_string()` | `fn new(name: impl Into<String>)` or take `String` | Let the caller decide whether to allocate. |
| R-OWN-04 | S | Returning `&` to something that forces long lifetimes on callers | Return an owned value or an iterator | Lifetimes leak through the API. |
| R-OWN-05 | S | `Rc<RefCell<T>>` / `Arc<Mutex<T>>` as the default way to share | Pass data; own it in one place; message passing | Runtime borrow checks and locks replace compile-time ones. |
| R-OWN-06 | N | `.iter().map(\|x\| x.clone())` | `.iter().cloned()` / `.copied()` | Says what it does. |

## R-ITER: iterators and collections

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| R-ITER-01 | S | `for i in 0..v.len() { v[i] }` (`needless_range_loop`) | `for x in &v`, `.iter().enumerate()` | No index, no panic. |
| R-ITER-02 | S | Push into a `Vec` in a loop, then return it | `.map(..).collect()`; `.collect::<Result<Vec<_>, _>>()?` for fallible maps | Shorter, and the fallible form stops at the first error. |
| R-ITER-03 | S | `.collect::<Vec<_>>()` only to call `.len()` or iterate again | `.count()`, or keep the iterator | Needless allocation. |
| R-ITER-04 | N | `if map.contains_key(&k) { map.get(&k) }`, or insert-if-missing | `map.get(&k)`; `map.entry(k).or_insert_with(..)` | One lookup. |
| R-ITER-05 | S | Unbounded `Vec` or `String` built from input | Check the length first; `with_capacity` from a capped size | Memory is an input-controlled resource. |

## R-ASYNC: async on tokio

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| R-ASYNC-01 | M | `std::fs`, `std::thread::sleep`, `reqwest::blocking`, heavy CPU work inside `async fn` | `tokio::fs`, `tokio::time::sleep`, async client, `spawn_blocking` | It stalls a runtime worker and every task on it. |
| R-ASYNC-02 | M | `std::sync::Mutex` guard held across `.await` (`await_holding_lock`) | Drop the guard before `.await`, or `tokio::sync::Mutex` when the lock must span it | Deadlock or a `!Send` future. |
| R-ASYNC-03 | M | `tokio::spawn(..)` with the `JoinHandle` dropped | Keep the handle or use a `JoinSet`; log the task's error | A failed or panicked task vanishes. |
| R-ASYNC-04 | M | Two writes that must both happen, as separate `.await`s with no transaction | One `sqlx` transaction | The future can be dropped between them (client disconnect, timeout). |
| R-ASYNC-05 | S | `reqwest::get` or a new `Client` per request | One shared `Client` with `.timeout()` and `.connect_timeout()` in state | Connection reuse, and every call has a timeout. |
| R-ASYNC-06 | S | `async fn` that never awaits | Plain `fn` | Misleads callers and adds a state machine. |
| R-ASYNC-07 | S | `tokio::select!` over a future that isn't cancel-safe without saying so | Use cancel-safe calls, or pin the future outside the loop | Data read by the losing branch is lost. |

## R-STRUCT: structure and API

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| R-STRUCT-01 | S | A trait with one implementation that isn't a test seam | A concrete type | Indirection with no second user. |
| R-STRUCT-02 | S | `dyn Trait` or a generic parameter where one concrete type is used | The concrete type | Simpler errors, simpler code. |
| R-STRUCT-03 | S | `macro_rules!` in application code | A function | Macros are hard to read, debug and grep. |
| R-STRUCT-04 | S | `pub` on everything | `pub(crate)` or private by default | The public surface is a promise. |
| R-STRUCT-05 | S | `static mut`, or `static` holding a `Mutex`/`OnceLock` of mutable data | State built in `main` and passed in | Global state couples tests and hides dependencies. |
| R-STRUCT-06 | S | `impl` blocks full of `get_x()` / `set_x()` | Public fields on plain data, or methods that do something; getters are named `x()` | Rust API Guidelines C-GETTER. |
| R-STRUCT-07 | M | `unsafe` | Safe code. If truly needed, a `// SAFETY:` comment and a developer's sign-off | One `unsafe` block can undo every guarantee. |
| R-STRUCT-08 | N | Builder pattern for a struct with three fields | A struct literal or `new` | Builders pay off with many optional fields. |

## R-NAME: naming and docs

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| R-NAME-01 | N | Names that don't follow RFC 430 (`getUser`, `HTTPClient`, `MAX_retries`) | `snake_case` functions and modules, `UpperCamelCase` types (`HttpClient`), `SCREAMING_SNAKE_CASE` constants | rustc warns on some; reviewers notice all. |
| R-NAME-02 | N | Conversions not named `as_`/`to_`/`into_` by cost | `as_` free borrow, `to_` costly or owned, `into_` consumes | Rust API Guidelines C-CONV. |
| R-NAME-03 | N | Public item without `///`, or a doc that restates the signature | One line on what and when, `# Errors` for fallible public functions | Docs say what the type doesn't. |
| R-NAME-04 | N | Literal that means something (status, limit, timeout) used inline | A named `const` next to its owner | One place to change, greppable. |

## R-TEST: tests

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| R-TEST-01 | M | `unwrap()`/`expect()` in a test | `fn t() -> Result<(), Box<dyn std::error::Error>>` and `?` | The failure names the step instead of a panic line. Standard lint config denies it. |
| R-TEST-02 | S | `assert!(a == b)` | `assert_eq!(a, b)` | Shows both values on failure. |
| R-TEST-03 | S | `assert!(r.is_err())` where the error kind matters | `assert!(matches!(r, Err(Error::NotFound { .. })))` | Passes for the wrong error otherwise. |
| R-TEST-04 | S | `sleep` to wait for something | `tokio::time::pause()` and `advance`, or wait on the event | Slow and flaky. |
| R-TEST-05 | S | `#[ignore]` with no reason, or a test that can't fail | Fix or delete; `#[ignore = "reason"]` only for known slow tests | Skipped tests hide bugs. |
| R-TEST-06 | N | Test named `test1`, `works` | Named after the behaviour or rule ID: `inv03_rejects_invoice_with_no_lines` | The name is the failure message. |

## R-LINT: lint setup

| ID | Lvl | Smell | Idiomatic | Why |
|---|---|---|---|---|
| R-LINT-01 | M | Workspace without the lint block in `lints.md`, or a member crate without `[lints] workspace = true` | Add it | The other checks depend on it. |
| R-LINT-02 | M | A lint relaxed in `Cargo.toml`/`clippy.toml`, `#![allow(..)]` on a crate, or `allow-unwrap-in-tests`/`allow-expect-in-tests`/`allow-panic-in-tests` set | Remove it and fix the code | Relaxing a lint makes every later finding invisible. |
| R-LINT-03 | S | `#[allow(..)]` on an item | `#[expect(lint, reason = "..")]`, which fails once the lint no longer fires | A stale `allow` hides new problems. |
