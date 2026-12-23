# Claude Skills

A monorepo of [Claude Code](https://claude.com/claude-code) skills authored in-house.

Each top-level directory containing a `SKILL.md` is one skill. Skills are loaded by Claude Code
via [progressive disclosure](https://docs.claude.com): only the `name` + `description` are always
in context; the body loads when the skill triggers; `references/` and `scripts/` load on demand.

## Contents

### Skills (`SKILL.md`-based, symlinked into `~/.claude/skills`)

| Skill | What it does |
|-------|--------------|
| [`owasp/`](owasp/) | Identify, explain, and (on request) fix OWASP-class vulnerabilities in Node.js, TypeScript, React, SolidJS, Elixir, Python, Go, and Rust. OWASP Top 10:2025 + 15 extended categories (incl. OAuth/SAML/JWT, HTTP-layer and cross-origin attacks, OWASP API Security Top 10, ReDoS), with onboarding/KYC/backoffice/AI-ML domain checks. |
| [`money-safety/`](money-safety/) | Find financial-correctness bugs in Node.js, TypeScript, Python, Go, and Elixir — float-for-money, rounding/currency errors, missing idempotency on payment endpoints, non-atomic balance updates, double-spend races, double-entry ledger imbalance. For banking/NBFC/fintech/ecommerce ledger & payment code. `/money-safety`. |
| [`audit-trail/`](audit-trail/) | Find audit-logging gaps — sensitive operations (money movement, KYC/AML decisions, role/limit changes, auth, data export) with no audit record, records missing required fields, mutable/tamper-evident-less audit stores, and PII written into logs. Maps to PCI Req. 10 / RBI / DPDP / SOC2. `/audit-trail`. |
| [`resilience/`](resilience/) | Find reliability gaps in external integrations — calls with no timeout, retries without backoff/jitter, non-idempotent retries, missing circuit breakers/bulkheads, unbounded pools, fragile webhooks. For gateway/UPI-NPCI/bureau/KYC-vendor integrations. `/resilience`. |
| [`regtech/`](regtech/) | Map code & data flows against PCI-DSS/GDPR/SOC2 (global) and RBI/DPDP/NPCI/SEBI/Account Aggregator (India): data residency, consent, retention/erasure, encryption, PII inventory, access accountability. Orchestrates `owasp`/`audit-trail`/`money-safety` for security & logging controls. `/regtech`. |
| [`pii-guard/`](pii-guard/) | Find PII/PCI data (card PAN, CVV, income-tax PAN, Aadhaar, account number, IFSC, UPI VPA, passport, DOB, name, email, phone, biometrics) leaking into logs, error trackers, analytics, API responses, URLs, caches, and non-prod — plus plaintext-at-rest and missing masking/tokenisation. Owns the masking/redaction patterns; India-aware value formats. `/pii-guard`. |
| [`threat-model/`](threat-model/) | Produce a STRIDE threat model for a feature/endpoint/journey — enumerate the data-flow diagram and trust boundaries, derive threats per element, rate them, and map each to a concrete mitigation and the skill that owns the fix. Saves to `docs/threat-models/<feature>.md`. The preventive, design-level counterpart to the detective skills. `/threat-model <feature>`. |
| [`sec-sweep/`](sec-sweep/) | Run a **full security pass** by orchestrating the detective skills, then add the four stages none of them have: adversarially verify each finding to kill false positives, deduplicate across skills, diff against an accepted baseline, and emit one ranked report plus **SARIF 2.1.0** for CI. Also grades already-applied fixes against security gates. `/sec-sweep`. |
| [`vapt/`](vapt/) | Plan and run an **authorized** vulnerability assessment and penetration test against a running web app or API: written-authorization scope gate that fails closed, non-intrusive baseline script, WSTG + OWASP API Security Top 10 checklist with fintech business-logic and race tests, minimal-proof confirmation, CVSS 4.0 scoring, and a client-ready report plus `sec-sweep`-compatible findings. The dynamic counterpart to `owasp`. `/vapt`. |
| [`ai-sec/`](ai-sec/) | Find and fix security risks in **LLM features, agents and MCP** (JS/TS, Python, Go). OWASP Top 10 for LLM Applications 2026, OWASP Top 10 for Agentic Applications (ASI01–ASI10), and the MCP 2026-07-28 security best practices: prompt injection and the "lethal trifecta", excessive agency, model output reaching sinks, RAG tenant leaks, memory poisoning, token passthrough, tool poisoning, unpinned MCP servers. Optional authorized red-team testing with canaries. `/ai-sec`. |
| [`infra-sec/`](infra-sec/) | Find and fix misconfigurations in **CI/CD and infrastructure code**: GitHub Actions/GitLab/Jenkins (OWASP Top 10 CI/CD Security Risks — script injection, `pull_request_target`, unpinned actions, token permissions, OIDC trust), Dockerfiles and Compose, Kubernetes/Helm (Pod Security Standards restricted), Terraform for AWS/GCP/Azure (public buckets, open ingress, IAM wildcards, IMDSv1, state in repo). `/infra-sec`. |
| [`mobile-sec/`](mobile-sec/) | Find and fix risks in **mobile app source** — Android, iOS, React Native, Flutter and Firebase/Supabase rules — by OWASP Mobile Top 10 2024 mapped to MASVS 2.1: shipped secrets, client-side authorization, unbound biometrics, WebView bridges, deep links, disabled TLS validation, insecure storage, weak crypto, missing Play Integrity/App Attest. Includes RBI and NPCI expectations for Indian payment apps. `/mobile-sec`. |
| [`teachme/`](teachme/) | Teach a concept or skill through Socratic questioning + worked examples (not lectures). Runs a diagnose → worked-example → faded-example → independent-practice → spaced-retrieval loop, calibrated to the learner's level and continued across sessions via a small workspace. `/teachme <topic>`. |
| [`ui-craft/`](ui-craft/) | Improve the look, layout, and feel of a frontend — visual hierarchy, spacing, type, colour and theming, responsive behaviour, accessibility, motion, and the AI-design tells that make a page look like every other generated page. Needs no design system or product brief to start, and sizes the pass to the project, from a kata to a SaaS. `/ui-craft [quick\|pass\|audit\|slop\|tokens] [path]`. |
| [`rust-idioms/`](rust-idioms/) | Review Rust for idiomatic style and for panics, lossy `as` casts and dropped errors. No `unwrap()` or `expect()` anywhere, tests included. Also covers ownership, newtypes and enums, iterators, async on tokio, and the workspace lint block. Runs fmt, clippy and tests first. `/rust-idioms [path\|--diff]`. |
| [`go-idioms/`](go-idioms/) | Review Go for idiomatic style and for ignored errors, leaked goroutines, missing timeouts and nil traps. Also covers `%w` and `errors.Is`, context, small consumer-side interfaces, naming, table-driven tests and the modern standard library allowed by the `go.mod` version. Runs gofmt, vet and `-race` tests first. `/go-idioms [path\|--diff]`. |

#### `ui-craft` — the relaxed design pass

`ui-craft` is deliberately the informal one. It reads whatever visual truth already exists (tokens,
theme file, Tailwind config, the CSS that is there) and inherits any rule the project states in its
own `CLAUDE.md`, but it never requires a `PRODUCT.md`, a `DESIGN.md`, or a committed visual world
before it will help. Same report-by-default contract as the security skills: it says what it would
change and changes nothing until you ask.

Five sizes of pass, because a kata and a dashboard do not want the same answer:

```
/ui-craft quick [path]     3-5 concrete changes, priority order, no ceremony
/ui-craft [path]           the default pass: walk the checklist, report what matters
/ui-craft audit [path]     a finding per issue with location, cost, and fix
/ui-craft slop [path]      only the AI-tells pass: does this look generic?
/ui-craft tokens [path]    collect scattered literals into a small token set
/ui-craft <anything> --fix apply the changes
```

Depth lives in `ui-craft/references/`: `checklist.md` (the eight passes and what "good" means for
each), `slop.md` (the generic-page tells and what to do instead), and `tokens.md` (extracting a
minimal system after the fact, including two themes with `light-dark()`).

#### Using `owasp` — scan vs. fix

`owasp` **reports by default and never modifies your code unless you ask.** Fixing is opt-in:

```
/owasp                 Scan the whole repo and report findings (no changes)
/owasp <path>          Scan a directory or file
/owasp --diff          Scan only changed files (pre-commit / PR use)
/owasp --staged        Scan only git-staged files
/owasp --fix [scope]   Scan, then apply fixes
```

When fixing, it splits changes by risk:

- **Mechanical / low-risk fixes are applied directly** — e.g. parameterize a SQL query, add
  `httpOnly`/`secure`/`sameSite` cookie flags, pin a JWT algorithm, add `rel="noopener"`.
- **Behavior-changing fixes are explained and confirmed first** — auth/authz logic, removing
  deserialization, tightening CORS, redirect allowlists, or anything needing a migration (e.g.
  `md5` → `bcrypt`/`argon2` changes the stored-hash format).

It never weakens a control to make a test pass, and **re-runs the scan after fixing** to confirm
the signature is gone — flagging anything that still needs a human security review.

#### The fintech skills follow the same scan-vs-fix model

[`money-safety`](money-safety/), [`audit-trail`](audit-trail/), [`resilience`](resilience/),
[`regtech`](regtech/), and [`pii-guard`](pii-guard/) are built on the same contract as `owasp`:
**report by default, never modify code unless you pass `--fix`**, the same `<path>` / `--diff` /
`--staged` scoping, mechanical fixes applied directly while behavior-changing ones (data migrations,
consent gates, breaker thresholds, retrying a non-idempotent call) are explained and confirmed
first, and a re-scan after fixing. They cross-reference rather than duplicate each other — `regtech`
orchestrates `owasp`/`audit-trail`/`money-safety` for the security and logging controls, `resilience`
defers operation idempotency to `money-safety`, and `pii-guard` owns the masking/redaction depth that
`regtech` and `audit-trail` point at. `regtech` additionally states it is **not legal advice**.

[`threat-model`](threat-model/) is the odd one out: it is **preventive, not detective** — instead of
scanning for and fixing instances, it produces a STRIDE threat-model *document* for one flow and maps
each threat to the detective skill that owns the fix. Use it at design time; use the others to find
and fix.

#### `vapt` — testing the running app, with permission

Every other security skill here reads source code. [`vapt`](vapt/) sends requests to a running
application, so it starts with a gate: a `vapt-scope.txt` that records the written authorization, the
allowed hosts, the test window, the request rate and the forbidden tests. `scripts/scope.sh` checks
every target against it and **fails closed** — no file, no authorization line, an expired window or an
unlisted host means nothing is sent.

```
/vapt --plan                Test plan only; sends nothing
/vapt --baseline <url>      Headers, cookies, CORS, TLS, exposed .git/.env/actuator — ~25 GETs
/vapt <url>                 Baseline, then active testing after you confirm
/vapt --confirm [tsv]       Reproduce sec-sweep's static findings against the running app
/vapt --retest <report>     Re-run every proof and mark fixed / not fixed
```

It is non-destructive by default (no DoS, no spraying, no data changes outside test accounts, race
bursts capped at 10 requests), treats production as read-mostly, and stops to tell you on a critical.
Findings are confirmed with the smallest proof that shows impact, scored with CVSS 4.0, and written as
a report for the client plus a `findings.tsv` that `sec-sweep` merges with the static findings — a
static finding that `vapt` reproduces becomes `confirmed`. It never edits code; each finding names the
skill that owns the fix.

#### `sec-sweep` — the layer above the detective skills

Running six security skills over one repo gives you six reports, overlapping findings, no way to tell
a new issue from one accepted six months ago, and enough false positives that the whole thing gets
skimmed once and ignored. [`sec-sweep`](sec-sweep/) is the pipeline that fixes that. It **detects
nothing itself** — it sequences the skills that do, then adds the four stages none of them have:

- **Adversarial verification.** A separate pass with the burden of proof inverted: try to *refute*
  each finding. Three lenses — is it actually reachable from attacker-controlled input, is there a
  compensating control the grep could not see (global middleware, a framework default, a validation
  pipe), what concretely does an attacker send and get. If reachability can't be established the
  verdict is **refuted, not "plausible"** — which is what makes the pass reduce noise instead of
  relabelling it. Refuted findings are dropped from the report but always listed in an appendix with
  the reason, so a wrongly-refuted critical stays findable.
- **Cross-skill dedup.** A PAN in a log line is a `pii-guard`, `audit-trail`, *and* `regtech` finding.
  One survives with the owning skill's fix; the others fold in as annotations that keep their
  framework citations. With an explicit list of pairs that must **never** be merged — a missing authz
  check and a missing audit record on one endpoint are two findings with two different fixes.
- **A findings baseline.** Stable fingerprints derived from the rule, file, and normalised source-line
  text — never the line number — so a finding keeps its identity when code moves above it. Re-scans
  split into NEW / KNOWN / FIXED, and the script exits `1` on anything new.
- **SARIF 2.1.0 output.** Deterministic, emitted by POSIX `awk` with no `jq`, no Python, and no model
  in the loop. Feeds `github/codeql-action/upload-sarif`, GitLab, or an IDE problem pane.

```
/sec-sweep                     Full pass: threat-model → skills → dedup → verify → report
/sec-sweep --diff              Changed files only (PR use)
/sec-sweep --quick             Skip threat-model + verification — fast gate, unverified by definition
/sec-sweep --verify            Re-run only the refute pass over existing findings
/sec-sweep --sarif             Emit SARIF 2.1.0
/sec-sweep --baseline-update   Accept current findings as the baseline
/sec-sweep --validate          Grade already-applied fixes against five security gates
```

`--validate` exists because **a disappeared grep signature is not a validated fix** — the sibling
skills re-scan after `--fix` and confirm the pattern is gone, which a fix can satisfy without being
one. It grades each fix from two lenses (security architect, penetration tester) against five gates,
and the one that catches the most is a dangerous call moved behind a wrapper so the scanner stops
matching while the data flow is unchanged. A fix that fails a gate leaves its finding **open**.

Unlike its siblings, `sec-sweep` has no `scan.sh` — it has `fingerprint.sh`, `baseline.sh`, and
`sarif.sh` instead, because its deterministic half is about findings, not about code. `--fix`
delegates to the owning skill rather than reimplementing the remediation, and only `confirmed`
findings are eligible.

The design borrows four ideas from Visa's
[vulnerability agentic harness](https://github.com/visa/visa-vulnerability-agentic-harness) — verify,
dedup, SARIF, grade-the-fix — without its Python runtime, API credentials, or per-run token cost. See
[`docs/reference.txt`](docs/reference.txt) for that and every other external source this repo cites.

#### `ai-sec`, `infra-sec`, `mobile-sec` — beyond the application code

`owasp` reviews the application. Three more skills cover the code around it, with the same
report-first model, a `scripts/scan.sh` pre-filter, and `sec-sweep`-compatible findings:

```
/ai-sec                LLM calls, agents, RAG, MCP servers and configs
/ai-sec --redteam <u>  Canary-based prompt-injection testing of a running feature (needs vapt-scope.txt)
/infra-sec             .github/workflows, Dockerfile, compose, k8s/Helm, *.tf
/mobile-sec            Android, iOS, React Native, Flutter, Firebase rules
```

- **`ai-sec`** starts from one fact: any text the model reads can carry instructions, and no prompt
  stops that reliably. So it looks for the controls that sit **outside** the model — tool
  authorization with the user's own rights, schema validation of model output, human approval
  showing the real arguments, caps on steps and spend — and flags any context that combines private
  data, untrusted content and a way to send data out.
- **`infra-sec`** reads pipelines and infrastructure the way an attacker who can open a pull request
  would: which events run which code with which secrets, and what that identity can reach in the
  cloud. It reports chains as one finding (fork PR → privileged workflow → OIDC role trusted for
  `repo:org/*`). It never runs `terraform`, `kubectl` or the pipeline.
- **`mobile-sec`** treats the installed app as the attacker's. Every string is readable and every
  check can be patched, so its most serious findings are usually decisions the **backend** trusts the
  app to make. Those are handed to `owasp` as server-side fixes.

Each scanner is high-recall and needs only bash and grep. When `zizmor`, `trivy`, `checkov`,
`hadolint`, `kube-linter`, MobSF or `mcp-scan` are installed, the skills run them too and say which
ran.

#### `rust-idioms`, `go-idioms` — code a reviewer would send back

The security skills look for exploitable code. These two look for code that works today and
breaks later: a panic on input, an error dropped on the floor, a goroutine nobody waits for, a cast
that truncates. Then they look for code that fights the language.

```
/rust-idioms           Rust: panics, casts, errors, ownership, types, async, lints
/go-idioms             Go: errors, Must, context, goroutines, nil, HTTP timeouts, naming
```

Both run the language's own tools first (`cargo fmt`/`clippy`/`test`, `gofmt`/`go vet`/
`go test -race`) and point at the lint name rather than restating a warning. Each catalog entry has
an ID, a level (must fix, should fix, nit), the idiomatic form and the reason. `rust-idioms` treats
`unwrap()` and `expect()` as findings everywhere, tests included, and checks the workspace against
the standard lint block. `go-idioms` only suggests standard-library features that the `go` line in
`go.mod` allows.

### Command-based projects

| Project | What it does |
|---------|--------------|
| [`code-to-docs/`](code-to-docs/) | Transform a codebase into a structured, multi-page interactive course. Distributed as Claude Code slash commands under `code-to-docs/.claude/commands/` (`/code-to-docs`), not as a `SKILL.md` skill — `install.sh` skips it. Originally [algorisys-oss/code-to-docs](https://github.com/algorisys-oss/code-to-docs). |

### Docs

| File | What it is |
|------|------------|
| [`docs/reference.txt`](docs/reference.txt) | Every external standard, tool, framework, and prior-art project these skills cite, with a canonical link — OWASP, CWE, STRIDE, SARIF/CVSS, PCI-DSS/GDPR/SOC2, RBI/DPDP/NPCI/SEBI/AA, the optional ecosystem auditors, and the frameworks named in fix guidance. Nothing in it is a runtime dependency. |
| [`LOOPS.md`](LOOPS.md) | Engineering principles and agent loops: 40 rules in 7 tiers for working with a coding agent — read before writing, scope lock, verification before claiming done, debugging, and the loop architecture for running an agent autonomously without drifting into low-quality output. A system prompt you can paste into any agent; not a skill, so `install.sh` skips it. |

## Install

There are two ways to install a skill, depending on whether you want it for **yourself everywhere**
or **shared with everyone working in one project**.

### Option A — Personal, all your repos (symlink)

Symlink the skills into your personal skills directory so Claude Code discovers them in every repo
you open on this machine:

```bash
git clone https://github.com/algorisys-oss/skills
cd skills
./install.sh            # symlink every skill in this repo into ~/.claude/skills
./install.sh owasp      # symlink just one skill
```

To remove, delete the symlink: `rm ~/.claude/skills/<name>`. Because it is a symlink, editing the
skill here updates it everywhere. (Override the target with `CLAUDE_SKILLS_DIR=... ./install.sh`.)

### Option B — Add a skill to an existing project (committed, shared with your team)

Vendor the skill into the target project's `.claude/skills/` and commit it. Then anyone who clones
that project gets the skill automatically — no install step, no dependency on this repo.

```bash
# 1. Get this repo (anywhere outside your project)
git clone https://github.com/algorisys-oss/skills /tmp/skills

# 2. Copy the skill you want into your project
cd /path/to/your-project
mkdir -p .claude/skills
cp -R /tmp/skills/owasp .claude/skills/owasp

# 3. Commit it so your team gets it too
git add .claude/skills/owasp
git commit -m "Add owasp security-scan skill"
```

That's it — open the project in Claude Code and the skill is available (e.g. `/owasp`, or just ask
for a "security scan"). **Copy, don't symlink**, for this mode: a symlink would point at a path that
doesn't exist on a teammate's machine. To update later, re-copy the folder and commit the diff.

> Project skills under `.claude/skills/` take precedence and are great for repo-specific tooling;
> the personal symlink (Option A) is better when you want the same skill across many repos.

Skills marked `user-invocable: true` in their frontmatter are also available as slash commands
(e.g. `/owasp`) in both modes.

## Using these skills in other agents (Cursor, Google Antigravity, Windsurf, Copilot…)

Every skill here is just **portable Markdown + a plain shell script** — there is nothing
Claude-specific about the analysis. Claude Code is the only tool that *natively* discovers a
`SKILL.md` and exposes it as a `/slash-command`; other agentic editors have no `SKILL.md` loader
(they use their own rules/instructions formats). But you can still use these skills in them two ways:

**1. Run the scanners directly — works in any tool, no skill support needed.**
`scripts/scan.sh` is ordinary `bash` + `ripgrep`/`grep`. Run it from the integrated terminal of
Cursor / Antigravity / Windsurf / VS Code (or a CI step) and feed the output to that tool's agent:

```bash
# clone once, anywhere
git clone https://github.com/algorisys-oss/skills ~/.agent-skills

# then, in your project, run a scanner and let the IDE's agent triage the hits
~/.agent-skills/owasp/scripts/scan.sh src/ > /tmp/owasp.txt
~/.agent-skills/pii-guard/scripts/scan.sh src/ --diff
```

Then ask the agent: *"Triage these `file:line` hits using the guidance in `~/.agent-skills/owasp/`."*

**2. Point the agent at the `SKILL.md` as an instruction file.** The body is a self-contained
playbook; any agent that can read repo files can follow it. Two common wirings:

- **Cursor** — add a rule that references the skill, or `@`-mention the file in chat:
  ```md
  <!-- .cursor/rules/owasp.mdc -->
  When asked to run a security scan, follow ~/.agent-skills/owasp/SKILL.md:
  run scripts/scan.sh, then triage each hit against references/<language>.md.
  ```
  or just type in Cursor chat: `@owasp/SKILL.md follow this to scan src/`.
- **Google Antigravity / Windsurf / Copilot / any AGENTS.md-aware agent** — these read agent
  instruction files and support MCP/terminal tools. Vendor a skill into the project (Option B above)
  and add a pointer in your `AGENTS.md` so the agent knows it exists:
  ```md
  ## Skills
  - Security scan: follow `.claude/skills/owasp/SKILL.md` (run its `scripts/scan.sh`, triage hits).
  - PII / data-protection: `.claude/skills/pii-guard/SKILL.md`.
  - Threat model a feature: `.claude/skills/threat-model/SKILL.md`.
  ```
  Then prompt the agent: *"Threat-model the payments flow using the threat-model skill."*

The skills are deliberately built so the **deterministic part** (the `scan.sh` heuristics) is separable
from the **reasoning part** (the `SKILL.md` + `references/`). That split is what makes them portable:
the scanner runs anywhere, and the playbook is plain English any capable agent can execute.

## Authoring conventions

Skills in this repo follow the Claude Code skill-development guidance:

- **Frontmatter `description`** uses third person with concrete trigger phrases
  (`"run owasp"`, `"security scan"`, …) — this is what decides when the skill loads.
- **`SKILL.md` body** is lean (target ~1,500–2,000 words), written in imperative form, and points
  to bundled resources rather than inlining everything.
- **`references/`** holds detailed material loaded on demand (catalogs, per-language tables).
- **`scripts/`** holds deterministic, executable helpers (e.g. `owasp/scripts/scan.sh`).
- **`tests/scan-modes.sh`** checks that every `scripts/scan.sh` finds changed files in `--diff` and
  `--staged` mode: new untracked files, a run from a subdirectory, and `dev` rather than `main` as
  the base. It writes its fixture to a temp directory, so no vulnerable samples live in the repo.
  Run it after changing any scanner, and a new skill's scanner is picked up on its own.

### Add a new skill

```bash
mkdir -p my-skill/{references,scripts}
$EDITOR my-skill/SKILL.md     # frontmatter: name, description, optional user-invocable: true
./install.sh my-skill
```
