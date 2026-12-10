---
name: vapt
description: Plan and run an authorized vulnerability assessment and penetration test (VAPT) against a running web app or API, confirm each finding with a minimal safe proof, score it with CVSS 4.0, and write a client-ready report plus sec-sweep-compatible findings. Gated by a written-authorization scope file and fails closed on anything out of scope. Covers recon, the OWASP WSTG, the OWASP API Security Top 10:2023, OAuth/OIDC/SAML/JWT flows, access control with two accounts, business-logic and race tests for payment/KYC flows, HTTP-layer and cross-origin attacks, and TLS/infra exposure. Use when the user asks to "run vapt", "pentest this app", "penetration test", "VAPT report", "test the staging API", "black-box / grey-box test", "confirm these findings against the running app", "retest the fixes", or invokes /vapt. Built for banking/NBFC/fintech/ecommerce apps that need a VAPT report for RBI/CERT-In/PCI.
user-invocable: true
---

# vapt

Test a **running** application the way an attacker would, with permission, and report what is
actually exploitable. The sibling skills read source code (`owasp`, `pii-guard`, `money-safety`, …);
this one sends requests. The two halves meet in `sec-sweep`: a static finding that `vapt` reproduces
becomes `confirmed`, and a `vapt` finding with a known code location goes to the owning skill for the fix.

Depth lives in `references/`: `engagement.md` (authorization, scope file, rules of engagement, stop
conditions), `methodology.md` (phases, tools, safe flags), `checklist.md` (the test cases),
`scoring.md` (CVSS 4.0 and severity), `report.md` (report template and findings format).

## The non-negotiables

Read `references/engagement.md` before the first request. In short:

1. **No authorization, no test.** A scope file with an `authorization` line that records the written
   permission (who, what, when) must exist. `scripts/scope.sh show` validates it and fails closed.
   Ask the user to confirm they hold that permission; do not accept "it's my app" for a host that the
   scope file does not list.
2. **Every target goes through `scripts/scope.sh check` first** — every URL you curl, every host you
   hand to a tool, every redirect or callback you follow. Out of scope → do not send. Third-party
   services the app calls (payment gateways, KYC vendors, IdPs, CDNs) are out of scope unless the
   scope file lists them by name.
3. **Non-destructive by default.** No denial-of-service, no load tests, no credential spraying, no
   deleting or modifying data you did not create, no social engineering, no exfiltration beyond the
   minimum proof. Respect `forbid` and `rate` in the scope file.
4. **Production is read-mostly.** If `env` is `production`, run the baseline and the read-only checks;
   anything that writes, sends SMS/email, moves money, or races requests needs the user's explicit
   go-ahead for that specific test.
5. **Stop and tell the user** on a critical finding (RCE, auth bypass, exposed credentials, another
   customer's real data), on any sign of real-customer impact, or if the target becomes unstable.

## Invocation

```
/vapt                       Read the scope file, plan the test, run the baseline, then ask before active testing
/vapt <url>                 Same, for one in-scope target
/vapt --plan                Produce the test plan only (scope, phases, checklist subset, tools); send nothing
/vapt --baseline <url>      Non-intrusive baseline only (scripts/baseline.sh)
/vapt --api <spec>          Drive the test from an OpenAPI/GraphQL schema or a Postman collection
/vapt --confirm [tsv]       Reproduce existing static findings (sec-sweep findings.tsv) against the running app
/vapt --retest <report>     Re-run the proofs from an earlier report and mark each fixed / not fixed
/vapt --report              (Re)generate the report from the current findings
```

Parse the request into **targets**, **mode** (plan / baseline / full / confirm / retest / report) and
**knowledge level**: black-box (URL only), grey-box (URL + test accounts + API spec), or white-box
(also the source — then use the sibling skills to find candidates and this one to prove them).

## Workflow

### 1. Engagement gate
Run `scripts/scope.sh show`. If it fails, stop: help the user write `vapt-scope.txt` from the template
in `references/engagement.md`, and do nothing else until it validates. Then confirm with the user, in one
message: targets, environment, window, rate, forbidden tests, and the test accounts they gave you
(labels only — credentials come from the environment or the user, never from the scope file or the
report).

### 2. Plan
Pick the checklist sections that apply (`references/checklist.md`): every web app gets the baseline,
authentication, session, access control, input handling, and error handling; add API, GraphQL,
OAuth/SAML, payments/business logic, file upload, WebSocket, and LLM-feature sections when the app has
them. With source available, run `owasp` (and `money-safety` for payment flows) first and use its
findings as the priority list. On `--plan`, write the plan and stop.

### 3. Recon and baseline (low noise)
- `scripts/baseline.sh <url>` — headers, cookies, CORS reflection, HTTP→HTTPS, certificate, exposed
  files (`.git`, `.env`, actuator, pprof, API docs). About 25 GET requests per URL.
- Map the attack surface: API specs, `robots.txt`, JavaScript bundles (routes, API base URLs,
  hard-coded keys), the authenticated UI with each test account. Passive DNS and certificate
  transparency only for domains in scope.
- Optional tools, if installed, each scope-checked and rate-limited per `references/methodology.md`:
  `testssl.sh`, `nmap -sV` on listed hosts only, `nuclei` with intrusive/DoS templates excluded,
  ZAP baseline. Tool output is a candidate list, exactly like `owasp`'s `scan.sh`.

### 4. Active testing (after the user confirms)
Work through the chosen checklist sections. Highest yield, in order:
1. **Access control with two accounts** (A and B, plus an admin if given): replay A's requests with B's
   session and with none; swap every object id; call admin functions as a user; try other HTTP methods
   and API versions. BOLA/BFLA is still the most common critical in fintech VAPT reports.
2. **Authentication and session**: enumeration, lockout and OTP attempt limits (a handful of tries, not
   a brute force), MFA step-skipping, reset-token reuse/expiry, reset-link host poisoning, logout and
   session invalidation, JWT claim and algorithm handling, OAuth `state`/PKCE/`redirect_uri`.
3. **Business logic on money and KYC flows**: negative or tiny amounts, currency or precision tricks,
   replaying a payment callback, skipping a workflow step, coupon/referral reuse, and a **small**
   parallel burst (≤ 10 requests, test accounts only) for double-spend races.
4. **Input handling**: injection classes with benign confirmation payloads (arithmetic, time delay of a
   few seconds, unique markers), SSRF to a callback host the user controls, file upload, XSS with a
   harmless marker.
5. **Protocol and cross-origin**: CORS, clickjacking, WebSocket origin, cache deception, host header;
   request smuggling by timing detection only.

### 5. Confirm each finding
A finding is reportable when you have **a minimal reproducible proof**: the request, the response
excerpt that shows the impact, and why it is not expected behaviour. Use the least invasive proof —
read one record you own via account B's session, not a dump; `SELECT 1`-class or timing proof, not
data extraction. Redact tokens, passwords and personal data in all evidence. If the proof needs a
step the scope forbids, report it as `plausible` with what would confirm it.

### 6. Score
CVSS 4.0 base vector for every confirmed finding, then the report severity, per `references/scoring.md`.
Never invent a numeric score you did not compute; give the vector and the band.

### 7. Report
Write `vapt-report/<YYYY-MM-DD>/report.md` from `references/report.md`, plus `findings.tsv` in the
`sec-sweep` format (`SKILL = vapt`) and an `evidence/` folder of redacted request/response pairs. Lead
the inline summary with counts by severity and the one or two findings that matter most. State
coverage honestly: what was tested, what was not, what the scope forbade, and which tools ran.

### 8. Hand off fixes and retest
`vapt` does not change code. For each finding, name the owning skill (`owasp` for most, `money-safety`
for money flows, `pii-guard` for data exposure, `resilience` for rate limits on integrations) so the user
can run it with `--fix`. On `--retest`, re-run each proof and mark it `fixed`, `not fixed`, or
`partially fixed` (e.g. one endpoint closed, its `/v1` twin still open).

## Boundaries

- Only for systems the user is authorized to test, inside the scope file, inside the window. This is
  enforced by `scope.sh` and by you; when in doubt, ask instead of sending.
- It is a time-boxed assessment, not a guarantee. Business logic and chained attacks depend on how
  well the app was explored; say what was not reached.
- No denial-of-service, no destructive tests, no persistence, no lateral movement beyond the listed
  hosts, no attacks on third parties, no phishing. Proofs stay minimal.
- Evidence contains sensitive data. Keep it local, redacted, and out of git (`vapt-report/` belongs in
  `.gitignore`); do not paste it into third-party tools or public out-of-band callback services.

## Resources

- `references/engagement.md` — authorization, scope-file template, rules of engagement, stop conditions.
- `references/methodology.md` — phases (PTES-style), tools with safe flags, rate limits, evidence handling.
- `references/checklist.md` — test cases by area with WSTG / API Top 10 / owasp-category mapping.
- `references/scoring.md` — CVSS 4.0 metrics, example vectors, severity mapping, KEV.
- `references/report.md` — report template, finding template, `findings.tsv` mapping for `sec-sweep`.
- `scripts/scope.sh` — the authorization and scope gate (fails closed).
- `scripts/baseline.sh` — non-intrusive baseline: headers, cookies, CORS, TLS, exposed files.
- Sibling skills: `owasp` (candidates and fixes), `threat-model` (what to test first), `sec-sweep`
  (merge static and dynamic findings, baseline, SARIF).
