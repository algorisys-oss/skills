# Methodology, tools and safe defaults

Phases follow PTES (pre-engagement → intelligence gathering → threat modelling → vulnerability
analysis → exploitation → reporting), with OWASP WSTG test cases inside them. Exploitation here means
**minimal proof**, never post-exploitation.

## Phase 0 — Pre-engagement
`scripts/scope.sh show` passes; the user has confirmed targets, window, rate, forbidden tests, and
accounts. Record the start time and your source IP (the client may need it to correlate logs or
allowlist you past a WAF).

## Phase 1 — Recon (passive first)
- `scripts/baseline.sh <url>` for every in-scope web origin.
- Read what the app gives away: `robots.txt`, `sitemap.xml`, `security.txt`, API specs, source maps
  (`*.js.map`), JavaScript bundles. Grep bundles for `/api/`, `https://`, `key`, `token`, `secret`,
  `firebase`, `amazonaws`, feature flags, admin routes.
- Certificate transparency (`crt.sh`) and passive DNS for the **in-scope** domains only. New hosts you
  find are reported as attack-surface observations and are **not** tested unless the user adds them.
- Fingerprint the stack from headers, cookies, error pages, and paths; note versions for the CVE check.

## Phase 2 — Map and model
- Walk the app with each test account and record every request (browser devtools HAR, or a proxy such
  as Burp Suite / ZAP / mitmproxy operated by the user). Build an endpoint inventory: method, path,
  auth needed, object ids in it, role required.
- With source available: run `owasp` (and `money-safety`, `pii-guard`) and use their findings as the
  priority list. With a flow named by the user: `threat-model` it first.
- Choose checklist sections (`checklist.md`) and write them into the plan.

## Phase 3 — Vulnerability analysis (automated, rate-limited)
Optional tools. Before each run: `scope.sh check` every target, `scope.sh forbids scanning` must be
false, and the rate from `scope.sh rate` goes into the tool's own limit flag.

| Tool | Use | Safe invocation (adapt `$R` = rate) |
|---|---|---|
| `testssl.sh` | TLS protocols, ciphers, cert chain, known TLS CVEs | `testssl.sh --quiet --warnings batch host:443` |
| `nmap` | Open ports and service versions on listed IPs/hosts | `nmap -sV -T2 --top-ports 1000 --max-rate $R host` (no `-A`, no NSE `intrusive`/`dos`/`brute` scripts) |
| `nuclei` | Known CVEs, exposures, misconfigurations | `nuclei -u URL -rl $R -c 2 -etags dos,fuzz,intrusive,brute -severity medium,high,critical` |
| ZAP baseline | Passive scan while spidering | `zap-baseline.py -t URL -m 2` (active scan only with the user's go-ahead) |
| `ffuf` | Content discovery | `ffuf -u URL/FUZZ -w small-list.txt -rate $R -mc 200,204,301,302,401,403` — small wordlists only |
| `sqlmap` | Confirm one suspected injection parameter | `sqlmap -u URL --batch --level 1 --risk 1 -p param --technique=BT --delay <1/rate>` — never `--risk 3` (may run UPDATE/DELETE-shaped payloads), never `--dump` |
| `jwt_tool` | JWT algorithm/claim tests on a token you own | Offline checks and tampered-token replay against your own session only |
| dependency/CVE | Version → advisories | Match fingerprinted versions against vendor advisories, OSV and the CISA KEV catalog |

Treat tool output like `owasp`'s `scan.sh`: candidates to confirm by hand, with known false-positive
rates (nuclei version detections, ZAP "possible" findings). A tool hit alone is never a finding.

## Phase 4 — Manual testing
Work through `checklist.md`. Record for each test case: tested / not applicable / not tested (and
why). That record becomes the coverage section of the report.

Testing with two accounts is the core technique. Keep two clean sessions (A and B) side by side;
for every request A can make, replay it with B's cookie or token, with no credentials, and with
A's ids swapped for B's.

## Phase 5 — Proof
For each candidate, the smallest request that proves impact. Prefer, in order: a response difference
(B sees A's record), a deterministic side effect on a test account, a time delay of 3–5 seconds
repeated three times, an out-of-band callback to the user's own host. Save the request/response pair
to `evidence/<finding-id>.txt` with secrets and personal data redacted (`Authorization: Bearer
eyJ…[redacted]`, `"pan": "ABCDE1234F"` → `"pan": "XXXXX1234X"`).

## Phase 6 — Report and hand-off
`report.md`. Then clean up: list or delete test data, uploaded files, created accounts. Record the end
time.

## Rate and noise
- Scripts and tools share the budget: two tools at `rate` each is double the rate.
- Use the WAF as a signal, not an obstacle. Report "a WAF blocked X" as context; bypassing the client's
  WAF is in scope only if the user says so. A vulnerability behind a WAF is still a vulnerability; the
  WAF is a compensating control that lowers likelihood, and the report says so.

## Evidence hygiene
- `vapt-report/` goes in `.gitignore`. Never commit evidence, tokens or captured responses.
- Do not paste evidence into public tools (online decoders, pastebins, public OAST services).
- Delete raw captures after the report is accepted, or hand them to the client as agreed.
