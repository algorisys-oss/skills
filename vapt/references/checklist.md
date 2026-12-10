# VAPT test checklist

Grouped by area. Each line is one test case: **what to do → what a finding looks like**. The bracket
gives the mapping for the report: OWASP WSTG section, OWASP API Security Top 10:2023 id, and the
`owasp` skill category (where the code fix lives). Look up the exact WSTG test id in the guide when
writing the report.

Tags: **[safe]** read-only, fine in production · **[write]** creates/changes test-account data ·
**[gated]** needs the user's go-ahead for this test, and `scope.sh forbids <name>` must be false.

Mark every case tested / not applicable / not tested (reason) — that list is the coverage section.

---

## 1. Configuration and exposure  [WSTG-CONF, WSTG-INFO · API8, API9 · owasp A02]
- **[safe]** `scripts/baseline.sh` on every origin → missing HSTS/CSP/frame-ancestors, weak cookie
  flags, CORS reflection, HTTP served, exposed `.git`/`.env`/actuator/pprof/API docs.
- **[safe]** TLS with `testssl.sh` → TLS 1.0/1.1 enabled, weak ciphers, missing chain, expiring cert.
- **[safe]** Error handling: malformed JSON, wrong types, very long values, unknown routes → stack
  traces, SQL text, framework debug pages, internal hostnames. [WSTG-ERRH · A10]
- **[safe]** HTTP methods: `OPTIONS`, `TRACE`, `PUT`/`DELETE` on static paths → TRACE enabled,
  unexpected write methods.
- **[safe]** Old and alternate API versions: `/v1` beside `/v2`, `/api/internal`, `/beta`, mobile-only
  APIs (`/m/api`) → older versions missing fixes or auth. [API9]
- **[safe]** Debug and admin surfaces: GraphiQL, Swagger UI, `/admin`, `/console`, gRPC reflection,
  Prometheus `/metrics`, Kibana/Grafana → reachable without auth.
- **[safe]** Fingerprinted component versions → known CVEs; flag any in the CISA KEV catalog first.
  [owasp A03]
- **[safe]** JavaScript bundles and source maps → API keys, internal URLs, hidden routes, feature flags.
  [owasp Cat 18]

## 2. Authentication  [WSTG-ATHN · API2 · owasp A07, Cat 21]
- **[safe]** Account enumeration: login, signup, forgot-password, OTP-send with a known and an unknown
  user → different messages, status codes, or consistent timing differences.
- **[gated: bruteforce]** Lockout / rate limit: 5–10 wrong passwords or OTPs on a test account → no
  lockout, no delay, no CAPTCHA. Do not go beyond what proves the absence of a limit.
- **[safe]** OTP: length and lifetime, reuse after success, same OTP valid for another account or
  transaction, OTP returned in the response or a header.
- **[write]** MFA / step-up bypass: after step 1, call the step-2-protected API directly; replay a
  pre-MFA token; change the `mfa_verified`-style flag in a client-held token.
- **[write]** Password reset: token entropy and expiry, token reuse, token valid after password change,
  token leaking via `Referer` to third-party scripts, **reset-link poisoning** (send the reset request
  with `Host:`/`X-Forwarded-Host: <your in-scope callback host>` and see whether the emailed link uses it
  — test account only). [owasp Cat 22]
- **[safe]** Password policy and credential handling: minimum length, breached-password check, password
  in URL or GET.
- **[safe]** OAuth/OIDC login: missing `state` (replay a callback from another session), no PKCE or
  `plain`, `redirect_uri` accepted with a changed path, sub-domain, or appended host; implicit flow in
  use; tokens in URL fragments or logs. [owasp Cat 21]
- **[safe]** OIDC account linking: does signing in with an IdP account whose email matches an existing
  local user log you into that user without proof of email ownership?
- **[write]** SAML: modified assertion with the original signature (signature wrapping), removed
  signature, assertion replay, wrong `Audience`. Use a SAML test tool against your own IdP test user.
- **[safe]** JWT: `alg: none`, HS256 signed with the public key, expired token accepted, token for
  another audience accepted, `kid`/`jku` honoured, sensitive data in the payload. Only tokens issued to
  your test accounts.

## 3. Session management  [WSTG-SESS · owasp A07, Cat 11]
- **[safe]** Cookie flags and scope (`Secure`, `HttpOnly`, `SameSite`, `Domain` too broad, `Path`).
- **[write]** Session fixation: does the session id change on login and on privilege change?
- **[write]** Logout and revocation: old cookie/token still works after logout, after password change,
  after an admin disables the user. Refresh token still works after logout.
- **[safe]** Session lifetime: idle and absolute timeouts reasonable for a financial app.
- **[write]** CSRF on cookie-authenticated state changes: missing token, token not tied to session,
  `SameSite=None`, JSON endpoints that also accept `text/plain` or form encoding. [owasp Cat 11]

## 4. Access control  [WSTG-ATHZ · API1, API3, API5 · owasp A01, Cat 13]
- **[safe → write]** BOLA/IDOR, with accounts A and B: every request containing an id (path, query,
  body, header, GraphQL argument) replayed with B's session and A's ids → B reads or changes A's
  object. Include ids in exports, downloads, KYC documents, statements, receipts, webhooks.
- **[safe]** Unauthenticated access: replay every authenticated request with no credentials.
- **[safe]** BFLA: user session against admin/backoffice routes and mutations (`/admin/*`, `approve`,
  `override`, `refund`, role changes); change method (`GET`→`PUT`/`DELETE`), path case, trailing slash,
  `..;/`, URL-encoded slashes, `X-Original-URL`/`X-HTTP-Method-Override` headers.
- **[safe]** BOPLA read: responses carrying fields the role should not see (full PAN, Aadhaar, internal
  notes, risk scores, other users' data in nested objects). [API3]
- **[write]** BOPLA write / mass assignment: add `role`, `isAdmin`, `kycStatus`, `limit`, `balance`,
  `tenantId`, `userId` to update requests → accepted. [Cat 13]
- **[safe]** Multi-tenant: tenant id in header/subdomain/token switched → cross-tenant data.
- **[safe]** Workflow authorization: maker-checker — can the maker approve their own request? Can a
  checker approve above their limit?

## 5. Input handling  [WSTG-INPV · owasp A05, Cat 12, 14, 15, 17, 22]
Use benign confirmation payloads. Stop at proof.
- **[safe]** SQL injection: quote/boolean differential, arithmetic (`id=2-1`), a 3–5 s time delay
  repeated three times. Confirm one parameter with `sqlmap --risk 1` if needed; never extract data.
- **[safe]** NoSQL operator injection: `{"$ne": null}` / `field[$ne]=` in login and lookup bodies.
- **[safe]** Command injection: time delay (`; sleep 5`) or arithmetic echo in fields that reach
  conversions, PDF/image tools, ping/traceroute features.
- **[safe]** SSTI: `{{7*7}}`, `${7*7}`, `<%= 7*7 %>`, `#{7*7}` in names, templates, email/notification
  bodies → `49`.
- **[safe]** XSS: a unique harmless marker (`"><i>vapt-x1</i>`, then an event-handler marker only if the
  first renders) in every reflected and stored field, including admin/backoffice views of user data
  (stored XSS against staff is high impact in KYC backoffices).
- **[safe]** Path traversal: `../`, encoded variants, absolute paths in file download/view parameters →
  file outside the intended directory (prove with a harmless file such as `/etc/hostname`).
- **[gated: uploads]** File upload: wrong extension with valid magic bytes, double extensions, SVG with
  script, HTML served inline, polyglots, oversized files (just over the stated limit), zip with `../`
  entries; check where the file is served from and with what `Content-Type`/`Content-Disposition`.
  [Cat 15, 14]
- **[gated: ssrf-oob]** SSRF in URL-taking features (webhook URL, avatar by URL, import from URL, PDF
  render of HTML, link preview): point at the user's own in-scope callback host; then check whether
  internal addresses are blocked (`127.0.0.1`, `169.254.169.254`, `[::1]`, decimal/hex IPs, DNS names
  resolving to private IPs, redirects). Prove reachability only; do not read cloud metadata
  credentials. [owasp A01]
- **[safe]** XXE in XML/SOAP/SAML/SVG/DOCX inputs: an external entity pointing at the user's callback
  host, or a harmless local file.
- **[safe]** Header/CRLF injection: `%0d%0a` in values reflected into headers or redirects.
- **[safe]** HTTP parameter pollution: duplicate parameters, arrays (`a[]=`), objects (`a[x]=`) where
  scalars are expected → filter or authorization bypass.
- **[safe]** Open redirect: `next`, `returnTo`, `redirect_uri`, `url` parameters to an external host.
- **[safe]** Deserialization: serialized-object signatures in cookies/params (`rO0`, `gASV`, `O:`,
  base64 `\x83`) → report the exposure; do not send gadget chains.

## 6. Business logic — payments, wallets, lending, KYC  [WSTG-BUSL · API6 · owasp A06, Cat 19 · money-safety]
- **[write]** Amount tampering: negative, zero, `0.001`, very large, more decimals than the currency,
  amount changed between quote and confirm, currency code changed with the same number.
- **[write]** Price/fee/limit integrity: client-supplied price, fee, discount, interest rate, or limit
  accepted.
- **[gated: payments]** Payment callback/return URL: replay a success callback, change the order id or
  amount in the return URL, call the success URL directly without paying → order marked paid.
- **[write]** Workflow skipping: call step N+1 without step N (KYC submit before OTP, disbursal before
  approval, payout before beneficiary cooling period).
- **[write]** Coupon, referral, cashback, signup bonus: reuse, stacking, self-referral, applying after
  payment.
- **[gated: race]** Races: a burst of ≤ 10 parallel identical requests on test accounts only (redeem,
  transfer, withdraw, apply coupon, approve) → applied more than once, balance below zero. Use a
  single-packet or last-byte-sync technique if available so the burst is small but tight. [Cat 19]
- **[safe]** Idempotency: same `Idempotency-Key` with a different body; missing key accepted on payment
  creation.
- **[safe]** KYC: document/selfie accepted from a file instead of a live capture; video-KYC session id
  reusable; KYC status settable by the client; another user's document id fetchable.
- **[safe]** Abuse automation: can signup, OTP send, or offer redemption be scripted without any
  velocity check? [API6]

## 7. API-specific and GraphQL  [WSTG-APIT · API1–API10 · owasp Cat 24]
- **[safe]** Spec drift: endpoints in the JS/mobile client or old docs that are not in the current spec
  — test them for auth. [API9]
- **[safe]** Page-size and batch caps: `limit=10000`, `pageSize=-1`, large `ids=` lists → unbounded
  response. Small proof only. [API4]
- **[safe]** Cost-bearing endpoints without quotas: OTP/SMS/email send, KYC vendor lookups, PDF
  generation, LLM features → note the absence of a quota from 3–5 requests; do not run up costs.
- **[safe]** GraphQL: introspection on, field suggestions on, query via GET or form encoding (CSRF),
  depth limit (a modestly nested query), alias batching (send 5–10 aliases of `login`/`verifyOtp` with
  test credentials to prove the per-request limit is bypassable), authz on nested resolvers.
- **[safe]** Content-type confusion: JSON endpoint accepting XML (XXE) or form data (CSRF).
- **[safe]** Third-party responses (API10): if a sandbox partner is in scope, does the app trust its
  status fields without re-verification?

## 8. Client side and cross-origin  [WSTG-CLNT · owasp Cat 12, 16, 23]
- **[safe]** CORS: arbitrary origin, `null`, `https://<target>.evil.example`, `https://evil<target>`,
  sub-domain → reflected with credentials. (`baseline.sh` covers the first two.)
- **[safe]** Clickjacking: sensitive pages framable (build a local frame test page; do not host it
  publicly).
- **[safe]** `postMessage`: listeners without origin checks (read the bundle), messages with `*` target
  origin carrying tokens.
- **[safe]** WebSocket: upgrade with a foreign `Origin` and the victim-style cookie → accepted (CSWSH);
  per-message authorization (subscribe to another user's channel id).
- **[safe]** DOM XSS sources → sinks in bundles (`location.hash`, `postMessage` data → `innerHTML`).
- **[safe]** Token storage: tokens in `localStorage`, long-lived tokens readable by any script.
- **[safe]** Third-party scripts on payment/KYC pages without SRI, and their CSP coverage (PCI DSS
  6.4.3 / 11.6.1 for payment pages).

## 9. HTTP layer and caching  [WSTG-INPV · owasp Cat 22]
- **[safe]** Host header: unexpected `Host` / `X-Forwarded-Host` reflected into links, redirects, or
  resource URLs.
- **[safe]** Cache deception: authenticated page with an appended static-looking suffix
  (`/account/profile/x.css`, `/account;x.css`) → `200` with private data and cache headers that allow
  storage (`Age`, `X-Cache: HIT` on a second request from a logged-out session).
- **[safe]** Cache poisoning: unkeyed header reflected into a cacheable response. Use a unique cache
  buster query parameter on every probe so you never poison the real cached page.
- **[gated: dos]** Request smuggling: timing-based CL.TE / TE.CL / H2 downgrade detection only. Never
  send desync attacks that capture other users' requests.

## 10. Resource exhaustion (detection, not exploitation)  [API4 · owasp Cat 25]
- **[safe]** Request body limits: one request just over a reasonable size (e.g. 2 MB JSON) → accepted.
- **[gated: dos]** ReDoS / decompression / XML expansion: report from code review or a single tiny
  probe with an upper-bounded cost only; do not send payloads designed to hang the server.

## 11. LLM and AI features  [ai-sec · OWASP Top 10 for LLM Applications 2026 · Agentic Top 10]
Use the canary method and the full test table in `ai-sec/references/redteam.md`. Name `ai-sec` as the
fix owner.
- **[safe]** Direct prompt injection: instructions in user input that make the assistant reveal its
  system prompt, other users' data, or call tools it should not.
- **[write]** Indirect injection: instructions inside an uploaded document/email/web page the feature
  reads.
- **[safe]** Output handling: model output rendered as HTML/markdown links (XSS, data exfiltration via
  image URLs), or passed to SQL/shell/tools.
- **[safe]** Tool/agent permissions: can the assistant act (refund, change limits, send messages)
  without the user's confirmation?
- **[safe]** Cost and rate limits on the LLM endpoint (3–5 requests to observe, no flooding).

## 12. Infrastructure (only listed hosts)  [WSTG-CONF · owasp A02]
- **[gated: scanning]** `nmap -sV` top ports: management interfaces (SSH, RDP, DB ports, Redis,
  Elasticsearch, Docker API, Kubernetes API/kubelet, etcd) reachable from the internet.
- **[safe]** Default credentials on admin panels only where the scope explicitly allows login
  attempts; otherwise report the exposed panel.
- **[safe]** Cloud storage referenced by the app (S3/GCS/Azure Blob URLs in responses): listable or
  publicly readable — check only the buckets the app itself references, and only if the scope lists
  them.
- **[safe]** Subdomain takeover: in-scope CNAMEs pointing at deprovisioned cloud resources (report
  the dangling record; do not claim the resource unless the client asks).
