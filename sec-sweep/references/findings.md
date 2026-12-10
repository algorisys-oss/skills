# The findings format

`sec-sweep` needs one machine-readable spine so that dedup, verification, the baseline, and SARIF
all talk about the *same* finding. That spine is a tab-separated file, `security-sweep/findings.tsv`.

Everything else — the Markdown report, the SARIF file — is generated *from* it. The report is for
humans; the TSV is the source of truth.

## Why TSV and not JSON

Because the deterministic half of this skill has to run anywhere: a CI container, a Windsurf
terminal, a laptop with no `jq` and no Python. `awk` is guaranteed by POSIX; `jq` is not. TSV also
means one finding is one line, which makes `grep`, `sort`, `wc -l`, and `git diff` work on findings
directly.

## Columns

Twelve columns, tab-separated, one finding per line. Lines starting with `#` are comments.

| # | Column | Values | Notes |
|---|--------|--------|-------|
| 1 | `SEVERITY` | `critical` `high` `medium` `low` `info` | After reconciliation (see `dedup.md`) |
| 2 | `CONFIDENCE` | `confirmed` `probable` `heuristic` | How sure you are it is real, *before* verification |
| 3 | `SKILL` | `owasp` `pii-guard` `money-safety` `audit-trail` `resilience` `regtech` `ai-sec` `infra-sec` `mobile-sec` `threat-model` `vapt` | The owning skill — who fixes it. `vapt` rows come from a dynamic test; see `vapt/references/report.md` |
| 4 | `RULE_ID` | e.g. `A05-INJECTION-SQL`, `PII-LOG-PAN` | Stable id; reuse the owning skill's category id |
| 5 | `CWE` | e.g. `CWE-89`, or `-` | One CWE; use `-` when none applies |
| 6 | `FILE` | repo-relative path | Never absolute — SARIF consumers resolve against the repo root |
| 7 | `LINE` | integer, or `0` | `0` for design-level findings with no single line |
| 8 | `FINGERPRINT` | 16 hex chars, or `-` | Leave `-`; `scripts/fingerprint.sh` fills it |
| 9 | `VERDICT` | `unverified` `confirmed` `plausible` `refuted` | Set by the verify pass (`verify.md`) |
| 10 | `TITLE` | one short line | What is wrong, in under ~80 chars |
| 11 | `DESCRIPTION` | one line | Why it is wrong *in this code*. No newlines — see below |
| 12 | `FIX` | one line | The concrete remediation |

### Hard rules

- **No literal tabs or newlines inside a field.** They are the record and field separators. Write
  prose as a single line; if you need emphasis, use ordinary punctuation.
- **Use `-` for an empty field**, never leave it blank — a blank field is indistinguishable from a
  truncated row.
- **`FILE` is repo-relative.** `src/routes/user.ts`, not `/home/you/proj/src/routes/user.ts`.
- **Emit the header as a comment**, so tools skip it and humans can read it:
  ```
  #SEVERITY	CONFIDENCE	SKILL	RULE_ID	CWE	FILE	LINE	FINGERPRINT	VERDICT	TITLE	DESCRIPTION	FIX
  ```

### Example row

```
critical	confirmed	owasp	A05-INJECTION-SQL	CWE-89	src/routes/user.ts	42	-	unverified	SQL injection in user lookup	req.params.id is concatenated into the query string; no parameterisation anywhere on this path.	Use a parameterized query: db.query('SELECT ... WHERE id = $1', [id]).
```

## Fingerprints

A fingerprint is the finding's identity across runs. `scripts/fingerprint.sh` computes it as:

```
sha1( RULE_ID \x1f FILE \x1f normalise(text of the referenced source line) )   -> first 16 hex chars
```

where `normalise()` strips leading/trailing whitespace and collapses internal whitespace runs.

The consequences are deliberate:

- **Reformatting or moving code keeps the fingerprint.** Insert 200 lines above the vulnerable line
  and it is still the same finding. This is why the line number is *not* an input.
- **Changing the vulnerable line changes the fingerprint.** A fixed finding therefore shows up as
  `FIXED` in the baseline diff, which is exactly what you want.
- **LLM wording does not affect it.** The title and description are not inputs, because they vary
  between runs and would otherwise churn the baseline on every scan.

For design-level findings (`LINE = 0`, or the file no longer exists) it falls back to
`sha1(RULE_ID \x1f FILE \x1f TITLE)`. These are less stable by nature — say so if one keeps
reappearing as new.

Run it after writing findings, before dedup:

```sh
scripts/fingerprint.sh security-sweep/findings.tsv      # fills blank/`-` fingerprints in place
scripts/fingerprint.sh --force security-sweep/findings.tsv   # recompute all
```

## The baseline

`security-sweep/.sec-baseline.tsv` records findings that have been seen and accepted, so a re-scan
can distinguish *new* from *already-known*:

```
FINGERPRINT	SEVERITY	FILE	TITLE	REASON
```

It is meant to be edited by hand — fill in `REASON` to record why something is accepted ("compensating
control at the gateway, ticket SEC-412"). `scripts/baseline.sh --update` preserves existing reasons
and comments when it regenerates.

Three buckets come out of `scripts/baseline.sh`:

- **NEW** — present now, absent from the baseline. This is what a PR gate should fail on.
- **KNOWN** — present in both. Report it, quietly, in a collapsed section.
- **FIXED** — in the baseline, gone now. The signature is gone; confirm it was actually fixed and
  not merely moved or renamed, then prune it with `--update`.

Refuted findings are never written to the baseline — a false positive is not an accepted risk, and
recording it would hide the same false positive forever instead of letting the verify pass re-kill it.

The script exits `1` when there is at least one NEW finding, so it drops into CI directly:

```yaml
- run: scripts/baseline.sh --quiet security-sweep/findings.tsv
```

## SARIF

`scripts/sarif.sh` converts the TSV to SARIF 2.1.0 with no model in the loop, so the same findings
always produce byte-identical SARIF.

```sh
scripts/sarif.sh > security-sweep/findings.sarif
scripts/sarif.sh --min high        # only critical + high
scripts/sarif.sh --include-refuted # keep refuted, emitted at level "none"
```

Mapping notes, mostly driven by what GitHub code scanning expects:

| TSV | SARIF |
|-----|-------|
| `SEVERITY` | `level` (`error`/`warning`/`note`) **and** `properties."security-severity"` (`9.0`/`7.5`/`5.0`/`3.0`/`1.0`) |
| `RULE_ID` | `ruleId` + an entry in `tool.driver.rules` |
| `FILE`, `LINE` | `locations[0].physicalLocation` — the `region` is omitted entirely when `LINE` is `0` |
| `FINGERPRINT` | `partialFingerprints."secSweep/v1"` — lets the consumer track a finding across commits |
| `CWE` | rule tag `external/cwe/cwe-89` |
| `SKILL`, `CONFIDENCE`, `VERDICT` | `properties` on the result |

`security-severity` is what GitHub reads to decide whether a finding blocks a merge; `level` alone is
not enough. Both are emitted.

**Refuted findings are excluded by default.** That is the entire point of the verify pass — a
finding the skeptic killed should not reach the CI dashboard.
