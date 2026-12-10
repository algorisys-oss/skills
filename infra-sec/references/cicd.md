# CI/CD pipeline security

Organised by the **OWASP Top 10 CI/CD Security Risks** (CICD-SEC-1 … 10). The pipeline holds the keys
to production: cloud credentials, signing keys, registry and package-publish tokens. A pipeline
compromise is a supply-chain compromise for everyone downstream.

Incidents that shaped these checks:
- **Ultralytics, December 2024.** Script injection from a branch name in a `pull_request_target`
  workflow poisoned the Actions cache, and malicious releases went to PyPI.
- **tj-actions/changed-files, March 2025 (CVE-2025-30066).** A popular action's tags were re-pointed to
  a commit that dumped runner secrets into public logs. Workflows pinned to a commit SHA were not
  affected.
- **"Shai-Hulud" npm worm, September 2025.** Stolen maintainer tokens were used to publish infected
  packages, which then added malicious workflows to the victims' repositories.

## GitHub Actions

| Rule | Risk | Severity | Fix |
|------|------|----------|-----|
| `CICD4-SCRIPT-INJECTION` | `${{ github.event.issue.title }}` (and body, comment, branch name, commit message…) expanded straight into `run:` or `script:`. The attacker controls the text and it runs as shell. | Critical in `pull_request_target`/`issue_comment`/`workflow_run`; High otherwise | Pass the value through `env:` and quote it: `env: TITLE: ${{ … }}` then `"$TITLE"`. |
| `CICD4-PULL-REQUEST-TARGET` | Runs with secrets and a write token **on events from forks**. Safe only if it never runs PR code. | High (Critical with the next rule) | Prefer `pull_request`. If you need `pull_request_target`, do not check out the PR head, do not run its scripts, and do not build it. |
| `CICD4-UNTRUSTED-CHECKOUT` | Checks out `pull_request.head.sha/ref` in a privileged workflow. That is "pwn request": the fork's code runs with your secrets. | Critical | Split it: an unprivileged `pull_request` job builds, and a `workflow_run` job consumes only data, never code. |
| `CICD4-WORKFLOW-RUN-CHECK` | Privileged follow-up workflow. It is dangerous when it downloads and **executes or trusts** artifacts from the untrusted run (artifact poisoning). | Medium → Critical | Treat artifacts as untrusted data: unzip to a temp dir, validate, never run them, and never use them to build release outputs. |
| `CICD3-UNPINNED-ACTION` | `uses: owner/action@v4`. Tags and branches can be re-pointed (tj-actions). | High for third-party; Low for `actions/*` and `github/*` | Pin to a full 40-character commit SHA with a version comment; keep it updated with Dependabot or Renovate. An organisation policy can require SHA pinning. |
| `CICD5-NO-PERMISSIONS-BLOCK` / `CICD5-WRITE-ALL-PERMISSIONS` / `-WRITE-PERMISSION-CHECK` | The `GITHUB_TOKEN` may have write access to contents, packages and more. | Medium (High if `pull_request_target`) | Top-level `permissions: {}` or `contents: read`; grant write per job, only where needed. Set the organisation default to read-only. |
| `CICD5-OIDC-TOKEN-CHECK` | `id-token: write` lets the job get cloud credentials. Dangerous when the cloud trust policy is loose (`CLOUD-OIDC-WILDCARD-SUBJECT`). | Medium | Grant it only to deploy jobs. Bind the cloud role to `repo:org/repo:environment:prod` (or a ref), never `repo:org/*`. |
| `CICD6-SECRET-ECHOED` / `CICD6-SECRETS-OVERSHARED` | Secrets printed (masking misses transformed values), `toJSON(secrets)`, `secrets: inherit` to reusable workflows. | High | Never echo secrets. Pass named secrets only. Use environments with required reviewers for production secrets. |
| `CICD6-PERSISTED-CHECKOUT-TOKEN` | `actions/checkout` leaves the token in `.git/config` (`persist-credentials` defaults to true) where later steps and artifacts can read it. | Medium | `persist-credentials: false` unless a later step pushes. |
| `CICD7-SELF-HOSTED-RUNNER-CHECK` | A self-hosted runner on a public repo runs fork code on your machine. Persistent runners keep state between jobs. | Critical on a public repo; Medium on a private one | Use ephemeral (one job, then destroy), isolated runners with no standing credentials and restricted egress. Never attach them to public repos. |
| `CICD7-UNSECURE-COMMANDS` / `CICD7-TLS-VERIFY-DISABLED` | Deprecated `set-env` injection; TLS verification turned off. | High | Remove. |
| `CICD3-CURL-PIPE-SHELL` / `CICD3-NON-LOCKED-INSTALL-CHECK` | Unverified remote code; dependency versions not locked in CI. `owasp` A03 has the same rule for manifests. | Medium | Download, verify the checksum or signature, then run. Use `npm ci`, `pnpm install --frozen-lockfile`, `yarn install --immutable`, `pip install --require-hashes`. |

Also check by reading (no grep rule):
- **Cache poisoning (CICD-SEC-9).** A low-privilege workflow can write a cache entry that a release
  workflow later restores. Do not restore caches in release or publish jobs, or key them so that
  untrusted runs cannot write them.
- **Release integrity.** Use trusted publishing (OIDC) to npm and PyPI instead of long-lived tokens;
  build provenance and attestations (SLSA, `actions/attest-build-provenance`); sign artifacts and
  images (Sigstore cosign).
- **Branch protection (CICD-SEC-1).** Required reviews, no self-approval, and protected workflow files
  (CODEOWNERS on `.github/workflows/`). Required status checks. Production deploys only from protected
  branches, through a GitHub environment with required reviewers.
- **Third-party services (CICD-SEC-8).** GitHub Apps and OAuth apps with repo write access; webhooks to
  unknown hosts.
- **Logging (CICD-SEC-10).** Audit log streaming enabled; alerts on workflow-file changes and new
  self-hosted runners.

## GitLab CI, Jenkins and others

- `CICD4-GITLAB-UNTRUSTED-VAR-CHECK`: `$CI_COMMIT_MESSAGE`, `$CI_MERGE_REQUEST_TITLE` and branch-name
  variables used in `script:` can inject shell. Quote them, or pass them through files.
- Protected variables and protected runners for deploy jobs; `rules:` so that MR pipelines from forks
  do not get deploy credentials.
- Jenkins: `sh "… ${params.X}"` with Groovy interpolation is injection, so use single quotes and pass
  environment variables. Script approval and the sandbox on. No credentials bound in jobs that build
  PRs.

## The ten risks, for reference

| ID | Risk | Covered by |
|----|------|------------|
| CICD-SEC-1 | Insufficient flow control | Reading: branch protection, environments |
| CICD-SEC-2 | Inadequate identity and access management | Reading: org members, deploy keys, PATs |
| CICD-SEC-3 | Dependency chain abuse | `CICD3-*`, `owasp` A03 |
| CICD-SEC-4 | Poisoned pipeline execution | `CICD4-*` |
| CICD-SEC-5 | Insufficient pipeline-based access controls | `CICD5-*` |
| CICD-SEC-6 | Insufficient credential hygiene | `CICD6-*`, `CLOUD-AWS-ACCESS-KEY` |
| CICD-SEC-7 | Insecure system configuration | `CICD7-*` |
| CICD-SEC-8 | Ungoverned use of third-party services | Reading |
| CICD-SEC-9 | Improper artifact integrity validation | `CICD4-WORKFLOW-RUN-CHECK`, cache and provenance reading |
| CICD-SEC-10 | Insufficient logging and visibility | Reading |

## Tools (run them when installed)

- `zizmor .github/workflows/`: Actions-specific static analysis (injection, pwn requests, excessive
  permissions, cache poisoning). It goes deeper than the grep rules.
- `actionlint`: workflow syntax and shellcheck of `run:` blocks.
- `gitleaks detect` or `trufflehog git file://.`: secrets in history, not only in the current tree.
- OpenSSF Scorecard: repository-level posture (branch protection, pinning, token permissions).
