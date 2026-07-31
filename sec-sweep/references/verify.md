# Adversarial verification — the refute pass

The single most valuable stage in the pipeline, and the one every scanner skips.

## Why a separate pass

A skill that produces a finding is a poor judge of it. It has already committed to the pattern being
dangerous, it has the matched line in context, and its next token is far more likely to justify the
finding than to kill it. "Triage each hit in context" — which every detective skill in this repo
already instructs — is confirmation, not verification.

So verification is a **separate pass with the burden of proof inverted**. Approach each finding as
though your job is to prove it wrong, and let only the ones that survive through.

This is what keeps a security report readable. A 60-finding report where a third are false positives
gets skimmed once and ignored; a 22-finding report where every entry is real gets fixed.

## What to verify

Verification costs real effort, so spend it where a false positive is expensive:

- **Always:** every `critical` and `high` finding.
- **Always:** every finding you intend to auto-fix under `--fix`, at any severity. Never modify code
  on the strength of an unverified finding.
- **Always:** every finding whose `CONFIDENCE` is `heuristic` — those came straight off a grep.
- **Skip:** `low`/`info` findings you are only reporting, and `KNOWN` findings already in the
  baseline (they were verified when first accepted).

Findings you skip keep `VERDICT = unverified`. Say so in the report rather than implying they passed.

## The protocol

For each finding under verification, run these three lenses. They are ordered by how often they kill
a finding — reachability first, because that is where most false positives die.

### Lens 1 — Reachability

*Does attacker-controlled input actually reach this sink, on a path that actually executes?*

Trace backwards from the sink to an entry point. Do not accept "it looks like user input"; find the
request/queue/file/CLI boundary it came from. The finding dies here if:

- The value comes from **config, an env var, a constant, or an internal enum** — not from a request.
- The value is **already constrained** by an upstream type, allowlist, cast, or ORM.
- The code is **not reachable in production** — a test fixture, seed script, migration, example, a
  `dev`-only branch, or an unreferenced/dead export. Check this before anything else; it is the
  single most common false positive in a whole-repo scan.
- The call is **not actually invoked** — a helper nobody imports.

### Lens 2 — Compensating control

*Is there already a control that neutralises this, somewhere the grep could not see?*

This is where per-file scanning fails hardest, because controls in modern frameworks are declared
somewhere else entirely. Go look:

- **Middleware / guards registered globally** — an auth guard in `app.module.ts`, an authz middleware
  in `server.ts`, a `before_action` in a base controller, a Phoenix pipeline. An endpoint that "has
  no ownership check" may be behind a router-level tenant scope.
- **Framework defaults that are already safe** — React escapes interpolated content, Ecto
  parameterises by default, Go's `html/template` auto-escapes (`text/template` does not — that
  distinction is the whole finding), Django templates auto-escape, `helmet()` mounted at the app level.
- **A global validation layer** — a NestJS `ValidationPipe` in `main.ts`, a Zod/Pydantic schema
  applied by a wrapper, an OpenAPI request validator.
- **Infrastructure** — a WAF, an API gateway doing authn, a private subnet with no egress (which
  changes SSRF severity, though rarely to zero).
- **A check a few lines up** — the allowlist test three lines above the sink that the grep window
  missed.

A compensating control does not always kill the finding — defence in depth is legitimate. But it
**must** change the severity, and you must name the control and its location.

### Lens 3 — Exploitability and impact

*Concretely: what does the attacker send, and what do they get?*

Write the attack in one sentence: the input, the path, the outcome. If you cannot, the finding is at
best `plausible`.

Then check the impact is what the severity claims. A reflected XSS in an authenticated admin-only
page is not the same as one on the login page. An IDOR that exposes a public display name is not the
same as one that exposes a bank statement. Downgrade or upgrade accordingly.

## Verdicts

Write the result to column 9 of `findings.tsv`:

| Verdict | Meaning | What happens to it |
|---------|---------|--------------------|
| `confirmed` | Reachable, no sufficient control, impact articulated | Reported; eligible for `--fix` |
| `plausible` | Survives refutation but a step could not be proven (e.g. reachability depends on runtime config) | Reported, clearly marked, **not** auto-fixed |
| `refuted` | A lens killed it | Moved to the dropped appendix with the reason |
| `unverified` | Not put through this pass | Reported as-is, marked unverified |

### Default to refuted

**If you cannot establish reachability, the verdict is `refuted`, not `plausible`.** Uncertainty is
not evidence. This rule is what makes the pass actually reduce noise rather than relabel it — without
it, everything drifts to `plausible` and nothing is ever dropped.

The exception, and it is narrow: if the code sits on an authentication, authorisation, cryptographic,
or payment path, uncertainty resolves to `plausible` and gets human review. Being wrong is cheap in a
static asset handler and expensive in a token validator.

## Never silently delete a refuted finding

Every refuted finding goes into a **dropped-findings appendix** in the report, with its refutation
reason:

```markdown
<details><summary>Dropped findings (7) — refuted during verification</summary>

| Finding | Location | Why it was dropped |
|---|---|---|
| SQL injection in report builder | `src/reports/build.ts:88` | The interpolated value is a column name from an internal `const COLUMNS` allowlist, never from the request. |
| Missing auth on `/api/orders/:id` | `src/routes/orders.ts:14` | `requireAuth` + `scopeToTenant` are applied to the whole `/api` router in `src/server.ts:31`. |
</details>
```

Two reasons this matters. It lets a reviewer catch *your* mistake — a wrongly refuted critical is the
worst outcome this pipeline can produce, and hiding it makes it unfindable. And it stops the next run
from re-litigating the same hit with no memory of why it was dropped.

## Running multiple skeptics

For a `critical` finding, or one where the lenses disagree, verify more than once **with different
lenses rather than repeating the same one** — one pass arguing reachability, one arguing the
compensating control, one arguing impact. Redundant identical checks mostly reproduce the same blind
spot; diverse ones catch different failure modes.

Majority rules: two of three refutations kills it. Record the disagreement in the report when the
panel splits on a critical — a split verdict is itself a signal for human review.

## Re-running verification alone

`/sec-sweep --verify` re-runs only this pass over an existing `findings.tsv`, rewriting column 9.
Useful after you have manually corrected severities, or when a first run was `--quick`.
