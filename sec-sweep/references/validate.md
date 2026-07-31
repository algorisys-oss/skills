# Fix validation

A disappeared grep signature is not a validated fix.

Every detective skill in this repo re-runs its scanner after `--fix` and confirms the pattern is
gone. That check answers "does the scanner still complain?" — which a fix can satisfy without
actually being a fix. This pass answers the question that matters: **is the vulnerability gone, is
the behaviour intact, and is the fix the right one?**

## When it runs

`/sec-sweep --validate`, after fixes have been applied (by `--fix`, by an owning skill, or by hand).
It is **read-only** — it grades, it does not patch. If a fix fails a gate, report it and let the
owning skill redo it.

Validate every fix applied to a `critical` or `high` finding. For `medium` and below, validate any
fix that touched auth, crypto, money, or a data model.

## The gates

A fix passes only if it clears all five. Grade each `pass` / `fail` / `n-a` with a one-line reason.

### Gate 1 — The vulnerability is actually closed

Re-run the *reachability* trace from `verify.md` Lens 1 against the patched code. The original
attacker input must no longer reach the sink, or must no longer be dangerous when it arrives.

Fails when the fix is **signature suppression** rather than remediation. Watch for:

- The dangerous call moved into a helper, a different file, or behind a wrapper — the scanner stops
  matching, the data flow is unchanged.
- A denylist added where an allowlist was needed (`replace("<script>", "")`).
- Escaping applied in the wrong context — HTML-escaping a value that lands in a JS string literal, or
  a URL, or an attribute.
- Validation added on one route while the same sink is reachable from another.
- A `# nosec` / `// eslint-disable` / `@ts-ignore` / `#nosemgrep` comment added. This is never a fix.
- The check added *after* the dangerous operation rather than before it.

### Gate 2 — No new vulnerability introduced

The fix is new code, and new code has bugs. Specifically check:

- A path-traversal fix using `startsWith` on a non-normalised path (`../` still passes).
- A redirect allowlist matched with `startsWith` against a host (`evil.com` matches
  `https://good.com.evil.com` when checked against the full URL).
- A regex validator that is catastrophically backtracking, or missing `^`/`$` anchors.
- Auth added to the handler but not to a sibling route, a batch endpoint, or a GraphQL resolver
  reaching the same data.
- A secret moved out of source into a config file that is still committed.
- Error handling that now leaks a stack trace or an internal path.

### Gate 3 — Behaviour is preserved

The fix must not break the feature. Look for:

- **Legitimate input now rejected** — a validator stricter than the real data (names with apostrophes,
  international phone formats, unicode addresses, an Aadhaar with spaces).
- **A changed contract** — response shape, status code, or error format that a caller depends on.
- **A migration implied but not written.** `md5` → `bcrypt` changes the stored-hash format; encrypting
  a plaintext column changes reads for every existing row; adding a `NOT NULL` needs a backfill.
  If the fix needs a migration and there is no migration, that is a **fail**, not a note.
- **Tests.** Run the suite if there is one. If tests were changed as part of the fix, read the diff —
  a test loosened to accommodate a fix is a red flag, and a control weakened to make a test pass is
  an automatic fail.

### Gate 4 — The fix is at the right layer

A correct fix in the wrong place is a fix that will be bypassed by the next endpoint.

- Input validation belongs at the trust boundary, not scattered at each sink.
- Authorisation belongs in middleware or a policy layer when every route needs it, not copy-pasted
  into one handler.
- Output encoding belongs at the point of output, where the context is known.
- If the same defect exists at ten call sites and the fix touched one, the other nine are still open.
  **Grep for siblings** — this is the highest-value check in this pass.

### Gate 5 — Minimality

The fix should be the smallest change that closes the finding. Flag:

- Unrelated refactoring bundled in — it hides the security change from review.
- A dependency added for something the standard library or existing framework already does.
- A control tightened far beyond the finding (turning off a feature rather than securing it), which
  will get reverted under delivery pressure and take the fix with it.

## Two lenses, not one

Grade each fix from two perspectives. They catch different things, and running them separately
catches more than running them together.

**The security architect** asks: is this the right control, at the right layer, consistent with how
the rest of the codebase does it? Does it hold when the next developer adds a similar endpoint? Are
the other nine call sites fixed too? — Owns gates 1, 4, 5.

**The penetration tester** asks: given this patched code, how do I still get through? Assume the fix
is bypassable and go looking — encoding tricks, a different route to the same sink, a race between
check and use, the second-order path. — Owns gates 1, 2.

When only one lens is affordable, run the penetration tester. Bypass is the more common failure.

## Verdicts

| Verdict | Meaning |
|---------|---------|
| `validated` | All applicable gates pass. Note anything still needing human security review. |
| `needs-review` | Gates pass but something is uncertain — behaviour risk, an implied migration, a control the tests do not cover. |
| `validation-failed` | A gate failed. State which gate, why, and what the fix should have been. Do **not** mark the original finding fixed. |

## Reporting

```markdown
## Fix validation

| Finding | Location | Verdict | Notes |
|---|---|---|---|
| SQL injection in user lookup | `src/routes/user.ts:42` | `validated` | Parameterized. Grepped for siblings: 3 other `db.query` concatenations found and fixed in the same pass. |
| Path traversal in file download | `src/routes/files.ts:19` | `validation-failed` | Gate 2 — `startsWith(UPLOAD_DIR)` runs on the raw path; `path.resolve()` first, then compare. `../` still escapes. |
| PAN in transaction log | `src/log.ts:8` | `needs-review` | Gate 3 — masking is correct, but existing log records still hold full PANs. Retention/purge is a separate task; raised as a new finding. |
```

**A `validation-failed` fix leaves its finding open.** Write it back to `findings.tsv` with
`VERDICT = confirmed` so it stays in the report and out of the baseline. A fix that failed validation
must never be what closes a finding.
