# Containers, Compose and Kubernetes

Target posture: the **Kubernetes Pod Security Standards "restricted" profile** and the CIS Docker and
Kubernetes Benchmarks. The defaults below follow from them.

## Dockerfile

| Rule | Risk | Severity | Fix |
|------|------|----------|-----|
| `CONTAINER-RUNS-AS-ROOT` | No `USER`, or `USER root`/`0`. A container escape, or a write to a mounted volume, happens as root. | Medium (High with mounts or privileged) | Create a user and `USER 10001` (numeric, so `runAsNonRoot` can verify it). Distroless images have a `nonroot` user. |
| `CONTAINER-UNPINNED-BASE-IMAGE-CHECK` | `FROM node:20` or `:latest` changes under you, so builds are not reproducible and can be poisoned upstream. Stage names (`FROM builder`) are false positives. | Low → Medium | Pin a digest: `FROM node:20.18-alpine@sha256:…`, and let Renovate or Dependabot bump it. Use minimal bases (distroless, alpine, chainguard). |
| `CONTAINER-SECRET-IN-IMAGE` | `ENV`/`ARG` secrets are stored in image layers and history. Anyone who can pull the image can read them. | High | BuildKit secrets: `RUN --mount=type=secret,id=npmrc …`. Inject runtime secrets from the orchestrator, never at build time. If one was pushed, **rotate** it. |
| `CONTAINER-ADD-REMOTE-URL` | `ADD https://…` fetches without verification. | Medium | `curl` plus checksum verification in a `RUN`, or `ADD --checksum=sha256:…`. |
| `CONTAINER-COPY-WHOLE-CONTEXT-CHECK` | `COPY . .` copies `.env`, `.git` and credentials into the image unless `.dockerignore` excludes them. | Medium if `.dockerignore` is missing or incomplete | Add `.dockerignore` (`.git`, `.env*`, `*.pem`, `node_modules`, test data). Use multi-stage builds that copy only build output. |
| `CONTAINER-WORLD-WRITABLE` | `chmod 777`. | Low → Medium | Give the app user ownership of what it must write; keep everything else read-only. |
| `CICD3-CURL-PIPE-SHELL` | Unverified install script in the image. | Medium | Verify a checksum or signature. |

Also: one process per container, a `HEALTHCHECK` (an availability issue, not a security one), and
build-time scans with `trivy image` or `grype`. Fix criticals that have a fixed version available.

## Compose (often the "dev" file that ends up on a server)

| Rule | Risk | Severity |
|------|------|----------|
| `CONTAINER-PRIVILEGED` | All capabilities and all devices; trivial host escape. | Critical |
| `CONTAINER-RUNTIME-SOCKET-MOUNT` | Mounting `docker.sock` gives root on the host to anyone in the container. | Critical |
| `CONTAINER-HOST-NAMESPACE` | `network_mode: host` and `pid: host` remove isolation. | High |
| `CONTAINER-DATASTORE-PORT-PUBLISHED` | `"5432:5432"` publishes Postgres, Redis or Mongo on **all interfaces**. Docker writes its own iptables rules, so host firewalls such as `ufw` do not block it. | High on any server; Low on a laptop |
| `CONTAINER-HARDCODED-SECRET` | Passwords in the compose file, usually committed. | Medium (High if production) |
| `CONTAINER-ADDED-CAPABILITY-CHECK` / `CONTAINER-SANDBOX-DISABLED` | Extra capabilities; seccomp or AppArmor turned off. | Medium → High |

Fix: bind to localhost (`"127.0.0.1:5432:5432"`) or do not publish the port at all (services on the
same network reach each other by name). Use `env_file` that is not committed, or Docker secrets. Drop
`privileged` and add only the capability you need.

## Kubernetes manifests and Helm charts

Read rendered output too: `helm template … | scan`. Values files often flip the safe defaults.

| Rule | Risk | Severity | Restricted-profile setting |
|------|------|----------|----------------------------|
| `CONTAINER-PRIVILEGED` | `privileged: true` | Critical | not allowed |
| `K8S-HOST-NAMESPACE` | `hostNetwork`/`hostPID`/`hostIPC` | High | false |
| `K8S-HOSTPATH-MOUNT-CHECK` | `hostPath` volumes; `/`, `/var/run`, `/etc` or `/proc` are an escape | High (Critical for sensitive paths) | not allowed |
| `K8S-PRIVILEGE-ESCALATION` | `allowPrivilegeEscalation: true` | High | false |
| `K8S-RUNS-AS-ROOT` | `runAsUser: 0`, `runAsNonRoot: false` | Medium | `runAsNonRoot: true` |
| `K8S-DANGEROUS-CAPABILITY` | `SYS_ADMIN`, `NET_ADMIN`, `ALL`… | High | `drop: ["ALL"]`, add only `NET_BIND_SERVICE` |
| `K8S-WRITABLE-ROOT-FS` | Writable root filesystem | Low | `readOnlyRootFilesystem: true` + `emptyDir` for `/tmp` |
| `K8S-SA-TOKEN-AUTOMOUNT-CHECK` | Pod gets an API token it may not need | Medium | `automountServiceAccountToken: false` unless the app calls the API |
| `K8S-RBAC-WILDCARD` | `verbs: ["*"]` or `resources: ["*"]` | High | List the exact verbs and resources |
| `K8S-CLUSTER-ADMIN-BINDING-CHECK` | Binding to `cluster-admin` | Critical unless it is a break-glass binding | Namespaced Roles |
| `K8S-SECRET-MANIFEST-IN-REPO-CHECK` | `kind: Secret` committed; base64 is not encryption | High if it holds real values | Sealed Secrets, SOPS, External Secrets Operator, a CSI secrets store |
| `K8S-EXTERNALLY-EXPOSED-SERVICE-CHECK` | `LoadBalancer`/`NodePort` exposes a service directly | Medium | Ingress with TLS and auth; internal LB annotations for internal services |
| `K8S-WEAK-POD-SECURITY-LEVEL` | Namespace enforces `privileged` or `baseline` | Medium | `pod-security.kubernetes.io/enforce: restricted` |
| `K8S-UNPINNED-IMAGE-CHECK` | `:latest` or no tag | Medium | Digest pins; an admission policy (Kyverno or Gatekeeper) that requires them |

Also check by reading:
- **NetworkPolicy.** Is there a default-deny policy per namespace? Without one, every pod can reach
  every other pod and the cloud metadata endpoint. Block `169.254.169.254` from app pods.
- **Resource limits.** Pods without CPU and memory limits are a noisy-neighbour or DoS risk (`resilience`).
- **Secrets as environment variables.** They leak into crash dumps and `/proc`. Prefer mounted files.
- **Image provenance.** Admission control that verifies signatures (cosign, Kyverno `verifyImages`).
- **Ingress.** TLS everywhere; no wildcard hosts routing to admin services. For ingress-nginx, check
  the controller version and that its admission webhook cannot be reached from pods. Annotation
  injection through that webhook was the 2025 "IngressNightmare" chain (CVE-2025-1974). Keep
  `allow-snippet-annotations` off.

## Tools (run them when installed)

- `hadolint Dockerfile`
- `trivy config .` (Dockerfile, Kubernetes, Helm, Terraform) and `trivy image <img>`
- `kube-linter lint .` / `kubescape scan .`
- `checkov -d .`
