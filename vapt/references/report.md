# Report template and findings format

Output folder: `vapt-report/<YYYY-MM-DD>/` containing `report.md`, `findings.tsv`, and `evidence/`.
Add `vapt-report/` to `.gitignore` before writing anything into it.

## report.md

```markdown
# Vulnerability Assessment and Penetration Test — <application>

| | |
|---|---|
| Client / owner | <org / team> |
| Authorization | <reference from the scope file> |
| Targets | <in-scope hosts> |
| Environment | <staging / production> |
| Test window | <start – end, timezone> |
| Approach | <black-box / grey-box / white-box>; test accounts: <labels> |
| Standards | OWASP WSTG, OWASP API Security Top 10:2023, OWASP Top 10:2025, CVSS 4.0 |
| Tester | <name / team>, assisted by Claude Code `vapt` skill |
| Report version | 1.0 — <date> |

## 1. Executive summary
Three to six sentences for a non-technical reader: overall posture, the most serious risks in
business terms ("any customer could download any other customer's KYC documents"), and what to fix
first.

| Critical | High | Medium | Low | Info |
|---|---|---|---|---|
| n | n | n | n | n |

## 2. Scope and limitations
In scope, out of scope, forbidden tests, and what was not covered and why (time, access, forbidden,
not reachable). Any test that was stopped early. WAF or rate limiting that affected testing.

## 3. Methodology
Phases performed, tools and versions, test accounts and roles used, source IP(s).

## 4. Findings summary
| ID | Title | Severity | CVSS 4.0 | Asset | Status |
|---|---|---|---|---|---|
| VAPT-01 | ... | High | 8.x / pending | GET /api/v2/kyc/{id} | Open |

## 5. Findings
(one block per finding, see below, ordered by severity)

## 6. Positive observations
Controls that held up under testing (useful for the client and for auditors).

## Appendix A — Test coverage
Checklist sections and cases: tested / not applicable / not tested (reason).

## Appendix B — Attack-surface observations
Hosts, endpoints and assets discovered but out of scope — reported, not tested.

## Appendix C — Cleanup
Test data, files and accounts created, and whether they were removed.
```

## Finding block

```markdown
### VAPT-01 — <short title: weakness + where>

| | |
|---|---|
| Severity | High (CVSS 4.0 B: 8.x — `CVSS:4.0/AV:N/...`) |
| Status | Confirmed |
| Asset | `GET https://api.staging.example.com/api/v2/kyc/{id}` |
| Category | OWASP A01 Broken Access Control · API1 BOLA · CWE-639 |
| WSTG | WSTG-ATHZ-<nn> |
| Fix owner | `owasp` (A01) — code location if known: `src/kyc/controller.ts:88` |

**Description.** What is wrong, in this application, in two to four sentences.

**Steps to reproduce.**
1. Log in as test account B.
2. Send: (request, tokens redacted)
3. Observe: (response excerpt, personal data redacted)

**Impact.** What an attacker gains, in business terms, and who is affected.

**Remediation.** The specific fix, then defence in depth. Point to the owning skill's reference
(e.g. "ownership check per `owasp/references/domain-kyc-aiml.md`").

**References.** WSTG / API Top 10 / CWE links.

**Evidence.** `evidence/VAPT-01.txt`
```

Write steps so the developer can reproduce in minutes and the retest can repeat them exactly.

## findings.tsv — for sec-sweep

Same 12 columns as `sec-sweep/references/findings.md`. vapt-specific rules:

| Column | vapt value |
|---|---|
| `SKILL` | `vapt` |
| `CONFIDENCE` | `confirmed` (reproduced with proof) or `probable` (strong signal, proof forbidden by scope) |
| `RULE_ID` | `VAPT-<owasp id>-<short>`, e.g. `VAPT-A01-BOLA`, `VAPT-21-OAUTH-STATE`, `VAPT-24-GRAPHQL-ALIAS` |
| `CWE` | one CWE id |
| `FILE` | the source file if known (grey/white-box), else the asset as `https://host/path-template` with ids replaced by `{id}` |
| `LINE` | the source line if known, else `0` |
| `VERDICT` | `confirmed` for a reproduced finding — a dynamic proof is stronger than the refute pass; `plausible` for `probable` ones |
| `TITLE` | stable and generated from the rule and asset, e.g. `BOLA on GET /api/v2/kyc/{id}`, so fingerprints do not churn between runs |
| `DESCRIPTION`, `FIX` | one line each, no tabs or newlines |

When `sec-sweep` dedups, a `vapt` finding at the same code location as a static finding merges into
it: the static finding keeps its owning skill and fix, and its verdict becomes `confirmed` with the
vapt proof referenced in the description.

## Retest

On `--retest <report>`: repeat each finding's steps exactly, plus the obvious variants (other HTTP
method, other API version, other id type). Mark `Fixed`, `Not fixed`, or `Partially fixed`, with new
evidence. Add a retest table to the original report rather than rewriting it, so the audit trail
survives.
