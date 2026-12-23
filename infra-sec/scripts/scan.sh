#!/usr/bin/env bash
#
# scan.sh - heuristic candidate finder for infrastructure and pipeline risks: CI/CD workflows
#           (GitHub Actions, GitLab CI; OWASP Top 10 CI/CD Security Risks), Dockerfiles and
#           Compose files, Kubernetes manifests and Helm templates, and Terraform/OpenTofu
#           (AWS, GCP, Azure).
#
# HIGH-RECALL, LOW-PRECISION. A hit is a place to look, not a finding. Rules ending in -CHECK
# need context (a port 443 open to the world on a load balancer is fine). Triage every hit with
# references/cicd.md, references/containers-k8s.md and references/cloud-iac.md. Prefer the
# dedicated scanners (zizmor, actionlint, trivy config, checkov, kube-linter, hadolint) when
# they are installed; this script needs only bash and grep.
#
# Usage:
#   scan.sh [PATH]      Scan a directory or file (default: .)
#   scan.sh --diff      Files changed vs HEAD and vs the base branch
#   scan.sh --staged    Staged files only
#
# Output: RULE <TAB> file:line <TAB> matched text. Exit code is always 0.

set -uo pipefail

TARGET="."
MODE="path"

while [ $# -gt 0 ]; do
  case "$1" in
    --diff)   MODE="diff" ;;
    --staged) MODE="staged" ;;
    -h|--help) sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)        TARGET="$1" ;;
  esac
  shift
done

if command -v rg >/dev/null 2>&1; then
  ENGINE="rg"
else
  ENGINE="grep"
  echo "# note: ripgrep (rg) not found, falling back to grep" >&2
fi

FILES_TMP="$(mktemp)"
trap 'rm -f "$FILES_TMP"' EXIT

# In diff/staged mode, and when TARGET is a single file, search an explicit file list.
# Relative paths get a "./" prefix so globs like "*/.github/workflows/*" match them.
# git prints paths relative to the repo root, so work from there.
if [ "$MODE" != "path" ]; then
  cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)" || exit 0
fi

case "$MODE" in
  diff)
    { git diff --name-only --diff-filter=ACMR HEAD 2>/dev/null
      git ls-files --others --exclude-standard 2>/dev/null
      base=""
      for b in origin/dev dev origin/HEAD origin/main main; do
        base="$(git merge-base HEAD "$b" 2>/dev/null)" && [ -n "$base" ] && break
      done
      [ -n "$base" ] && git diff --name-only --diff-filter=ACMR "$base"...HEAD 2>/dev/null
    } | sort -u | sed 's|^|./|' > "$FILES_TMP"
    ;;
  staged)
    git diff --name-only --cached --diff-filter=ACMR 2>/dev/null | sed 's|^|./|' > "$FILES_TMP"
    ;;
  path)
    if [ -f "$TARGET" ]; then
      case "$TARGET" in /*|./*) echo "$TARGET" ;; *) echo "./$TARGET" ;; esac > "$FILES_TMP"
      MODE="files"
    elif [ ! -d "$TARGET" ]; then
      echo "scan.sh: no such file or directory: $TARGET" >&2; exit 2
    fi
    ;;
esac
[ "$MODE" = "diff" ] || [ "$MODE" = "staged" ] && MODE="files"

SKIP_DIRS=(.git node_modules vendor dist build target .next .venv venv __pycache__ Pods .gradle .dart_tool coverage)

# matches_glob FILE GLOB...  -> 0 if the path or its basename matches any GLOB (case patterns: * crosses /)
matches_glob() {
  local f="$1"; shift
  local g
  for g in "$@"; do
    # shellcheck disable=SC2254
    case "$f" in $g) return 0 ;; esac
    # shellcheck disable=SC2254
    case "${f##*/}" in $g) return 0 ;; esac
  done
  return 1
}

# search [-i] [-x EXCLUDE_REGEX] PATTERN RULE GLOB...
# Prints: RULE <TAB> file:line <TAB> matched text (trimmed to 200 chars).
# -x drops hits whose matched line also matches EXCLUDE_REGEX (ERE).
search() {
  local icase="" excl=""
  while :; do
    case "$1" in
      -i) icase="-i"; shift ;;
      -x) excl="$2"; shift 2 ;;
      *) break ;;
    esac
  done
  local pattern="$1" rule="$2"; shift 2
  local globs=("$@") g d
  {
    if [ "$MODE" = "path" ]; then
      if [ "$ENGINE" = "rg" ]; then
        local args=(-n --no-heading --hidden --no-messages)
        for d in "${SKIP_DIRS[@]}"; do args+=(-g "!$d/"); done
        for g in "${globs[@]}"; do args+=(-g "${g##*/}"); done
        # shellcheck disable=SC2086
        rg $icase "${args[@]}" -e "$pattern" "$TARGET"
      else
        local args=(-rEnH)
        for d in "${SKIP_DIRS[@]}"; do args+=(--exclude-dir="$d"); done
        for g in "${globs[@]}"; do args+=(--include="${g##*/}"); done
        # shellcheck disable=SC2086
        grep $icase "${args[@]}" -e "$pattern" "$TARGET" 2>/dev/null
      fi
    else
      local f
      while IFS= read -r f; do
        [ -f "$f" ] || continue
        matches_glob "$f" "${globs[@]}" || continue
        # shellcheck disable=SC2086
        grep $icase -EnH -e "$pattern" "$f" 2>/dev/null
      done < "$FILES_TMP"
    fi
  } | while IFS= read -r line; do
    local f="${line%%:*}" rest ln txt
    matches_glob "$f" "${globs[@]}" || continue
    rest="${line#*:}"; ln="${rest%%:*}"; txt="${rest#*:}"
    if [ -n "$excl" ] && printf '%s\n' "$txt" | grep -Eq -e "$excl"; then continue; fi
    txt="${txt#"${txt%%[![:space:]]*}"}"
    printf '%s\t%s:%s\t%.200s\n' "$rule" "$f" "$ln" "$txt"
  done
}

# list_files GLOB...  -> every in-scope file whose path or basename matches a GLOB
list_files() {
  if [ "$MODE" = "path" ]; then
    local prune=() d
    for d in "${SKIP_DIRS[@]}"; do prune+=(-name "$d" -o); done
    find "$TARGET" \( "${prune[@]}" -false \) -prune -o -type f -print 2>/dev/null
  else
    cat "$FILES_TMP"
  fi | while IFS= read -r f; do matches_glob "$f" "$@" && printf '%s\n' "$f"; done
}

# file_lacks PATTERN RULE MESSAGE GLOB...  -> one hit (line 1) per matching file that has no line matching PATTERN
file_lacks() {
  local pattern="$1" rule="$2" msg="$3"; shift 3
  local f
  list_files "$@" | while IFS= read -r f; do
    [ -f "$f" ] || continue
    grep -Eq -e "$pattern" "$f" 2>/dev/null || printf '%s\t%s:1\t%s\n' "$rule" "$f" "$msg"
  done
}

GHA=('*/.github/workflows/*.yml' '*/.github/workflows/*.yaml' '*/action.yml' '*/action.yaml')
GITLAB=('.gitlab-ci.yml' '*.gitlab-ci.yml' '*/.gitlab/ci/*.yml')
CI=("${GHA[@]}" "${GITLAB[@]}" 'Jenkinsfile' '*.jenkinsfile' 'azure-pipelines.yml' 'bitbucket-pipelines.yml' '*/.circleci/config.yml' '*/.buildkite/*.yml')
DOCKER=('Dockerfile' 'Dockerfile.*' '*.Dockerfile' '*.dockerfile' 'Containerfile')
COMPOSE=('docker-compose*.yml' 'docker-compose*.yaml' 'compose.yml' 'compose.yaml' 'compose.*.yml' 'compose.*.yaml')
YAML=('*.yaml' '*.yml')
TF=('*.tf' '*.tf.json' '*.tfvars' '*.hcl')
POLICY=("${TF[@]}" '*.json' "${YAML[@]}")
SH=('*.sh' '*.bash' 'Makefile' '*.mk')

# ---------------------------------------------------------------- CI/CD (CICD-SEC-*)
# Untrusted event fields expanded straight into the workflow. Setting them through env: is the fix,
# so lines of the form KEY: ${{ ... }} are excluded.
UNTRUSTED='\$\{\{\s*(github\.event\.(issue|pull_request|comment|review|review_comment|discussion|discussion_comment|pages|head_commit|commits|workflow_run)[^}]*\.(title|body|message|name|label|ref|head_ref|email|default_branch|page_name)|github\.head_ref)\s*\}\}'
search -x '^\s*[A-Za-z_][A-Za-z0-9_]*:\s*["'"'"']?\$\{\{' "$UNTRUSTED" CICD4-SCRIPT-INJECTION "${GHA[@]}"
search '^\s*(on:\s*\[?.*)?pull_request_target' CICD4-PULL-REQUEST-TARGET "${GHA[@]}"
search 'ref:\s*["'"'"']?\$\{\{\s*github\.(event\.pull_request\.head\.(sha|ref)|head_ref)' CICD4-UNTRUSTED-CHECKOUT "${GHA[@]}"
search '^\s*workflow_run:' CICD4-WORKFLOW-RUN-CHECK "${GHA[@]}"
search '\$(CI_MERGE_REQUEST_TITLE|CI_MERGE_REQUEST_DESCRIPTION|CI_COMMIT_MESSAGE|CI_COMMIT_TITLE|CI_COMMIT_DESCRIPTION|CI_COMMIT_BRANCH|CI_COMMIT_REF_NAME|CI_MERGE_REQUEST_SOURCE_BRANCH_NAME)\b' CICD4-GITLAB-UNTRUSTED-VAR-CHECK "${GITLAB[@]}"
search 'uses:\s*["'"'"']?[A-Za-z0-9_.-]+/[^@[:space:]]+@([^0-9a-f[:space:]"'"'"']|[0-9a-f]{0,39}([^0-9a-f]|$))' CICD3-UNPINNED-ACTION "${GHA[@]}"
search '^\s*permissions:\s*write-all' CICD5-WRITE-ALL-PERMISSIONS "${GHA[@]}"
search '^\s*(contents|actions|packages|pull-requests|issues|security-events|deployments|statuses|checks|attestations):\s*write' CICD5-WRITE-PERMISSION-CHECK "${GHA[@]}"
search '^\s*id-token:\s*write' CICD5-OIDC-TOKEN-CHECK "${GHA[@]}"
file_lacks '^\s*permissions:' CICD5-NO-PERMISSIONS-BLOCK 'workflow has no permissions: block - GITHUB_TOKEN gets the repo default' '*/.github/workflows/*.yml' '*/.github/workflows/*.yaml'
search '(echo|printf|cat|tee).*\$\{\{\s*secrets\.' CICD6-SECRET-ECHOED "${CI[@]}"
search 'toJSON\(\s*secrets\s*\)|secrets:\s*inherit' CICD6-SECRETS-OVERSHARED "${GHA[@]}"
search 'runs-on:.*self-hosted' CICD7-SELF-HOSTED-RUNNER-CHECK "${GHA[@]}"
search 'ACTIONS_ALLOW_UNSECURE_COMMANDS\s*:\s*["'"'"']?true' CICD7-UNSECURE-COMMANDS "${GHA[@]}"
search 'persist-credentials:\s*true' CICD6-PERSISTED-CHECKOUT-TOKEN "${GHA[@]}"
search '(curl|wget)[^|#]*\|\s*(sudo\s+)?(ba|z|da)?sh\b' CICD3-CURL-PIPE-SHELL "${CI[@]}" "${DOCKER[@]}" "${SH[@]}"
search -x 'npm ci|--frozen-lockfile|--immutable' '(npm|pnpm|yarn)\s+(i|install|add)\b' CICD3-NON-LOCKED-INSTALL-CHECK "${CI[@]}"
search 'NODE_TLS_REJECT_UNAUTHORIZED\s*[:=]\s*["'"'"']?0|GIT_SSL_NO_VERIFY|--insecure\b|curl\s+-k\b|sslVerify\s*=?\s*false|--no-check-certificate' CICD7-TLS-VERIFY-DISABLED "${CI[@]}" "${DOCKER[@]}" "${SH[@]}"

# ---------------------------------------------------------------- Containers (Dockerfile / Compose)
file_lacks '^\s*USER\s+' CONTAINER-RUNS-AS-ROOT 'Dockerfile has no USER instruction - the container runs as root' "${DOCKER[@]}"
search -i '^\s*USER\s+(root|0)(:|\s|$)' CONTAINER-RUNS-AS-ROOT "${DOCKER[@]}"
search -i -x '^\s*FROM\s+scratch|@sha256:' '^\s*FROM\s+(--platform=\S+\s+)?\S+' CONTAINER-UNPINNED-BASE-IMAGE-CHECK "${DOCKER[@]}"
search -i '^\s*ADD\s+https?://' CONTAINER-ADD-REMOTE-URL "${DOCKER[@]}"
search -i '^\s*(ENV|ARG)\s+[A-Z0-9_]*(PASSWORD|PASSWD|SECRET|TOKEN|API_KEY|APIKEY|ACCESS_KEY|PRIVATE_KEY|CREDENTIALS)' CONTAINER-SECRET-IN-IMAGE "${DOCKER[@]}"
search -i '^\s*COPY\s+(--chown=\S+\s+)?\.\s' CONTAINER-COPY-WHOLE-CONTEXT-CHECK "${DOCKER[@]}"
search 'chmod\s+(-R\s+)?(0?777|a\+rwx)' CONTAINER-WORLD-WRITABLE "${DOCKER[@]}" "${SH[@]}"
search '(--privileged|privileged:\s*true)' CONTAINER-PRIVILEGED "${COMPOSE[@]}" "${YAML[@]}" "${CI[@]}" "${SH[@]}"
search '/var/run/docker\.sock|/run/containerd/containerd\.sock' CONTAINER-RUNTIME-SOCKET-MOUNT "${COMPOSE[@]}" "${YAML[@]}" "${CI[@]}" "${SH[@]}"
search '(network_mode:\s*["'"'"']?host|pid:\s*["'"'"']?host|ipc:\s*["'"'"']?host|--network[= ]host|--pid[= ]host)' CONTAINER-HOST-NAMESPACE "${COMPOSE[@]}" "${SH[@]}"
search '^\s*-\s*["'"'"']?(0\.0\.0\.0:)?[0-9]+:(5432|3306|6379|27017|9200|9300|5672|15672|11211|1433|1521|9092|2181|2379|5984|8086|9000|8500)["'"'"']?\s*$' CONTAINER-DATASTORE-PORT-PUBLISHED "${COMPOSE[@]}"
search -i '(PASSWORD|PASSWD|SECRET|TOKEN|API_KEY|ACCESS_KEY)[A-Z0-9_]*\s*[:=]\s*["'"'"']?[^$"'"'"'[:space:]{][^"'"'"'[:space:]]{5,}' CONTAINER-HARDCODED-SECRET "${COMPOSE[@]}"
search 'cap_add:|--cap-add' CONTAINER-ADDED-CAPABILITY-CHECK "${COMPOSE[@]}" "${SH[@]}"
search 'seccomp[:=]\s*["'"'"']?unconfined|apparmor[:=]\s*["'"'"']?unconfined|no-new-privileges:\s*false' CONTAINER-SANDBOX-DISABLED "${COMPOSE[@]}" "${YAML[@]}" "${SH[@]}"

# ---------------------------------------------------------------- Kubernetes / Helm
search 'allowPrivilegeEscalation:\s*true' K8S-PRIVILEGE-ESCALATION "${YAML[@]}"
search '(runAsUser:\s*0\s*$|runAsNonRoot:\s*false)' K8S-RUNS-AS-ROOT "${YAML[@]}"
search '(hostNetwork|hostPID|hostIPC):\s*true' K8S-HOST-NAMESPACE "${YAML[@]}"
search '^\s*hostPath:' K8S-HOSTPATH-MOUNT-CHECK "${YAML[@]}"
search 'add:\s*\[?.*\b(SYS_ADMIN|NET_ADMIN|SYS_PTRACE|SYS_MODULE|DAC_READ_SEARCH|NET_RAW|BPF|ALL)\b' K8S-DANGEROUS-CAPABILITY "${YAML[@]}" "${COMPOSE[@]}"
search 'readOnlyRootFilesystem:\s*false' K8S-WRITABLE-ROOT-FS "${YAML[@]}"
search 'automountServiceAccountToken:\s*true' K8S-SA-TOKEN-AUTOMOUNT-CHECK "${YAML[@]}"
search '(verbs|resources|apiGroups):\s*\[[^]]*["'"'"']?\*["'"'"']?' K8S-RBAC-WILDCARD "${YAML[@]}"
search 'name:\s*cluster-admin\s*$' K8S-CLUSTER-ADMIN-BINDING-CHECK "${YAML[@]}"
search '^kind:\s*Secret\s*$' K8S-SECRET-MANIFEST-IN-REPO-CHECK "${YAML[@]}"
search 'type:\s*(LoadBalancer|NodePort)\s*$' K8S-EXTERNALLY-EXPOSED-SERVICE-CHECK "${YAML[@]}"
search 'pod-security\.kubernetes\.io/enforce:\s*["'"'"']?(privileged|baseline)' K8S-WEAK-POD-SECURITY-LEVEL "${YAML[@]}"
search -x '@sha256:|\{\{' 'image:\s*["'"'"']?[^[:space:]"'"'"']+(:latest)?["'"'"']?\s*$' K8S-UNPINNED-IMAGE-CHECK "${YAML[@]}" "${COMPOSE[@]}"

# ---------------------------------------------------------------- Terraform / OpenTofu / cloud policy JSON
search 'acl\s*=\s*"(public-read|public-read-write|authenticated-read)"' CLOUD-PUBLIC-BUCKET "${TF[@]}"
search '(block_public_acls|block_public_policy|ignore_public_acls|restrict_public_buckets)\s*=\s*false' CLOUD-PUBLIC-BUCKET "${TF[@]}"
search '(cidr_blocks\s*=\s*\[[^]]*"0\.0\.0\.0/0"|ipv6_cidr_blocks\s*=\s*\[[^]]*"::/0"|cidr_ipv4\s*=\s*"0\.0\.0\.0/0"|source_ranges\s*=\s*\[[^]]*"0\.0\.0\.0/0"|source_address_prefix\s*=\s*"(\*|0\.0\.0\.0/0|Internet|Any)")' CLOUD-OPEN-INGRESS-CHECK "${TF[@]}"
search '("Action"\s*:\s*(\[\s*)?"\*"|actions\s*=\s*\[\s*"\*"\s*\]|"Action"\s*:\s*(\[\s*)?"[a-z0-9-]+:\*")' CLOUD-IAM-WILDCARD-ACTION "${POLICY[@]}"
search '("Resource"\s*:\s*(\[\s*)?"\*"|resources\s*=\s*\[\s*"\*"\s*\])' CLOUD-IAM-WILDCARD-RESOURCE-CHECK "${POLICY[@]}"
search '("Principal"\s*:\s*("\*"|\{\s*"AWS"\s*:\s*"\*")|identifiers\s*=\s*\[\s*"\*"\s*\])' CLOUD-PUBLIC-PRINCIPAL "${POLICY[@]}"
search 'arn:aws:iam::aws:policy/(AdministratorAccess|PowerUserAccess|IAMFullAccess)' CLOUD-ADMIN-POLICY-ATTACHED "${POLICY[@]}"
search '"?roles/(owner|editor)"?' CLOUD-GCP-PRIMITIVE-ROLE "${TF[@]}"
search '"(allUsers|allAuthenticatedUsers)"' CLOUD-GCP-PUBLIC-MEMBER "${POLICY[@]}"
search 'repo:[^"'"'"'[:space:]]*\*|"?token\.actions\.githubusercontent\.com:sub"?.*"\*"' CLOUD-OIDC-WILDCARD-SUBJECT "${POLICY[@]}"
search '(encrypted|storage_encrypted|encrypt|encryption_enabled|enable_encryption|kms_encryption|encrypt_at_rest|at_rest_encryption_enabled|transit_encryption_enabled)\s*=\s*false' CLOUD-ENCRYPTION-DISABLED "${TF[@]}"
search 'publicly_accessible\s*=\s*true|public_network_access_enabled\s*=\s*true|ipv4_enabled\s*=\s*true|map_public_ip_on_launch\s*=\s*true|associate_public_ip_address\s*=\s*true' CLOUD-PUBLIC-ENDPOINT-CHECK "${TF[@]}"
search 'http_tokens\s*=\s*"optional"' CLOUD-IMDSV1-ALLOWED "${TF[@]}"
search 'enable_key_rotation\s*=\s*false' CLOUD-KMS-NO-ROTATION "${TF[@]}"
search '(min_tls_version|minimum_tls_version|minimum_protocol_version)\s*=\s*"(TLS1_0|TLS1_1|1\.0|1\.1|TLSv1|TLSv1_2016|TLSv1\.1_2016|TLS_1_0|TLS_1_1)"|ssl_policy\s*=\s*"ELBSecurityPolicy-(2015|2016)' CLOUD-WEAK-TLS "${TF[@]}"
search '(enable_logging|enable_log_file_validation|is_multi_region_trail|logging_enabled|enable_flow_log)\s*=\s*false' CLOUD-LOGGING-DISABLED "${TF[@]}"
search '(skip_final_snapshot\s*=\s*true|deletion_protection\s*=\s*false|backup_retention_period\s*=\s*0\b|versioning\s*\{?\s*enabled\s*=\s*false)' CLOUD-NO-RECOVERY-CHECK "${TF[@]}"
search -x '\$\{|var\.|local\.|data\.|module\.' '(access_key|secret_key|client_secret|password|admin_password|master_password|token)\s*=\s*"[^"]{8,}"' CLOUD-HARDCODED-CREDENTIAL "${TF[@]}"
search 'AKIA[0-9A-Z]{16}|ASIA[0-9A-Z]{16}' CLOUD-AWS-ACCESS-KEY "${TF[@]}" "${YAML[@]}" "${CI[@]}" "${DOCKER[@]}" "${SH[@]}" '*.json' '.env' '.env.*'
list_files '*.tfstate' '*.tfstate.backup' '*.tfplan' | while IFS= read -r f; do
  printf 'CLOUD-STATE-FILE-IN-REPO\t%s:1\tTerraform state/plan file holds plaintext secrets and resource details\n' "$f"
done

exit 0
