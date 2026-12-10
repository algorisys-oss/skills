# Scoring: CVSS 4.0 and report severity

Every confirmed finding gets a **CVSS 4.0 base vector** and a **report severity**. Use CVSS 3.1 instead
only when the client's process requires it, and say which version the report uses.

## CVSS 4.0 base metrics

| Metric | Values | Question to answer |
|---|---|---|
| AV Attack Vector | N network · A adjacent · L local · P physical | From where can it be exploited? Internet-facing web/API = N |
| AC Attack Complexity | L low · H high | Must the attacker defeat a protection (ASLR, unpredictable secret) they cannot control? |
| AT Attack Requirements | N none · P present | Does it depend on conditions outside the attacker's control (a race window, a specific deployment config, MITM position)? |
| PR Privileges Required | N none · L low · H high | Unauthenticated = N; any customer account = L; admin/staff = H |
| UI User Interaction | N none · P passive · A active | Does a victim need to do something? Visiting a page = P; clicking/submitting = A |
| VC / VI / VA | H · L · N | Confidentiality, integrity, availability impact on the **vulnerable system** (the app) |
| SC / SI / SA | H · L · N | Impact on **subsequent systems** (the victim's browser, downstream services, other tenants' systems) |

Vector form: `CVSS:4.0/AV:N/AC:L/AT:N/PR:L/UI:N/VC:H/VI:N/VA:N/SC:N/SI:N/SA:N`.

**Numbers.** CVSS 4.0 scores come from a lookup table, not a formula you can do in your head. Compute
them with the FIRST calculator (https://www.first.org/cvss/calculator/4-0) or a library (e.g.
`cvss` on PyPI, which supports v4). If you cannot run one, give the vector and the band you expect, and
mark the number `pending`. Never print a made-up score.

**Bands:** None 0.0 · Low 0.1–3.9 · Medium 4.0–6.9 · High 7.0–8.9 · Critical 9.0–10.0.

**Threat metric.** Add `E:A` (attacked) when a component CVE is in the CISA KEV catalog or you have
evidence of exploitation in the wild, `E:P` when a public proof of concept exists. Report the result as
CVSS-BT.

## Typical vectors (calibrate, do not copy blindly)

| Finding | Vector | Expected band |
|---|---|---|
| Unauthenticated SQL injection, full DB read/write | `AV:N/AC:L/AT:N/PR:N/UI:N/VC:H/VI:H/VA:H/SC:N/SI:N/SA:N` | Critical |
| BOLA: any customer reads another customer's KYC documents | `AV:N/AC:L/AT:N/PR:L/UI:N/VC:H/VI:N/VA:N/SC:N/SI:N/SA:N` | High |
| BOLA that also allows changing the other customer's payout account | `AV:N/AC:L/AT:N/PR:L/UI:N/VC:H/VI:H/VA:N/SC:N/SI:N/SA:N` | High–Critical |
| Admin function reachable by a customer (BFLA) | `AV:N/AC:L/AT:N/PR:L/UI:N/VC:H/VI:H/VA:L/SC:N/SI:N/SA:N` | High–Critical |
| Password-reset link poisoning (victim clicks emailed link) | `AV:N/AC:L/AT:N/PR:N/UI:A/VC:H/VI:H/VA:N/SC:N/SI:N/SA:N` | High |
| Stored XSS by a customer that runs in the staff backoffice | `AV:N/AC:L/AT:N/PR:L/UI:P/VC:N/VI:N/VA:N/SC:H/SI:H/SA:N` | Medium–High |
| Reflected XSS | `AV:N/AC:L/AT:N/PR:N/UI:A/VC:N/VI:N/VA:N/SC:L/SI:L/SA:N` | Medium |
| CORS reflects any origin with credentials, sensitive API | `AV:N/AC:L/AT:N/PR:N/UI:P/VC:H/VI:N/VA:N/SC:N/SI:N/SA:N` | Medium–High |
| Double-spend race on wallet withdrawal | `AV:N/AC:L/AT:P/PR:L/UI:N/VC:N/VI:H/VA:N/SC:N/SI:N/SA:N` | High |
| No OTP attempt limit (6-digit OTP) | `AV:N/AC:L/AT:N/PR:N/UI:N/VC:H/VI:H/VA:N/SC:N/SI:N/SA:N` with AT:P if the OTP expires fast | High |
| SSRF reaching internal services (no metadata creds) | `AV:N/AC:L/AT:N/PR:L/UI:N/VC:L/VI:N/VA:N/SC:H/SI:L/SA:N` | Medium–High |
| Missing HSTS / CSP / clickjacking header, no demonstrated attack | report without CVSS or with a low vector | Low / Info |
| Version disclosure | — | Info |

## Report severity

Start from the CVSS band. Adjust **at most one level**, and write the reason in the finding:
- **Up** for: money movement or ledger integrity, regulated data at scale (card data, Aadhaar, KYC
  documents), a KEV-listed component, an issue reachable with zero interaction across all customers.
- **Down** for: a strong compensating control you verified (the WAF blocks every variant you tried;
  exploitation needs a staff account plus physical access), or test-only data with no production twin.

`findings.tsv` uses the lower-case report severity: `critical` `high` `medium` `low` `info`.

## Prioritising remediation

For a remediation plan, order by: confirmed and exploitable without authentication → KEV/exploited
components → access control and money flows → everything else by severity. A common SLA in Indian
BFSI programmes is critical 7–15 days, high 30 days, medium 60–90 days; use the client's own policy if
they have one.
