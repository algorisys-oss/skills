# Auth protocols, HTTP layer, browser cross-origin — categories 21, 22, 23

Cross-language. These bugs live in configuration and glue code more than in one language's APIs, so
this file is organised by attack, with stack-specific snippets where the fix differs. Format: **what
to look for → why → fix**.

---

## 21 — Auth protocol flaws

### OAuth 2.x / OIDC (client side: you are the relying party)
- **Look for:** your own OAuth callback handler, or config passed to `passport-*`, `openid-client`,
  `next-auth`/Auth.js, `authlib`, `python-social-auth`, `ueberauth`, `assent`, `golang.org/x/oauth2`,
  `coreos/go-oidc`, `oauth2`/`openidconnect` crates.
- **Check, in order:**
  1. **`state`** is generated per login (CSPRNG), stored server-side or in a signed cookie, and compared
     on callback. Missing → login CSRF (victim is logged in as the attacker).
  2. **PKCE** with `code_challenge_method=S256` on every client, confidential ones too (RFC 9700, the
     OAuth 2.0 Security BCP, Jan 2025). `plain` does not count.
  3. **No implicit flow.** `response_type=token` or `id_token token` puts tokens in the URL fragment,
     browser history and referrers. Use authorization code + PKCE.
  4. **ID token validated:** signature against the IdP's JWKS, `iss` equals the expected issuer, `aud`
     contains your client id, `exp`/`iat`, and `nonce` equals what you sent. A library does this only if
     you call its verify function, not its decode function.
  5. **Account linking:** do not merge an IdP login into an existing local account by email unless the
     IdP asserts `email_verified: true` and you trust that IdP for that domain. Otherwise an attacker
     registers the victim's email at a lax IdP and takes over the account.
  6. **Mix-up:** with more than one IdP, bind the callback to the IdP that started the flow (check `iss`
     in the authorization response, RFC 9207).
- **Fix (Node `openid-client` v6 sketch):**
  ```js
  const verifier = client.randomPKCECodeVerifier()
  const challenge = await client.calculatePKCECodeChallenge(verifier)
  const state = client.randomState()          // store verifier + state in the session
  // callback
  const tokens = await client.authorizationCodeGrant(config, currentUrl,
      { pkceCodeVerifier: verifier, expectedState: state, expectedNonce: nonce })
  ```

### OAuth 2.x (server side: you are the authorization server)
- **Look for:** code that compares `redirect_uri`.
- **Why:** prefix, `startsWith`, `includes` or regex matching lets `https://app.example.com.evil.io` or
  `https://app.example.com/callback/../open-redirect?to=evil` steal the code.
- **Fix:** exact string match against registered URIs. Codes single-use, short-lived (≤ 60 s), bound to
  client id and redirect URI. Refresh tokens rotated with reuse detection for public clients.

### SAML (you are the service provider)
- **Look for:** `samlify`, `passport-saml`/`@node-saml/node-saml`, `xml-crypto`, `python3-saml`,
  `pysaml2`, `crewjam/saml`, `russellhaering/gosaml2`, `samly`, any hand-rolled XML signature check.
- **Why:** XML signature wrapping (XSW): the signature covers one `<Assertion>`, the code reads another.
  Comment injection truncates `NameID` (`admin@corp.com<!---->.evil.com`). Parser differentials between
  the signature verifier and the reader caused authentication bypasses in ruby-saml and xml-crypto in
  2024-2025.
- **Fix:** never hand-roll. Use a maintained library at its latest patch. Require signed assertions
  (`wantAssertionsSigned`), not just a signed response. Read identity only from the object the library
  returns as verified. Check `Audience`, `Recipient`, `Destination`, `NotBefore`/`NotOnOrAfter`, and
  `InResponseTo` for SP-initiated flows. Reject replays (store assertion IDs until expiry).

### JWT (beyond `alg: none`)
- **Algorithm confusion:** code verifies with a key that can be read as either an RSA public key or an
  HMAC secret, and lets the token's header pick. Attacker signs HS256 with the public key as secret.
  **Fix:** pass an explicit `algorithms: ['RS256']` (Node `jsonwebtoken`, `jose`), `algorithms=["RS256"]`
  (PyJWT), `jwt.WithValidMethods([]string{"RS256"})` (golang-jwt v5), `Validation::new(Algorithm::RS256)`
  (Rust `jsonwebtoken`), `Joken` signer fixed per config.
- **`kid` injection:** `kid` used in `fs.readFile(keysDir + kid)` or a SQL lookup. **Fix:** look `kid` up
  in an in-memory map of allowed keys.
- **`jku` / `x5u` / embedded `jwk`:** the token tells you where to fetch its own verification key.
  **Fix:** ignore these headers; keys come from config or a pinned JWKS URL.
- **Claims:** validate `exp`, `nbf`, `iss`, `aud` on every verify. A token minted for service A must not
  be accepted by service B.
- **Revocation:** short access-token lifetime (5–15 min) plus server-side refresh-token revocation. A
  logout that only deletes the client cookie does not log out.

---

## 22 — HTTP-layer & cache attacks

### Host-header injection / password-reset poisoning
- **Look for:** absolute URLs built from the request: `req.headers.host`, `req.hostname`,
  `req.get('host')`, `request.host`/`request.url_root`/`request.build_absolute_uri()` (Django),
  `r.Host` (Go), `conn.host` (Plug), axum `Host` extractor, any read of `X-Forwarded-Host`.
- **Why:** attacker sends `Host: evil.com` to `/forgot-password`; the victim's email contains
  `https://evil.com/reset?token=…`; one click leaks the token.
- **Fix:** take the public base URL from configuration (`APP_BASE_URL`). Django: set `ALLOWED_HOSTS`
  explicitly and keep `USE_X_FORWARDED_HOST = False` unless behind a proxy that overwrites it. Express:
  set `trust proxy` to the proxy's address, not `true`. Phoenix: `url: [host: ...]` in endpoint config
  and use `url/1` helpers.

### Header / CRLF injection
- **Look for:** request data passed to `res.setHeader`, `res.header`, `response[...] =`,
  `w.Header().Set`, `put_resp_header`, `HeaderValue::from_str`; filenames in `Content-Disposition`;
  user input in email headers (`To`, `Subject`, `Reply-To`).
- **Why:** `\r\n` splits the response (set cookies, inject a body) or adds `Bcc:` to an email.
- **Status:** current Node (`ERR_INVALID_CHAR`), Go `net/http`, Rust `http` (`HeaderValue::from_str`
  errors) and Plug reject or neutralise CR/LF in headers. Risk remains in old versions, raw socket code,
  email libraries, and log lines (A09 log injection).
- **Fix:** strip or reject `\r` and `\n`; for `Content-Disposition` use RFC 6266 encoding
  (`content-disposition` npm package, `urllib.parse.quote`, Go `mime.FormatMediaType`).

### HTTP request smuggling / desync
- **Look for:** `insecureHTTPParser: true` (Node), `--http-parser=legacy`, custom reverse proxies in app
  code (`http-proxy`, `httputil.ReverseProxy` with a custom `Director` that copies hop-by-hop headers,
  `hyper` proxies), code that forwards both `Content-Length` and `Transfer-Encoding`, HTTP/2 → HTTP/1.1
  downgrade at a load balancer with an old back end.
- **Why:** front end and back end frame the request differently; the leftover bytes become the start of
  the next user's request. Impact: bypass front-end access rules, steal other users' requests, poison
  caches.
- **Fix:** never enable lenient parsers. Keep proxies and app servers patched. Use HTTP/2 end-to-end
  where possible. Reject requests with both `Content-Length` and `Transfer-Encoding`. This is mostly an
  infrastructure finding; confirm dynamically with the `vapt` skill (timing-based detection only).

### Web cache poisoning
- **Look for:** responses that reflect a header the cache does not key on (`X-Forwarded-Host`,
  `X-Forwarded-Scheme`, `X-Original-URL`, `X-Rewrite-URL`, custom `X-*`) into HTML, redirects, or script
  URLs, on routes served with `Cache-Control: public` or through a CDN.
- **Fix:** do not reflect unkeyed headers; if you must, add them to `Vary` or the CDN cache key. Strip
  `X-Original-URL`/`X-Rewrite-URL` at the edge.

### Web cache deception
- **Look for:** routers that tolerate trailing path segments or extensions (`/account/settings/x.css`
  still serves `/account/settings`), path normalisation differences between CDN and origin (`;`, `%2F`,
  `..%2F`), CDN rules that cache by extension.
- **Fix:** every authenticated response sets `Cache-Control: no-store` (or `private`). Strict routing
  (Express `strict: true`, no catch-all with extension). CDN caches only explicit static paths, and
  respects origin `Cache-Control`.

### HTTP parameter pollution / type confusion
- **Look for:** `req.query.x` used as a string (Express `qs` turns `?x=1&x=2` into `['1','2']` and
  `?x[a]=1` into an object), Flask `request.args.get` vs `getlist`, PHP-style `[]`.
- **Why:** `['1','2']` passes a truthy check, bypasses a string comparison, or reaches a NoSQL operator.
- **Fix:** schema validation that rejects arrays/objects where a scalar is expected (Zod `z.string()`,
  Pydantic, Ecto changeset types). Express: `app.set('query parser', 'simple')` when nested objects are
  not needed.

---

## 23 — Browser cross-origin weaknesses

### CORS
- **Look for:** `origin: true` (reflects any origin), `origin: (o, cb) => cb(null, true)`, setting
  `Access-Control-Allow-Origin` from `req.headers.origin`, allowing `"null"`, regexes like
  `/example\.com$/` (matches `evilexample.com`) or `endsWith('example.com')`, with
  `Access-Control-Allow-Credentials: true`.
- **Why:** any site the victim visits can read authenticated API responses.
- **Fix:** exact-match an allowlist of full origins (`https://app.example.com`), never reflect, never
  allow `null`. Credentials only when needed. Wildcard `*` is acceptable only for public, unauthenticated
  data.

### Clickjacking
- **Look for:** absence of `Content-Security-Policy: frame-ancestors` and `X-Frame-Options` on pages with
  state-changing buttons (transfer, approve KYC, change email); `frameguard: false` in helmet;
  `X_FRAME_OPTIONS` removed in Django; `XFrameOptionsMiddleware` missing.
- **Fix:** `frame-ancestors 'self'` (or `'none'`) in CSP, plus `X-Frame-Options: DENY` for old browsers.

### `postMessage`
- **Look for:** `window.addEventListener('message', …)` whose handler does not compare `event.origin`
  to a constant before using `event.data`; `postMessage(data, '*')` carrying tokens or PII; origin checks
  with `indexOf`/`includes`.
- **Fix:**
  ```js
  window.addEventListener('message', (e) => {
    if (e.origin !== 'https://pay.example.com') return
    // validate e.data shape, never eval or innerHTML it
  })
  iframe.contentWindow.postMessage(msg, 'https://pay.example.com')   // explicit target origin
  ```

### Cross-site WebSocket hijacking (CSWSH)
- **Look for:** WebSocket servers authenticated by cookie: `ws`/`socket.io` without a `verifyClient`/
  `allowRequest` origin check, Go `websocket.Upgrader{CheckOrigin: func(r) bool { return true }}`,
  Phoenix `check_origin: false`, Django Channels without `AllowedHostsOriginValidator`, axum
  `WebSocketUpgrade` with no `Origin` check.
- **Why:** WebSockets are not covered by CORS. A malicious page opens a socket with the victim's
  cookies and reads the stream.
- **Fix:** check `Origin` against an allowlist on upgrade, or authenticate with a token sent in the first
  message instead of a cookie. Authorise each message by action, not only the connection.

### Reverse tabnabbing and DOM clobbering
- `target="_blank"` without `rel="noopener"` (modern browsers default to `noopener`, old ones do not).
- DOM clobbering: sanitized HTML containing `<a id="config">` overrides `window.config`. Configure
  DOMPurify with `SANITIZE_DOM: true` (default) and do not read globals that user HTML can define.
