# Deduplication and ownership

Six detective skills scanning one repo will report the same line more than once. A PAN in a log
statement is a `pii-guard` finding *and* an `audit-trail` finding *and* a `regtech` PCI Req. 3 gap.
All three are correct. Reporting all three is not.

This file decides which finding survives, which gets folded in as an annotation, and which pairs only
*look* like duplicates.

## Step 1 — Group by location

Group findings sharing the same `FILE` and a `LINE` within ±3 (a scanner may anchor on the log call
while another anchors on the string concatenation feeding it). Findings with `LINE = 0` group by
`FILE` alone.

Within a group, findings are duplicates only if they describe **the same defect with the same fix**.
That test matters — see step 3.

## Step 2 — Pick the owner

The owner is the skill whose fix you would actually apply. One finding survives with that skill in
column 3; the others are folded into its `DESCRIPTION` as annotations.

| Overlap | Owner | Why |
|---------|-------|-----|
| PII/PAN/Aadhaar in a log line | `pii-guard` | Owns the masking and redaction patterns; the fix is its fix |
| Hardcoded secret / key in source | `owasp` | `SECRETS` is an owasp category; `regtech` maps it to PCI Req. 3.5 as an annotation |
| Weak or missing crypto, TLS off | `owasp` | `regtech` annotates with PCI Req. 4 / RBI |
| Missing idempotency on a payment endpoint | `money-safety` | `resilience` explicitly defers operation idempotency to it |
| Retry without backoff, no timeout, no breaker | `resilience` | Reliability of the integration, not correctness of the money |
| Race on a balance or double-spend | `money-safety` | `owasp` Cat 19 covers races generally; money wins when money moves |
| Race on a non-financial state transition | `owasp` | Cat 19 |
| Unbounded retention, no erasure path | `regtech` | DPDP/GDPR obligation, not a code vulnerability |
| Missing consent gate | `regtech` | Same |
| Cross-border/residency violation | `regtech` | Same |
| Missing audit record for a sensitive op | `audit-trail` | Nobody else covers it |
| Mutable / tamper-evident-less audit store | `audit-trail` | Same |
| Broken access control on an endpoint | `owasp` | A01 is the vulnerability; see step 3 for the audit-trail interaction |
| Model output reaching SQL/shell/HTML in LLM code | `ai-sec` | The fix starts with schema-validating the output; `owasp` annotates with the sink's injection category |
| Prompt injection, excessive agency, agent/MCP risks | `ai-sec` | `owasp` Cat 20 is only a summary that points to it |
| Anything in a CI workflow, Dockerfile, Compose, Kubernetes or Terraform file | `infra-sec` | Includes the `owasp` A03 CI rules (unpinned actions, `curl \| sh`) when they hit a pipeline file |
| Vulnerable dependency or missing lockfile | `owasp` | A03; `infra-sec` and `mobile-sec` annotate only |
| Anything in mobile app source, manifests, plists or Firebase rules | `mobile-sec` | Hard-coded secrets there too: the fix is rotation and a backend proxy, which `mobile-sec` describes |
| Client-side check in a mobile app that the backend does not re-enforce | `owasp` | The fix is on the server (A01); `mobile-sec` annotates with the client location |
| Threat with no implemented mitigation | `threat-model` | Design-level; keep `LINE = 0` |
| Dynamic `vapt` finding at the same code location as a static one | the static skill | It owns the fix; the vapt proof sets the verdict to `confirmed` and is cited in the description |
| Dynamic `vapt` finding with no code location | `vapt` | Keep the asset URL as `FILE`, `LINE = 0`; hand to the skill named in its `Fix owner` |

When two skills genuinely tie, prefer the more specific one — the skill whose reference file contains
the actual fix pattern.

## Step 3 — Do not merge these

Same line, genuinely different defects, each needing its own fix. Merging them loses one.

- **Missing authz check** (`owasp` A01) vs **missing audit record** (`audit-trail`) on the same
  endpoint. Adding the ownership check does not create the audit trail; adding the audit log does not
  stop the IDOR. Two findings.
- **PII in a log** (`pii-guard`) vs **that log being the only audit record** (`audit-trail`). Masking
  the field is the first fix; the second is that a masked log no longer satisfies the audit
  requirement, so a proper audit event is needed. Two findings, and they interact — say so.
- **Float used for money** (`money-safety`) vs **rounding at the wrong step** (`money-safety`). Same
  skill, different defects, different fixes.
- **No timeout** (`resilience`) vs **retry on a non-idempotent call** (`money-safety` /
  `resilience`). Adding a timeout makes the second one *worse*, not better. Never collapse these —
  the ordering of the fixes is the finding.
- The **same rule at different call sites**. Ten SQL injections in ten files are ten findings, even
  though it is one bad habit. Group them in the report under one heading, but keep ten rows in the
  TSV — each needs its own fix and its own fingerprint.

## Step 4 — Reconcile the merged fields

When findings do merge:

- **`SEVERITY`** — take the **highest**, and say why in the description. If `pii-guard` calls a PAN
  leak `high` and `regtech` calls it `critical` because it is cardholder data under PCI, it is
  `critical`.
- **`CONFIDENCE`** — take the highest too. Two independent skills flagging the same line is genuine
  corroboration; a heuristic hit confirmed by a second skill is at least `probable`.
- **`RULE_ID`** — the owner's.
- **`CWE`** — the most specific one available. `CWE-89` beats `CWE-20`.
- **`DESCRIPTION`** — the owner's, then the folded annotations, as one line:
  > `Full PAN written to the request log. [regtech: PCI-DSS Req. 3.4 — PAN must be unreadable wherever stored] [audit-trail: this log is also the only record of the transaction, so masking alone leaves an audit gap]`
- **`FIX`** — the owner's fix, plus any additional step a folded finding requires. If folding in a
  finding would need a *second, separate* fix, it was not a duplicate. Go back to step 3.

## Step 5 — Note the compliance mapping, do not drop it

`regtech` findings that fold into an `owasp` or `pii-guard` finding must keep their **framework
citation** in the annotation. The whole value of `regtech` is the mapping from code to control; a
merged finding that loses "PCI Req. 3.4" is less useful than the two duplicates were.

## Order the survivors

Rank the final list by, in order:

1. **Verdict** — `confirmed` above `plausible` above `unverified`.
2. **Severity** — critical → info.
3. **Status** — `NEW` above `KNOWN` (a new critical outranks an accepted one).
4. **Blast radius** — a finding on an unauthenticated internet-facing route outranks the same finding
   on an internal admin tool.
5. **Fix cost** — cheap fixes first among equals, so the reader gets an easy win early.

That order is deliberate: it puts *what is definitely real and definitely bad and definitely new* at
the top, which is the only part of a security report most people read.
