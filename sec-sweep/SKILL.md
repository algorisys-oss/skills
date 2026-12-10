---
name: sec-sweep
description: Run a full security pass over a repo by orchestrating the detective skills (owasp, pii-guard, money-safety, audit-trail, resilience, regtech, ai-sec, infra-sec, mobile-sec), then adversarially verify each finding to kill false positives, deduplicate across skills, diff against an accepted baseline, and emit one ranked report plus SARIF 2.1.0 for CI. Also grades already-applied fixes against security gates. Use when the user asks to "run sec-sweep", "full security sweep", "run all the security skills", "verify these findings", "are these findings real", "check for false positives", "emit SARIF", "security baseline", "validate these fixes", "security gate for CI", or invokes /sec-sweep. Built for banking/NBFC/fintech/ecommerce repos.
user-invocable: true
---

# sec-sweep

The layer above the detective skills. It does not scan for anything itself — it **sequences** the
skills that do, then adds the four stages none of them have: adversarial verification, cross-skill
deduplication, a findings baseline, and machine-readable output.

The problem it solves: running nine security skills over one repo produces nine reports, overlapping
findings, no way to tell a new issue from one accepted six months ago, and a false-positive rate that
gets the whole report ignored. This produces **one ranked list of findings that survived an attempt
to refute them**, plus a SARIF file CI can gate on.

Detection depth stays where it belongs — in the owning skill's `references/`. This skill owns the
pipeline.

## Default behavior

- **Report, do not auto-modify.** Same contract as every sibling skill. `--fix` delegates to the
  owning skill; only `confirmed` findings are eligible.
- **Default scope is the whole repository.** A path or flag narrows it.
- **Refuted findings are dropped from the report and from SARIF**, but always listed in a dropped
  appendix with the reason — never silently deleted.
- **Artifacts go in `security-sweep/`** at the repo root. Add it to `.gitignore` except for
  `.sec-baseline.tsv`, which is meant to be committed.

## Invocation

```
/sec-sweep                     Full pass over the repo: threat-model → skills → dedup → verify → report
/sec-sweep <path>              Narrow to a directory or file
/sec-sweep --diff              Changed files only (uncommitted + branch vs base) — PR use
/sec-sweep --staged            Staged files only — pre-commit use
/sec-sweep --quick             Skip threat-model and verification; dedup only. Fast PR gate
/sec-sweep --skills a,b,c      Restrict which detective skills run (default: all applicable)
/sec-sweep --verify            Re-run only the refute pass over an existing findings.tsv
/sec-sweep --sarif             Emit SARIF 2.1.0 from an existing findings.tsv
/sec-sweep --baseline-update   Accept the current findings as the baseline
/sec-sweep --validate          Grade already-applied fixes against the security gates
/sec-sweep --fix [scope]       Delegate fixes for confirmed findings to their owning skills
```

Parse into a **scope**, a **mode** (report — default — or fix/verify/validate/sarif), and a **skill
set**. `--verify`, `--sarif`, `--validate`, and `--baseline-update` operate on an existing
`security-sweep/findings.tsv` and do not re-scan.

## Workflow

### 1. Scope and select skills
Detect languages and domain (manifests: `package.json`, `pyproject.toml`/`requirements.txt`,
`mix.exs`, `go.mod`, `Cargo.toml`), plus LLM/agent/MCP code, pipeline and infrastructure files, and
mobile app projects. Then pick the detective skills that can actually find something here — running
`money-safety` on a static site wastes a pass and dilutes the report:

| Run | When |
|-----|------|
| `owasp` | Always |
| `pii-guard` | Any personal or payment data — user models, KYC, logs of request bodies |
| `money-safety` | Ledger, wallet, payment, transfer, refund, fee, settlement code |
| `audit-trail` | Money movement, KYC/AML decisions, role/limit changes, auth, data export |
| `resilience` | Outbound integrations — gateway, UPI/NPCI, bureau, KYC vendor, any HTTP client |
| `regtech` | Regulated data — cardholder, KYC/PII, cross-border |
| `ai-sec` | Any LLM provider SDK, agent framework, vector store, MCP server or MCP config file |
| `infra-sec` | CI workflows, Dockerfiles/Compose, Kubernetes/Helm, Terraform/OpenTofu or cloud policy files |
| `mobile-sec` | Android, iOS, React Native or Flutter app source, or Firebase/Supabase rules |
| `vapt` | **Never auto-run.** Only when the user supplies a running target and a valid `vapt-scope.txt`; otherwise import an existing `vapt-report/*/findings.tsv`. A vapt proof turns a matching static finding `confirmed` |

State which you ran and which you skipped, with the reason. Never imply coverage you did not perform.

### 2. Threat-model first (skipped under `--quick`)
Before scanning, spend a short pass deciding **where to look hardest**. Use `threat-model` on the
one or two highest-value flows in scope (or read an existing `docs/threat-models/*.md` if present)
and derive a priority list: which entry points cross a trust boundary, which handle money or PII,
which are unauthenticated.

This is cheap and it changes the whole report — findings on a prioritised path get verified first and
ranked higher, and a threat with no implemented mitigation becomes a finding in its own right
(`SKILL = threat-model`, `LINE = 0`).

Skip for `--diff`/`--staged` scopes; the changed files are already the priority.

### 3. Run the detective skills
Run each selected skill over the scope. They are independent — nothing in one's output feeds
another's input — so run them concurrently where the harness allows.

Take each skill's findings; do **not** re-derive its analysis. If a skill reports nothing, record that
— "owasp: 0 findings" is information, an omitted skill is not.

### 4. Normalise to `findings.tsv`
Write every finding as one row of `security-sweep/findings.tsv`. Format, columns, and rules are in
`references/findings.md` — read it before writing the file. Leave `FINGERPRINT` as `-` and `VERDICT`
as `unverified`, then:

```sh
scripts/fingerprint.sh security-sweep/findings.tsv
```

Fingerprints are derived from the rule id, file, and normalised source-line text — never the line
number — so a finding keeps its identity when code moves above it.

### 5. Deduplicate across skills
Several skills will flag the same line. Collapse them per `references/dedup.md`: group by location, pick
the owning skill, fold the others in as annotations, reconcile severity to the highest.

The trap that file exists to prevent: **not everything on the same line is a duplicate.** A missing
authz check and a missing audit record on one endpoint are two findings with two different fixes.
Merging them loses one.

### 6. Verify — the refute pass (skipped under `--quick`)
The stage that makes the report worth reading. Read `references/verify.md` and follow it.

For each finding at `critical`/`high`, each `heuristic`-confidence finding, and everything you intend
to fix: try to **prove it wrong**. Three lenses — is it actually reachable from attacker-controlled
input; is there a compensating control the grep could not see (global middleware, a framework default,
a validation pipe); what concretely does an attacker send and get.

**If reachability cannot be established, the verdict is `refuted`, not `plausible`.** Uncertainty is
not evidence. The narrow exception is auth, crypto, money, and payment paths, where uncertainty goes
to `plausible` for human review.

Write the verdict to column 9. Every refuted finding goes in the dropped appendix with its reason, so
a reviewer can catch a wrongly-refuted critical.

### 7. Diff against the baseline
```sh
scripts/baseline.sh security-sweep/findings.tsv        # NEW / KNOWN / FIXED, exit 1 if any NEW
scripts/baseline.sh --quiet security-sweep/findings.tsv # summary only — drops straight into CI
```

`NEW` is what a gate should fail on. `KNOWN` goes in a collapsed section. `FIXED` means the signature
is gone — confirm it was actually fixed rather than moved or renamed before pruning it with
`--baseline-update`. Refuted findings never enter the baseline; a false positive is not an accepted
risk.

### 8. Report
Write `security-sweep/report.md` and summarise inline. Lead with one line: counts by severity, split
new vs known, and how many findings were refuted. Then the ranked findings — ordering rules are at
the end of `references/dedup.md`; `confirmed` before `plausible`, critical first, new before known.

Per finding: severity + verdict, owning skill and rule, `file:line` as a clickable link, what and why
*in this code*, and the fix. Then the dropped appendix, then a coverage note — skills run, skills
skipped, what was and was not verified, scope if narrowed.

### 9. SARIF (on `--sarif`, or whenever CI is the consumer)
```sh
scripts/sarif.sh > security-sweep/findings.sarif
scripts/sarif.sh --min high > security-sweep/findings.sarif    # gate on critical+high only
```
Deterministic, no model in the loop, no `jq` or Python needed. Refuted findings are excluded by
default. Upload with `github/codeql-action/upload-sarif`.

### 10. Fix (only on `--fix`) and validate
Fixing is **delegated, not reimplemented** — hand each finding to its owning skill so the fix comes
from that skill's reference patterns and the two never diverge. Only `confirmed` findings are
eligible; never modify code on an unverified or `plausible` finding.

Then grade the fixes against `references/validate.md` — five gates (vulnerability actually closed,
no new vulnerability, behaviour preserved, right layer, minimal) from two lenses (security architect,
penetration tester). A fix that fails a gate leaves its finding **open**; write it back as
`confirmed` and keep it out of the baseline.

The gate that catches the most: a fix that moved the dangerous call behind a wrapper so the scanner
stops matching while the data flow is unchanged.

## Boundaries

- **It orchestrates; it does not detect.** Coverage is exactly the union of the skills it runs, so
  every one of their boundaries applies here. It is not a penetration test — `vapt` is, and its
  findings.tsv can be merged in.
- **Verification reduces false positives; it does not eliminate them, and it can produce false
  negatives.** A wrongly refuted critical is the worst thing this pipeline can do — which is why the
  dropped appendix is mandatory, not optional.
- **The baseline is a record of decisions, not of safety.** A finding in it is accepted, not fixed.
- **`--quick` skips threat-modelling and verification.** Its output is unverified by definition; say
  so rather than presenting it as a full sweep.
- Operate in a defensive posture: identify and remediate. Do not produce working exploits beyond the
  minimum needed to confirm a finding.

## Resources

- `references/findings.md` — the `findings.tsv` format, fingerprints, baseline, SARIF mapping.
- `references/verify.md` — the adversarial refute pass: lenses, verdicts, the default-to-refuted rule.
- `references/dedup.md` — cross-skill ownership map, what must never be merged, ranking order.
- `references/validate.md` — the five fix-validation gates and the two grading lenses.
- `scripts/fingerprint.sh` — stable finding identity (POSIX shell + sha1).
- `scripts/baseline.sh` — NEW/KNOWN/FIXED triage; exits 1 on new findings, for CI.
- `scripts/sarif.sh` — deterministic SARIF 2.1.0 emitter (POSIX awk; no jq, no Python).
- Sibling skills: `owasp`, `pii-guard`, `money-safety`, `audit-trail`, `resilience`, `regtech`,
  `ai-sec`, `infra-sec`, `mobile-sec` (detection + fixes), `threat-model` (design-level
  prioritisation), `vapt` (dynamic proof).
