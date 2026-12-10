---
name: infra-sec
description: Find and (on request) fix security misconfigurations in infrastructure and delivery code - CI/CD workflows (GitHub Actions, GitLab CI, Jenkins; OWASP Top 10 CI/CD Security Risks - script injection, pull_request_target pwn requests, unpinned actions, over-broad GITHUB_TOKEN and OIDC trust, secrets in logs, self-hosted runners), Dockerfiles and Compose (root, secrets in layers, docker.sock, published datastore ports), Kubernetes/Helm (Pod Security Standards restricted, RBAC wildcards, hostPath, committed Secrets) and Terraform/OpenTofu for AWS/GCP/Azure (public buckets, open ingress, IAM wildcards, IMDSv1, unencrypted storage, state in repo). Use when the user asks to "run infra-sec", "check our pipeline/workflows", "CI security", "Dockerfile/Kubernetes/Terraform security review", "IaC scan", "cloud misconfiguration", or invokes /infra-sec.
user-invocable: true
---

# infra-sec

Review the code that **builds, ships and hosts** the application:
- pipeline definitions
- container builds
- cluster manifests
- cloud infrastructure as code

`owasp` reviews the application. This skill reviews what surrounds it. A clean application deployed
by a pipeline that runs fork code with production secrets is not secure.

## Default behavior

- **Report, do not auto-modify.** Fix only on `--fix` or an explicit request.
- **Default scope is the whole repository.** A path or flag narrows it.
- **Reads files only.** It never runs `terraform apply`, `kubectl`, cloud CLIs or the pipeline. A
  live cloud-account assessment (Prowler, ScoutSuite) is a test of a running system and needs
  written authorization, as `vapt` does. Say so and stop instead of running one.

## Invocation

```
/infra-sec                       Whole repo
/infra-sec <path>                Narrow to a directory or file
/infra-sec --diff | --staged     Changed or staged files only (PR / pre-commit)
/infra-sec --ci | --containers | --k8s | --cloud    One area only
/infra-sec --fix [scope]         Review, then apply fixes
```

## Workflow

### 1. Inventory
Find what exists:
- **CI:** `.github/workflows/`, `action.yml`, `.gitlab-ci.yml`, `Jenkinsfile`, `azure-pipelines.yml`,
  `bitbucket-pipelines.yml`, `.circleci/`
- **Containers:** `Dockerfile*`, `compose*.yml`, `docker-compose*.yml`, `.dockerignore`
- **Kubernetes:** manifests, `Chart.yaml` + `templates/` + `values*.yaml`, `kustomization.yaml`
- **Cloud:** `*.tf`, `*.tfvars`, `*.tfstate` (should not exist), CloudFormation/SAM/CDK output,
  Pulumi, policy JSON

State which areas exist and which you reviewed. Nothing to review means say so and stop.

### 2. Run the pre-filter, then the real tools
```sh
scripts/scan.sh [PATH]     # or --diff / --staged
```
Output is `RULE \t file:line \t text`, with rule prefixes `CICD*`, `CONTAINER-*`, `K8S-*`, `CLOUD-*`.
It needs only bash and grep. When installed, also run the dedicated scanners and merge their results.
They know more than the grep rules:
- CI: `zizmor`, `actionlint`
- Containers: `hadolint`
- Everything: `trivy config .` or `checkov -d .`
- Kubernetes: `kube-linter`, `kubescape`
- Secrets in history: `gitleaks`, `trufflehog`

Say which tools ran. A tool that is not installed is a coverage gap, not a pass.

For Helm, scan the rendered output (`helm template`) as well as the templates. Values files change the
defaults.

### 3. Triage in context
Read the reference for each area:
- `references/cicd.md`: OWASP CI/CD Top 10, GitHub Actions rules, GitLab and Jenkins, real incidents
- `references/containers-k8s.md`: Dockerfile, Compose, Kubernetes restricted profile
- `references/cloud-iac.md`: storage, network, identity, logging, residency

Questions that settle most hits:
- **Who controls the input?** For CI: can a fork, an issue author or a branch name reach this step?
  Which event triggers it?
- **What does this identity hold?** Secrets, the token's permissions, the cloud role's policy, the
  service account's RBAC.
- **Is it reachable?** A `0.0.0.0/0` rule on a load balancer's 443 is the design. The same rule on 5432
  is a finding.
- **Production or dev?** A published Redis port in `docker-compose.dev.yml` used only on laptops is low.
  The same file copied to a VM is high. Check the deploy scripts.

Report **chains** as one finding: for example, a `pull_request_target` checkout of PR code, plus
`id-token: write`, plus a cloud role trusted for `repo:org/*`. Fork code then gets production cloud
access.

### 4. Report
Lead with one line: counts by severity, and the worst chain if there is one. Per finding:
- severity and rule
- `file:line`
- who can trigger it and what they get
- the fix as a concrete diff-sized change

End with a coverage note: areas found, tools run and not run, and what needs a live check (branch
protection, organisation settings and cloud drift cannot be seen in files).

For `sec-sweep`, write rows with `SKILL = infra-sec` and the scanner's rule as `RULE_ID`.

### 5. Fix (only on `--fix`)
Most fixes are small and mechanical. Apply them in this order:
1. Script injection: move the value to `env:`.
2. Permissions: add `permissions:` blocks.
3. Pin actions to SHAs. Resolve each tag to its commit with `git ls-remote`, and add the version as a
   comment.
4. Add `USER` and `.dockerignore`.
5. Bind ports to localhost.
6. Add Kubernetes `securityContext` defaults.
7. Turn on public-access blocks.
8. Require IMDSv2.

**Confirm before:**
- changing anything that alters what deploys or who can deploy
- tightening IAM that a running service may depend on. Say which permissions the service uses, or
  that you could not tell.
- removing `pull_request_target`, which changes the contributor workflow

A committed secret is fixed by **rotation first**, then removal from the tree and from history.
Removing it from the tree alone is not a fix.

## Boundaries

- Static review of files in the repo. It cannot see organisation settings, branch protection, runner
  configuration, cloud drift or live IAM. List those as "verify in the console".
- Dependency CVEs and lockfiles belong to `owasp` A03. The overlap on CI rules (unpinned actions,
  `curl | sh`) is resolved by `sec-sweep`: `infra-sec` owns findings in pipeline and infrastructure
  files.
- Data residency and retention judgements belong to `regtech`. Log coverage belongs to `audit-trail`.
  Resource limits and availability belong to `resilience`.
- Never run commands that change infrastructure or trigger pipelines.

## Resources

- `references/cicd.md`: OWASP Top 10 CI/CD Security Risks, GitHub Actions/GitLab/Jenkins checks.
- `references/containers-k8s.md`: Dockerfile, Compose, Kubernetes Pod Security Standards.
- `references/cloud-iac.md`: AWS/GCP/Azure via Terraform: storage, network, IAM, logging, residency.
- `scripts/scan.sh`: heuristic pre-filter (bash + grep; uses ripgrep when present).
- Sibling skills: `owasp`, `regtech`, `audit-trail`, `resilience`, `sec-sweep`, `vapt`.
