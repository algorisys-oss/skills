# OWASP Top 25 Catalog

The standard is the **OWASP Top 10:2025** (https://owasp.org/Top10/2025/). This skill extends it with
15 high-frequency categories that recur in onboarding/KYC/backoffice/workflow systems and in recent
breach and bug-bounty reports, for a margin of safety ("Top 25"). Categories 11-25 are not official
OWASP rankings; several overlap with the Top 10 but are called out separately because they have
distinct detection signatures and fixes. Categories 21-25 cover auth protocols, HTTP-layer and
browser cross-origin attacks, the OWASP API Security Top 10 (2023), and resource exhaustion.

Each entry: **ID — Name** · what it is · why it matters here · severity baseline.

## Mapping from the 2021 edition

Older reports, tickets and tools still use 2021 IDs. Translate them; do not mix editions in one report.

| 2021 | 2025 | Change |
|---|---|---|
| A01 Broken Access Control | **A01** Broken Access Control | Now also absorbs SSRF (A10:2021) |
| A02 Cryptographic Failures | **A04** Cryptographic Failures | Moved down |
| A03 Injection (incl. XSS) | **A05** Injection | Moved down |
| A04 Insecure Design | **A06** Insecure Design | Moved down |
| A05 Security Misconfiguration | **A02** Security Misconfiguration | Moved up |
| A06 Vulnerable & Outdated Components | **A03** Software Supply Chain Failures | Expanded to builds, CI and distribution |
| A07 Identification & Authentication Failures | **A07** Authentication Failures | Renamed |
| A08 Software & Data Integrity Failures | **A08** Software or Data Integrity Failures | Same place |
| A09 Security Logging & Monitoring Failures | **A09** Security Logging & Alerting Failures | Renamed: alerting must be actionable |
| A10 SSRF | **A01** (SSRF sub-class) | Merged |
| — | **A10** Mishandling of Exceptional Conditions | New |

## OWASP Top 10:2025

### A01 — Broken Access Control (includes SSRF)
Users acting outside intended permissions: IDOR / BOLA (object IDs with no ownership check), BFLA
(missing function-level authz), path traversal, forced browsing, JWT/role tampering. Most common
real-world breach class. In backoffice/workflow systems, check that every state transition and record
fetch enforces tenant + role + ownership, not just authentication.
**SSRF** now lives here: the server fetches a user-controlled URL and reaches internal services or
cloud metadata (`169.254.169.254`). It is common in webhooks, fetch-by-URL, KYC provider callbacks,
link previews and LLM agent tools. Fix: allowlist hosts, resolve the name and then block
private/link-local/loopback IPs (this defeats DNS rebinding), cap or disable redirects.
Scanner labels: `A01-*`, `A01-SSRF`. **Severity: High–Critical.**

### A02 — Security Misconfiguration
Insecure defaults left in place: `DEBUG=True` in prod, wildcard CORS with credentials, permissive cookies
(missing `Secure`/`HttpOnly`/`SameSite`), verbose error pages/stack traces, default credentials, missing
security headers (CSP, HSTS, X-Frame-Options), open cloud buckets, directory listing, TLS verification
disabled. **Severity: Medium–High.**

### A03 — Software Supply Chain Failures
Compromise anywhere in the dependency, build and distribution chain. This covers known-vulnerable
dependencies and also: no lockfile or one that is not enforced in CI (`npm install` instead of `npm ci`,
no `--locked`), typosquatted or freshly published packages, install scripts that run arbitrary code
(`postinstall`, `build.rs`, `setup.py`), unpinned CI actions (`uses: x@main` instead of a commit SHA),
pulling from unvetted registries or git URLs, no SBOM/provenance, unsigned artifacts, and over-privileged
CI tokens. Detected by auditors (`npm audit`, `pip-audit`, `govulncheck`, `cargo audit`/`cargo deny`,
`mix deps.audit`) **and** by reading manifests and CI config. **Slopsquatting** is the 2025 variant of
typosquatting: an AI assistant suggests a package name that does not exist, an attacker registers it.
Check that every newly added dependency exists, has history and real maintainers, and is the package the
code meant (not a near-name). **Severity: Varies; Critical for a compromised build.**

### A04 — Cryptographic Failures
Sensitive data exposed through weak or missing crypto: plaintext PII/KYC data, MD5/SHA1/fast hashes for
passwords (use argon2id/bcrypt/scrypt), ECB mode, hardcoded keys/IVs, non-CSPRNG randomness for
tokens (`Math.random`, Python `random`, Go `math/rand`, Rust `rand::thread_rng` is fine but a seeded
`StdRng::seed_from_u64` is not), secrets in logs. KYC document and biometric data raise this to top
priority. **Severity: High.**

### A05 — Injection
Untrusted input reaches an interpreter: SQL/NoSQL injection, OS command injection, LDAP, XPath, SSTI
(server-side template injection), XXE (external entities in XML parsers; disable DTDs), CRLF / header
and email-header injection, and XSS (DOM/reflected/stored). The fix is almost always the same
shape: parameterize, use safe APIs, apply context-aware output encoding. Never string-concatenate
untrusted data into a query, command or markup. LLM output is untrusted input too (see category 20).
**Severity: High–Critical.**

### A06 — Insecure Design
Missing or flawed security controls by design, not by bug: no rate limiting on KYC/OTP endpoints, no
idempotency on financial/onboarding actions, business-logic bypass, missing mass-assignment allowlist,
trust boundaries crossed without validation. Found by reasoning about threat models, not by grep.
**Severity: Varies, often High.**

### A07 — Authentication Failures
Weak auth: credential stuffing allowed (no rate limit/lockout), weak password policy, session fixation,
JWT with `alg:none` or an unverified signature, long-lived or non-rotating tokens, tokens in localStorage,
missing MFA on privileged actions, predictable password reset, comparing secrets with a non-constant-time
`==`, **account enumeration** (login/reset/signup responses or timings that differ for existing and
unknown users), MFA/OTP that can be skipped by calling the next step directly or brute-forced without a
per-account attempt limit. Protocol-level flaws in OAuth/OIDC, SAML and JWT are category 21.
**Severity: High.**

### A08 — Software or Data Integrity Failures
Trusting data or code without verifying integrity: insecure deserialization (pickle, Java/PHP serialize,
`node-serialize`, `binary_to_term`, unsafe `yaml.load`, `bincode`/`serde` of untrusted input into types
with no size limits), unsigned auto-updates, CDN scripts without SRI, prototype pollution, unsigned
webhooks (no HMAC check). **Severity: High–Critical.**

### A09 — Security Logging & Alerting Failures
Inability to detect and respond: no audit log on auth and privileged actions, logs that nobody alerts on,
logging secrets/PII in plaintext, logs that are not tamper-evident, log injection (unescaped newlines from
user input). For KYC/backoffice, missing audit trails are also a compliance failure. **Severity: Medium.**

### A10 — Mishandling of Exceptional Conditions (new)
The code does the wrong thing when something unexpected happens. Typical forms:
- **Failing open:** an auth/authz/policy check that throws or times out and the request proceeds
  (`catch { return next() }`, `except Exception: pass` around a permission check, a feature-flag service
  outage that defaults to "allowed").
- **Swallowed errors:** empty `catch {}`, bare `except: pass`, Go `_ = err` / unchecked `err`, Rust
  `let _ = fallible()` or `.ok()` that drops a `Result`. State is left half-written.
- **Crash as DoS:** an attacker-reachable panic/exception kills the worker (`unwrap()` on request data in
  Rust, unrecovered `panic` in a Go goroutine, unhandled promise rejection in Node).
- **Leaky errors:** stack traces, SQL text or internal paths returned to the client.
- **Inconsistent state on partial failure:** a multi-step operation with no transaction or compensation.
Fix: fail **closed** by default, handle errors at the boundary with one consistent policy, use
transactions for multi-step writes, return generic errors to clients and detailed ones to logs.
**Severity: Medium–High; Critical when an auth check fails open.**

## Extended (11–25) — high-frequency for this stack (IDs follow the 2025 edition)

### 11 — Cross-Site Request Forgery (CSRF)
State-changing request forged from another origin. Risk wherever cookie-based sessions are used.
Fix: framework CSRF tokens (Django/Phoenix on by default — do not disable), `SameSite` cookies,
re-auth for sensitive actions. Pure token-in-header APIs are lower risk. **Severity: Medium–High.**

### 12 — Cross-Site Scripting (XSS), frontend-focused
Subset of A05 Injection, but the React/template signatures are distinct enough to track separately:
`dangerouslySetInnerHTML`, `innerHTML`, `document.write`, `v-html`, `raw()`/`{:safe}` in EEx,
`|safe`/`mark_safe` in Jinja/Django, unsanitized `href`/`src` from user input. **Severity: High.**

### 13 — Mass Assignment / Over-Posting
Binding request body directly to a model/record so a client can set fields it should not
(`is_admin`, `role`, `balance`, `kyc_verified`). Fix: explicit allowlist of permitted fields
(Ecto `cast/3` field list, DRF serializer fields, Pydantic models, never `Object.assign(model, req.body)`).
**Severity: High.**

### 14 — Path Traversal / Arbitrary File Access
User input flows into a filesystem path (`../../etc/passwd`) for read/write/delete/serve. Very
common in document/KYC upload-download flows. Fix: resolve to a canonical base dir and verify
the result stays inside it; never join raw user input into a path. **Zip slip** is the archive form:
entry names like `../../app/config.js` in an uploaded zip/tar escape the extraction dir. Check every
entry's resolved path before writing it (Python 3.12+: `tarfile.extractall(filter="data")`).
**Severity: High.**

### 15 — Insecure File Upload
Accepting uploads without validating type/size/content; trusting client MIME or extension;
storing under web root; no AV scan. Critical for **video KYC and document uploads**. Fix:
validate by content (magic bytes), generate server-side names, store outside web root / in
object storage, set size limits, scan, serve with correct `Content-Disposition`. **Severity: High.**

### 16 — Open Redirect
Redirect target taken from user input (`?next=`, `returnTo`, OAuth `redirect_uri`) without
validation — aids phishing and OAuth token theft. Fix: allowlist redirect targets or only allow
relative same-origin paths. **Severity: Medium.**

### 17 — Insecure Deserialization
Called out from A08 for its distinct, deterministic signatures: `pickle.loads`, `yaml.load`
without `SafeLoader`, `node-serialize`/`funcster`, `:erlang.binary_to_term`, `String.to_atom`
on user input (atom-table DoS). Fix: never deserialize untrusted data; use JSON + schema
validation; safe loaders only. **Severity: Critical.**

### 18 — Secrets & Credential Management
Hardcoded API keys, passwords, private keys, tokens in source/config/client bundles; secrets in
`REACT_APP_*` (shipped to the browser); secrets committed to git history. Fix: env vars / secret
manager, rotate any exposed secret, `.gitignore` env files, never put secrets in client builds.
**Severity: High–Critical.**

### 19 — Race Conditions / TOCTOU
Concurrent requests violate an invariant the code assumed was sequential: double-spend, duplicate
onboarding, approval applied twice, balance check then update without a lock. Common in
**workflow/rules engines and financial onboarding**. Fix: DB transactions with appropriate
isolation, `SELECT ... FOR UPDATE`/optimistic locking, idempotency keys, unique constraints.
**Severity: High.**

### 20 — AI/ML Integration Risks (LLM/model security)
For internal/external AI/ML integrations: **prompt injection** (untrusted content steering an
LLM), **insecure output handling** (model output used in SQL/shell/HTML/`eval` without
validation), **SSRF/tool abuse via agents**, training-data/PII leakage, no rate/cost limits,
over-trusting model output for KYC decisions without human review. Maps to the OWASP Top 10 for
LLM Applications 2026 and the OWASP Top 10 for Agentic Applications. See `domain-kyc-aiml.md` for the
summary; the **`ai-sec` skill** owns the deep review (agents, MCP, RAG tenancy, red-team testing).
**Severity: Varies, often High.**

### 21 — Auth Protocol Flaws (OAuth 2.x / OIDC / SAML / JWT)
The protocol is sound; the integration is not. **OAuth/OIDC:** `redirect_uri` matched by prefix or
regex instead of exact string, missing or unchecked `state` (login CSRF), no PKCE (or `plain`) on public
clients, implicit flow (`response_type=token`), ID token not validated (`iss`, `aud`, `exp`, `nonce`,
signature), account linking on an unverified IdP email (pre-account takeover). **SAML:** signature checked
on a different node than the one read (XML signature wrapping), unsigned assertions accepted,
`Audience`/`Recipient`/`NotOnOrAfter`/`InResponseTo` not checked, outdated SAML libraries (ruby-saml and
xml-crypto both had signature-bypass CVEs in 2024-2025). **JWT:** algorithm confusion (RS256 key used as
an HS256 secret), `kid` used in a file path or SQL, trusting `jku`/`x5u` header URLs, missing `aud`/`iss`.
Fix: use a maintained certified library, pin algorithms, validate every claim, exact-match redirect URIs,
PKCE S256 everywhere (RFC 9700). See `references/protocols.md`. **Severity: High–Critical.**

### 22 — HTTP-Layer & Cache Attacks
Bugs in how the request is parsed, routed and cached rather than in what the handler does.
**Host-header injection** (password-reset links or redirects built from `Host`/`X-Forwarded-Host` →
reset-link poisoning), **header/CRLF injection** (user input in a header value), **HTTP request
smuggling** (front end and back end disagree on `Content-Length` vs `Transfer-Encoding`; custom proxies,
lenient parsers such as Node `insecureHTTPParser`), **web cache poisoning** (an unkeyed header reflected
into a cached response), **web cache deception** (`/account/profile.css` returns private data and a CDN
caches it), **HTTP parameter pollution** (`?id=1&id=2` parsed as an array). Fix: build absolute URLs from
configuration, never from the request; trust forwarded headers only from known proxies; `Cache-Control:
no-store`/`private` on authenticated responses; strict routing; schema-validate parameter types. See
`references/protocols.md`. **Severity: Medium–Critical** (smuggling and poisoning affect other users).

### 23 — Browser Cross-Origin Weaknesses
**CORS** that reflects any `Origin` with credentials, trusts `null`, or matches with a broken regex/
`endsWith`; **clickjacking** (no `frame-ancestors`/`X-Frame-Options` on pages with sensitive actions);
**`postMessage`** listeners that do not check `event.origin`, or senders using `'*'` as target origin;
**cross-site WebSocket hijacking** (cookie-authenticated WebSocket upgrade with no `Origin` check);
reverse tabnabbing; DOM clobbering. Fix: exact-match origin allowlists, `frame-ancestors 'self'`, check
`event.origin` against a constant, check `Origin` on WebSocket upgrade and authorise per message. See
`references/protocols.md`. **Severity: Medium–High.**

### 24 — API-Specific Risks (OWASP API Security Top 10:2023)
APIs fail in ways web pages do not. Map findings to the API Top 10: API1 BOLA, API2 broken auth, **API3
broken object property level authorization** (response returns fields the caller may not see, or accepts
fields they may not set), **API4 unrestricted resource consumption** (no page-size cap, no upload cap, no
cost limit on SMS/OTP/LLM calls), API5 BFLA, **API6 unrestricted access to sensitive business flows**
(automatable signup bonuses, referral abuse, ticket/stock hoarding), API7 SSRF, API8 misconfig, **API9
improper inventory** (old `/v1` still live without the `/v2` fixes, debug/staging APIs exposed, gRPC
reflection on), **API10 unsafe consumption of APIs** (trusting third-party responses without validation,
following their redirects). **GraphQL:** introspection and suggestions on in prod, no depth/complexity
limit, alias and batch queries that bypass rate limits (one request = 1,000 OTP guesses), authz only on
the top-level resolver, mutations accepted over GET or form posts (CSRF). See `references/api-dos.md`.
**Severity: Varies; High for BOLA/BOPLA/BFLA.**

### 25 — Resource Exhaustion & Algorithmic DoS
One cheap request that costs the server a lot. **ReDoS** (backtracking regex with nested quantifiers, or
a regex built from user input, in JS/Python/Elixir/Java/.NET — Go and Rust `regex` are linear-time),
**decompression bombs** (zip/gzip request bodies, image pixel floods), **XML entity expansion**
("billion laughs"), unbounded request bodies, JSON nesting depth, unbounded `limit=`/`pageSize=`,
`String.to_atom` on input (Elixir atom table). Fix: size and depth limits at the edge, linear-time regex
engines (RE2) or timeouts, decompression ratio caps, page-size caps, safe parsers. Deliberately excludes
volumetric DDoS, which is an infrastructure concern. See `references/api-dos.md`. **Severity: Medium–High.**

## Severity guidance for reporting

- **Critical** — unauthenticated RCE, injection with confirmed sink, secrets enabling account
  takeover, insecure deserialization of untrusted input.
- **High** — auth/access-control bypass, exploitable injection requiring some context, PII/KYC
  exposure, SSRF to internal services.
- **Medium** — misconfig, CSRF on cookie sessions, open redirect, missing security headers.
- **Low / Info** — defense-in-depth gaps, missing hardening, weak-but-not-yet-exploitable patterns.

Confidence ≠ severity. Report both: a high-severity category with a low-confidence heuristic hit
is "High severity / needs confirmation", not a definitive finding.
