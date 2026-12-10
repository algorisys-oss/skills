# API-specific risks and resource exhaustion — categories 24, 25

Cross-language. Category 24 follows the **OWASP API Security Top 10:2023**; report the API id next to
the category (`Cat 24 / API3 BOPLA`). Format: **what to look for → why → fix**.

---

## 24 — OWASP API Security Top 10:2023, mapped

| API id | Name | Where it lives in this skill |
|---|---|---|
| API1 | Broken Object Level Authorization (BOLA) | A01 — ownership check on every id |
| API2 | Broken Authentication | A07, category 21 |
| API3 | Broken Object Property Level Authorization (BOPLA) | **here** + category 13 (write side) |
| API4 | Unrestricted Resource Consumption | **here** + category 25 |
| API5 | Broken Function Level Authorization (BFLA) | A01 — role check on every admin route |
| API6 | Unrestricted Access to Sensitive Business Flows | **here** |
| API7 | Server-Side Request Forgery | A01 SSRF |
| API8 | Security Misconfiguration | A02 |
| API9 | Improper Inventory Management | **here** |
| API10 | Unsafe Consumption of APIs | **here** |

### API3 — BOPLA (read side: excessive data exposure)
- **Look for:** handlers that return the ORM object or a full row: `res.json(user)`, `return user`
  (FastAPI without `response_model`), `json.NewEncoder(w).Encode(user)` with a struct that has
  `PasswordHash`, `KycStatus`, `InternalNotes` without `json:"-"`, Phoenix `render(conn, :show, user:
  user)` with `@derive Jason.Encoder` on the schema, Rust `Json(user)` where `User: Serialize` has
  secrets.
- **Why:** the client filters what it shows; the attacker reads the raw response.
- **Fix:** explicit response DTOs per role. FastAPI `response_model=UserPublic`; DRF serializer
  `fields = [...]` (never `__all__`); Go separate response struct; Jason `@derive {Jason.Encoder, only:
  [...]}`; Rust `#[serde(skip_serializing)]` or a separate `UserView`. Admin fields go through a separate
  serializer chosen by role, not by a query flag.

### API4 — unrestricted resource consumption (the business side)
- **Look for:** `limit`/`pageSize`/`per_page` taken from the query with no maximum; endpoints that send
  SMS/email/OTP or call a paid API (KYC vendor, credit bureau, LLM) with no per-user and per-IP quota;
  file upload with no size cap; batch endpoints with no item cap.
- **Fix:** clamp: `const limit = Math.min(Number(q.limit) || 20, 100)`. Per-user and per-IP rate limits
  on every endpoint that costs money. Budget alerts on paid vendors.

### API6 — sensitive business flows
- **Look for:** flows worth automating: signup bonus, referral credit, coupon redemption, cashback,
  limited-stock purchase, OTP send, KYC retry, loan application.
- **Why:** each request is valid; the abuse is the volume. No code bug, so scanners never find it.
- **Fix:** device and velocity checks, one-per-PAN/one-per-device rules, bot detection on the entry
  point, delayed payout of incentives. Pair with `money-safety` for the ledger side.

### API9 — improper inventory
- **Look for:** multiple API versions mounted (`/v1`, `/v2`, `/api/legacy`) where a fix landed only in
  the newest; debug/test/admin routers registered outside a `NODE_ENV`/`MIX_ENV` guard; Swagger/OpenAPI UI,
  GraphiQL, Playground, gRPC server reflection, Spring Actuator, `/debug/pprof` (Go `net/http/pprof`
  import) reachable in production.
- **Fix:** retire old versions or route them through the same authz middleware; register debug routes
  only in dev builds; keep an API inventory that the gateway enforces (unknown routes → 404).

### API10 — unsafe consumption of third-party APIs
- **Look for:** responses from payment gateways, KYC vendors, bureaus, or partner webhooks used without
  schema validation; following redirects from a partner; trusting a partner's `status: "SUCCESS"` without
  a server-to-server re-verification; storing partner-supplied HTML/URLs and rendering them.
- **Fix:** validate partner responses like user input (schema, types, ranges). Disable redirect following
  or allowlist targets. Re-query the gateway for the authoritative payment state. Timeouts and breakers
  are the `resilience` skill's job; signature checks on webhooks are A08.

### GraphQL
- **Look for:** `introspection: true` or default-on in production (Apollo Server ≥ 4 disables it when
  `NODE_ENV=production`; graphql-yoga, Strawberry, Graphene, gqlgen, async-graphql, Absinthe vary);
  field suggestions ("Did you mean …") on; no depth or complexity limit; `allowBatchedHttpRequests`
  or array batching on; authorization checked only in the top-level query resolver and not in nested
  field resolvers; queries accepted via GET or `application/x-www-form-urlencoded` with cookie auth.
- **Why:** aliases let one request run `login` or `verifyOtp` a thousand times, which bypasses per-request
  rate limiting. Nested resolvers (`user { orders { customer { kycDocs } } }`) reach objects the
  top-level check never saw.
- **Fix:** disable introspection and suggestions in prod; depth limit (≈ 7–10) and cost analysis
  (`graphql-depth-limit`, `graphql-query-complexity`, Yoga `useMaxDepth`/`useMaxAliases`, Strawberry
  `QueryDepthLimiter`, gqlgen `FixedComplexityLimit`, async-graphql `.limit_depth().limit_complexity()`,
  Absinthe `max_complexity`); cap aliases per operation; rate-limit by resolved operation, not by HTTP
  request; authorize in every resolver that loads an object (or in the data layer); CSRF prevention
  (Apollo `csrfPrevention: true`, require `Content-Type: application/json`). Persisted queries for
  first-party clients.

### gRPC
- **Look for:** `reflection.Register(s)` (Go), `grpc_reflection` (Python), `tonic_reflection` (Rust),
  `@grpc/reflection` (Node) outside a dev guard; no per-method authz interceptor; no `MaxRecvMsgSize`.
- **Fix:** reflection off in prod; an auth interceptor that denies by default; message size limits.

---

## 25 — Resource exhaustion and algorithmic DoS

### ReDoS
- **Look for:** regexes with nested or overlapping quantifiers applied to user input: `(a+)+`, `(.*)*`,
  `(\w+\s?)+$`, `(a|aa)+`; `new RegExp(userInput)`, `re.compile(user_input)`, `Regex.compile!(params[...])`;
  email/URL validation regexes copied from the web.
- **Engines:** JavaScript (V8), Python `re`, Elixir/Erlang (PCRE), Java, .NET, Ruby backtrack and are
  vulnerable. Go `regexp` and Rust `regex` are linear-time by design (Rust `fancy-regex` is not).
- **Fix:** rewrite without nested quantifiers; anchor; cap input length before matching; use a
  linear-time engine (`re2` npm / `google-re2` Python); escape user input used in a pattern
  (`escape-string-regexp`, `re.escape`, `Regex.escape`). Node (V8): `--enable-experimental-regexp-engine`
  with the `l` flag for linear matching. .NET/Java: match timeouts.

### Decompression and parser bombs
- **Look for:** request bodies decompressed with no output cap (`zlib.gunzip`, `gzip.decompress`,
  `flate.NewReader` without `io.LimitReader`, `flate2` without `take`); archive extraction (zip/tar) with
  no total-size or file-count cap; image processing of uploads (Pillow `Image.MAX_IMAGE_PIXELS = None`,
  `sharp` without `limitInputPixels`); XML parsing with entity expansion (`libxmljs` `noent: true`,
  Python stdlib `xml.*` instead of `defusedxml`, `:xmerl_scan` on untrusted input — also leaks atoms).
- **Fix:** cap decompressed bytes and ratio; `defusedxml`; disable DTDs; keep Pillow's pixel limit;
  `sharp({ limitInputPixels })`; extract archives entry by entry with running totals.

### Unbounded input
- **Look for:** body parsers with no or huge limit (`express.json({ limit: '50mb' })` on a JSON API,
  Go handlers without `http.MaxBytesReader`, axum `DefaultBodyLimit::disable()`, Plug.Parsers `length`
  raised), JSON with unbounded nesting, unbounded `IN (...)` lists, unbounded `limit` (see API4),
  `String.to_atom/1` on input (Elixir atoms are never garbage-collected).
- **Fix:** small default body limits (≈ 100 KB–1 MB for JSON), raised per route only where needed;
  depth-limited parsers; clamp list sizes; `String.to_existing_atom/1`.

### Expensive operations without a quota
- Password hashing, PDF/report generation, video transcoding, LLM calls, and search are all a few ms of
  attacker effort for seconds of server CPU or real money. Put them behind auth, a queue, and a per-user
  quota.

Volumetric DDoS is out of scope for this skill; it is a network and CDN concern.
