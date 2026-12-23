#!/usr/bin/env bash
#
# scan.sh - heuristic OWASP (Top 10:2025) candidate finder for Node.js, TypeScript, React, SolidJS,
#           Elixir, Python, Go, Rust, plus language-neutral supply-chain (A03) checks and
#           extended categories 21-25 (auth protocols, HTTP layer, cross-origin, API, resource DoS).
#
# This is a HIGH-RECALL, LOW-PRECISION pre-filter. It greps for dangerous APIs
# and patterns and prints candidate `file:line` locations grouped by OWASP
# category. It does NOT decide whether a hit is a real vulnerability - that is
# the reviewer's job (read references/<language>.md and triage each hit in
# context). Expect false positives; that is by design.
#
# Usage:
#   scan.sh [PATH]            Scan a directory or file (default: current dir)
#   scan.sh --diff            Scan only files changed vs git HEAD / branch
#   scan.sh --staged          Scan only git-staged files
#   scan.sh PATH --lang node  Restrict to one language (node|typescript|react|solidjs|elixir|python|go|rust|supply)
#
# Output: TSV-ish lines  ->  CATEGORY \t file:line \t matched text
# Exit code is always 0 (candidates are not failures); empty output = no hits.

set -uo pipefail

TARGET="."
MODE="path"
ONLY_LANG=""

while [ $# -gt 0 ]; do
  case "$1" in
    --diff)   MODE="diff" ;;
    --staged) MODE="staged" ;;
    --lang)   shift; ONLY_LANG="${1:-}" ;;
    -h|--help) sed -n '2,23p' "$0"; exit 0 ;;
    *)        TARGET="$1" ;;
  esac
  shift
done

# Prefer ripgrep; fall back to grep -rEn.
if command -v rg >/dev/null 2>&1; then
  ENGINE="rg"
else
  ENGINE="grep"
  echo "# note: ripgrep (rg) not found, falling back to grep (slower, fewer features)" >&2
fi

# Build the file list once.
FILES_TMP="$(mktemp)"
trap 'rm -f "$FILES_TMP"' EXIT

# git prints paths relative to the repo root, so work from there.
if [ "$MODE" != "path" ]; then
  cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)" || exit 0
fi

case "$MODE" in
  diff)
    git diff --name-only --diff-filter=ACMR HEAD 2>/dev/null > "$FILES_TMP" || true
    git ls-files --others --exclude-standard 2>/dev/null >> "$FILES_TMP" || true
    # include changes vs the default branch's merge-base when on a feature branch
    base=""
    for b in origin/dev dev origin/HEAD origin/main main; do
      base="$(git merge-base HEAD "$b" 2>/dev/null)" && [ -n "$base" ] && break
    done
    [ -n "$base" ] && git diff --name-only --diff-filter=ACMR "$base"...HEAD 2>/dev/null >> "$FILES_TMP"
    sort -u "$FILES_TMP" -o "$FILES_TMP"
    ;;
  staged)
    git diff --name-only --cached --diff-filter=ACMR 2>/dev/null > "$FILES_TMP" || true
    ;;
  path)
    echo "$TARGET" > "$FILES_TMP"
    ;;
esac

# matches_glob FILE GLOB...  -> 0 if FILE's name matches any GLOB
matches_glob() {
  local f="$1"; shift
  local g
  for g in "$@"; do
    # shellcheck disable=SC2254
    case "$f" in $g) return 0 ;; esac
    # shellcheck disable=SC2254
    case "${f##*/}" in $g) return 0 ;; esac   # basename, so "Cargo.toml" matches "rs/Cargo.toml"
  done
  return 1
}

# search PATTERN CATEGORY [glob...]
# NOTE: explicitly-named files are searched by rg/grep even when they do not
# match --glob, so for single-file and --diff/--staged modes the glob is applied
# in the shell (matches_glob) instead of trusting the engine's --glob filter.
# Without this, a .go file would also be matched by the Node/Python/Elixir
# patterns (e.g. os.ReadFile -> readFile), cross-labelling findings.
search() {
  local pattern="$1"; local category="$2"; shift 2
  local globs=("$@")

  if [ "$MODE" = "path" ] && [ -d "$TARGET" ]; then
    # Directory scan: the engine recurses and --glob/--include filters correctly.
    if [ "$ENGINE" = "rg" ]; then
      local args=(--no-heading --line-number --color never -i --hidden --glob '!.git/**' --glob '!node_modules/**' --glob '!target/**' -e "$pattern")
      for g in "${globs[@]}"; do args+=(--glob "$g"); done
      rg "${args[@]}" "$TARGET" 2>/dev/null
    else
      local include=()
      for g in "${globs[@]}"; do include+=(--include="${g#*/}"); done
      grep -rEni "${include[@]}" -e "$pattern" "$TARGET" 2>/dev/null
    fi
  else
    # Explicit file list (single file, or --diff/--staged): filter by extension here.
    local files=() matched=() f
    if [ "$MODE" = "path" ]; then files=("$TARGET"); else mapfile -t files < "$FILES_TMP"; fi
    for f in "${files[@]}"; do
      [ -f "$f" ] && matches_glob "$f" "${globs[@]}" && matched+=("$f")
    done
    [ ${#matched[@]} -eq 0 ] && return 0
    if [ "$ENGINE" = "rg" ]; then
      rg --no-heading --with-filename --line-number --color never -i -e "$pattern" "${matched[@]}" 2>/dev/null
    else
      grep -EnHi -e "$pattern" "${matched[@]}" 2>/dev/null
    fi
  fi | sed "s/^/${category}\t/" | awk '!seen[$0]++'
}

want() { [ -z "$ONLY_LANG" ] || [ "$ONLY_LANG" = "$1" ]; }

JS_GLOBS=("*.js" "*.jsx" "*.ts" "*.tsx" "*.mjs" "*.cjs")
TS_GLOBS=("*.ts" "*.tsx" "*.mts" "*.cts")
PY_GLOBS=("*.py")
EX_GLOBS=("*.ex" "*.exs" "*.eex" "*.heex" "*.leex")
GO_GLOBS=("*.go")
RS_GLOBS=("*.rs")
CI_GLOBS=("*.yml" "*.yaml" "Dockerfile*" "Makefile" "*.sh" "Justfile")

# ============================================================================
# Cross-language: secrets, injection sinks. (A05 Injection, secrets mgmt)
# ============================================================================
search '(api[_-]?key|secret|password|passwd|token|client[_-]?secret|aws_access|private[_-]?key)\s*[:=]\s*["'\''"][A-Za-z0-9/+_=-]{12,}' "SECRETS" \
  "*.js" "*.jsx" "*.ts" "*.tsx" "*.py" "*.ex" "*.exs" "*.go" "*.json" "*.yml" "*.yaml" "*.env*"
search '-----BEGIN (RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----' "SECRETS" "*"

# Shared frontend router open redirect (React Router & Solid Router both use
# useNavigate()->navigate(...) and redirect(...)). Ungated + framework-agnostic
# so it fires once regardless of --lang and never double-counts across the
# react/solidjs blocks below.
search '\b(navigate|redirect)\(\s*[^)]*(searchParams|params|query|location|next|returnTo|url)' "OPEN-REDIRECT" "${JS_GLOBS[@]}"

# ============================================================================
# Node.js / TypeScript backend
# ============================================================================
if want node; then
  search '\b(child_process|exec|execSync|spawn)\b.*(req\.|request\.|input|params|query|body)' "A05-INJECTION-CMD" "${JS_GLOBS[@]}"
  search '\beval\(|new Function\(' "A05-INJECTION-EVAL" "${JS_GLOBS[@]}"
  search '\.(query|raw|execute)\(\s*[`"'\''].*\$\{|\.(query|raw)\(\s*["'\''].*\+' "A05-INJECTION-SQL" "${JS_GLOBS[@]}"
  search '\$where|\bmapReduce\b|\$function' "A05-INJECTION-NOSQL" "${JS_GLOBS[@]}"
  search '__proto__|constructor\s*\[|prototype\s*\[' "A08-PROTOTYPE-POLLUTION" "${JS_GLOBS[@]}"
  search 'Object\.assign\(\s*\w+\s*,\s*req\.(body|query|params)|new \w+\(req\.body\)' "A06-MASS-ASSIGNMENT" "${JS_GLOBS[@]}"
  search '(readFile|createReadStream|sendFile|unlink|readdir)\(.*(req\.|params|query|body)' "A01-PATH-TRAVERSAL" "${JS_GLOBS[@]}"
  search '\b(axios|fetch|http\.get|request|got)\b.*\(.*(req\.|params|query|body|url)' "A01-SSRF" "${JS_GLOBS[@]}"
  search 'res\.redirect\(.*(req\.|params|query|body)' "OPEN-REDIRECT" "${JS_GLOBS[@]}"
  search 'createCipheriv?\(\s*["'\''](des|rc4|aes-128-ecb|.*-ecb)|crypto\.createHash\(\s*["'\''](md5|sha1)' "A04-WEAK-CRYPTO" "${JS_GLOBS[@]}"
  search 'Math\.random\(\)' "A04-WEAK-RANDOM" "${JS_GLOBS[@]}"
  search 'jwt\.(verify|decode)\([^,]*\)|algorithms?\s*:\s*\[?\s*["'\'']none|verify:\s*false|rejectUnauthorized\s*:\s*false' "A07-AUTH-JWT-TLS" "${JS_GLOBS[@]}"
  search 'cors\(\)|origin\s*:\s*["'\'']\*["'\'']|Access-Control-Allow-Origin.*\*' "A02-CORS" "${JS_GLOBS[@]}"
  search 'cookie.*secure\s*:\s*false|httpOnly\s*:\s*false|sameSite\s*:\s*["'\'']?none' "A02-COOKIE-FLAGS" "${JS_GLOBS[@]}"
  search 'helmet\(\)|app\.disable\(\s*["'\'']x-powered-by' "A02-HEADERS-INFO" "${JS_GLOBS[@]}"
  search 'JSON\.parse\(.*(req\.|body)|node-serialize|funcster|serialize-javascript' "A08-DESERIALIZATION" "${JS_GLOBS[@]}"
  # A10:2025 Mishandling of exceptional conditions
  search 'catch\s*(\([^)]*\))?\s*\{\s*\}|\.catch\(\s*\(\s*\w*\s*\)\s*=>\s*(\{\s*\}|null|undefined)\s*\)' "A10-SWALLOWED-ERROR" "${JS_GLOBS[@]}"
  search 'catch\s*(\([^)]*\))?\s*\{\s*(return\s+)?next\(\s*\)' "A10-FAIL-OPEN" "${JS_GLOBS[@]}"
  search '(res\.(send|json|status\(\d+\)\.(send|json)))\(.*\b(err|error|e)\.(stack|message)' "A10-ERROR-LEAK" "${JS_GLOBS[@]}"
  # 21-25: auth protocols, HTTP layer, cross-origin, API, resource exhaustion (references/protocols.md, api-dos.md)
  search 'response_type\s*[:=]\s*["'\''](id_token\s+)?token|code_challenge_method\s*[:=]\s*["'\'']plain|redirect_uri.*(startsWith|includes|indexOf|match|test)\(' "21-OAUTH-CHECK" "${JS_GLOBS[@]}"
  search 'samlify|node-saml|passport-saml|xml-crypto|xml-encryption' "21-SAML-CHECK-VERSION" "${JS_GLOBS[@]}" "package.json"
  search '(readFile\w*|query|join)\([^)]*\bkid\b|\bkid\b.*(\+|join\()|\b(jku|x5u)\b' "21-JWT-HEADER-TRUST" "${JS_GLOBS[@]}"
  search 'req\.(hostname|headers\.host|headers\[["'\'']host|get\(\s*["'\'']host)|x-forwarded-host|trust proxy["'\''],\s*true' "22-HOST-HEADER" "${JS_GLOBS[@]}"
  search 'insecureHTTPParser|--insecure-http-parser' "22-REQUEST-SMUGGLING" "${JS_GLOBS[@]}" "package.json" "Dockerfile*"
  search '(setHeader|res\.header|res\.set|res\.append)\([^)]*,\s*[^)]*req\.(query|params|body|headers)' "22-HEADER-INJECTION" "${JS_GLOBS[@]}"
  search 'origin\s*:\s*(true|\(?\s*\w+\s*,\s*\w+\s*\)?\s*=>)|Access-Control-Allow-Origin["'\'']?\s*,\s*req\.headers\.origin|\.endsWith\(\s*["'\''][^"'\'']*\.(com|in|io|net|org)' "23-CORS-REFLECT" "${JS_GLOBS[@]}"
  search 'frameguard\s*:\s*false|X-Frame-Options["'\'']?\s*,\s*["'\'']ALLOW' "23-CLICKJACKING" "${JS_GLOBS[@]}"
  search 'addEventListener\(\s*["'\'']message["'\'']|window\.onmessage\s*=' "23-POSTMESSAGE-CHECK-ORIGIN" "${JS_GLOBS[@]}"
  search 'postMessage\([^)]*,\s*["'\'']\*["'\'']' "23-POSTMESSAGE-WILDCARD" "${JS_GLOBS[@]}"
  search 'new WebSocket(Server|\.Server)\(|require\(["'\'']ws["'\'']\)|from ["'\'']ws["'\'']|socket\.io|new Server\([^)]*cors' "23-WEBSOCKET-CHECK-ORIGIN" "${JS_GLOBS[@]}"
  search '\.(limit|take)\(\s*(Number\(|parseInt\()?\s*req\.(query|body|params)|(take|limit)\s*:\s*(Number\(|parseInt\()?\s*req\.(query|body)' "24-UNBOUNDED-PAGE-SIZE" "${JS_GLOBS[@]}"
  search 'res\.(json|send)\(\s*(user|account|customer|profile|member)\s*\)' "24-BOPLA-RAW-OBJECT" "${JS_GLOBS[@]}"
  search 'new RegExp\([^)]*(req\.|params|query|body|input)' "25-REDOS-DYNAMIC-REGEX" "${JS_GLOBS[@]}"
  search '(json|urlencoded|raw|text)\(\s*\{[^}]*limit\s*:\s*["'\''][0-9]+\s*mb' "25-LARGE-BODY-LIMIT" "${JS_GLOBS[@]}"
  search 'noent\s*:\s*true|limitInputPixels\s*:\s*(false|0)' "25-PARSER-BOMB" "${JS_GLOBS[@]}"
  search 'adm-zip|unzipper|yauzl|extract-zip|decompress\(|tar\.x\(|\.extractAllTo\(' "14-ZIP-SLIP-CHECK" "${JS_GLOBS[@]}"
fi

# ============================================================================
# React / frontend
# ============================================================================
if want react; then
  search 'dangerouslySetInnerHTML' "A05-XSS-DANGEROUS-HTML" "${JS_GLOBS[@]}"
  search '\.innerHTML\s*=|insertAdjacentHTML|document\.write' "A05-XSS-DOM" "${JS_GLOBS[@]}"
  search 'href=\{[^}]*\}|window\.location\s*=|location\.href\s*=' "OPEN-REDIRECT-XSS" "${JS_GLOBS[@]}"
  search '<Navigate\b[^>]*\bto\s*=\s*\{' "OPEN-REDIRECT" "${JS_GLOBS[@]}"   # React Router <Navigate to={...}/>
  search 'localStorage\.setItem\(.*(token|jwt|secret|password)|sessionStorage\.setItem\(.*(token|jwt)' "A07-TOKEN-IN-STORAGE" "${JS_GLOBS[@]}"
  search 'REACT_APP_[A-Z_]*(SECRET|KEY|TOKEN|PASSWORD)' "SECRETS-CLIENT-BUNDLE" "${JS_GLOBS[@]}"
  search 'target=["'\'']_blank["'\'']' "REL-NOOPENER" "*.jsx" "*.tsx"
fi

# ============================================================================
# SolidJS / SolidStart  (shares the generic frontend sinks in the React block;
# these are the Solid-distinct signatures — see references/solidjs.md)
# ============================================================================
if want solidjs; then
  search 'innerHTML\s*=\s*\{' "A05-XSS-INNERHTML-PROP" "${JS_GLOBS[@]}"
  search '<Dynamic\b[^>]*component\s*=\s*\{' "A05-XSS-DYNAMIC-COMPONENT" "${JS_GLOBS[@]}"
  search 'import\.meta\.env\.VITE_[A-Z_]*(SECRET|KEY|TOKEN|PASSWORD)' "SECRETS-CLIENT-BUNDLE" "${JS_GLOBS[@]}"
  search '["'\'']use server["'\'']' "SOLIDSTART-SERVER-FN" "${JS_GLOBS[@]}"
fi

# ============================================================================
# TypeScript-specific  (sink rules come from the node/react/solidjs blocks,
# which already scan .ts/.tsx; these flag the TS-only trap that types are NOT
# runtime validation, plus NestJS validation/authz — see references/typescript.md)
# ============================================================================
if want typescript; then
  search '(req|request|ctx|context)\.(body|query|params|headers|cookies)(\.\w+)*\s+as\b' "A06-TS-CAST-NOT-VALIDATION" "${TS_GLOBS[@]}"
  search 'JSON\.parse\([^)]*\)\s+as\b' "A06-TS-CAST-NOT-VALIDATION" "${TS_GLOBS[@]}"
  search '\bas any\b|as unknown as\b' "TS-UNSAFE-CAST" "${TS_GLOBS[@]}"
  search '@ts-(ignore|nocheck|expect-error)' "TS-SUPPRESSED-CHECK" "${TS_GLOBS[@]}"
  search 'new ValidationPipe\(' "NESTJS-VALIDATION-PIPE" "${TS_GLOBS[@]}"
fi

# ============================================================================
# Python (Django / Flask / FastAPI)
# ============================================================================
if want python; then
  search '\b(os\.system|os\.popen|subprocess\.(call|run|Popen|check_output))\b.*shell\s*=\s*True' "A05-INJECTION-CMD" "${PY_GLOBS[@]}"
  search '\beval\(|\bexec\(|\b__import__\(' "A05-INJECTION-EVAL" "${PY_GLOBS[@]}"
  search '\.(execute|executemany|raw|extra)\(\s*f["'\'']' "A05-INJECTION-SQL" "${PY_GLOBS[@]}"
  search '\.(execute|executemany|raw|extra)\([^)]*(\.format\(|["'\'']\s*\+|["'\'']\s*%\s*[(a-z_])' "A05-INJECTION-SQL" "${PY_GLOBS[@]}"
  search '\b(pickle|cPickle|dill|shelve|jsonpickle)\.(load|loads)\b|yaml\.load\(' "A08-DESERIALIZATION" "${PY_GLOBS[@]}"
  search 'render_template_string\(|Template\(.*(request|input)|\|\s*safe\b|mark_safe\(|autoescape.*[Ff]alse' "A05-XSS-SSTI" "${PY_GLOBS[@]}" "*.html" "*.jinja*"
  search '(open|os\.remove|os\.path\.join|send_file|send_from_directory)\(.*(request\.|args|form|params|filename)' "A01-PATH-TRAVERSAL" "${PY_GLOBS[@]}"
  search '\b(requests|urllib|httpx|aiohttp|urlopen)\b.*\(.*(request\.|args|form|params|url)' "A01-SSRF" "${PY_GLOBS[@]}"
  search 'verify\s*=\s*False|ssl\._create_unverified|CERT_NONE' "A02-TLS-VERIFY-OFF" "${PY_GLOBS[@]}"
  search 'hashlib\.(md5|sha1)\(|DES\.|ARC4\.|Random\.random\(|\brandom\.(random|randint|choice)\b' "A04-WEAK-CRYPTO" "${PY_GLOBS[@]}"
  search 'DEBUG\s*=\s*True|ALLOWED_HOSTS\s*=\s*\[\s*["'\'']\*' "A02-MISCONFIG-DJANGO" "${PY_GLOBS[@]}" "settings*.py"
  search '@csrf_exempt|csrf_protect.*False|WTF_CSRF_ENABLED\s*=\s*False' "CSRF-DISABLED" "${PY_GLOBS[@]}"
  search 'allow_origins\s*=\s*\[\s*["'\'']\*|CORS_ORIGIN_ALLOW_ALL\s*=\s*True' "A02-CORS" "${PY_GLOBS[@]}"
  search 'lxml.*resolve_entities\s*=\s*True|etree\.parse\(|XMLParser\(' "XXE" "${PY_GLOBS[@]}"
  # A10:2025 Mishandling of exceptional conditions
  search '^\s*except\s*(Exception|BaseException)?\s*(as\s+\w+)?\s*:\s*(pass)?\s*$' "A10-BROAD-EXCEPT" "${PY_GLOBS[@]}"
  search '^\s*assert\s+.*(auth|perm|admin|role|owner|token|is_staff|is_superuser|allowed)' "A10-ASSERT-AS-CHECK" "${PY_GLOBS[@]}"
  search 'return.*\{\s*["'\'']error["'\'']\s*:\s*str\((e|err|exc)\)' "A10-ERROR-LEAK" "${PY_GLOBS[@]}"
  # 21-25
  search 'response_type\s*=\s*["'\''](id_token\s+)?token|code_challenge_method\s*=\s*["'\'']plain|verify_signature["'\'']?\s*:\s*False|options\s*=\s*\{[^}]*verify_(aud|exp)["'\'']?\s*:\s*False' "21-OAUTH-JWT-CHECK" "${PY_GLOBS[@]}"
  search 'onelogin\.saml2|python3-saml|pysaml2|saml2\.' "21-SAML-CHECK-VERSION" "${PY_GLOBS[@]}" "requirements*.txt" "pyproject.toml"
  search 'request\.(host|url_root|host_url)\b|get_host\(\)|build_absolute_uri\(|USE_X_FORWARDED_HOST\s*=\s*True' "22-HOST-HEADER" "${PY_GLOBS[@]}"
  search 'response\[["'\''][A-Za-z-]+["'\'']\]\s*=\s*.*request\.|headers\[["'\''][A-Za-z-]+["'\'']\]\s*=\s*.*request\.' "22-HEADER-INJECTION" "${PY_GLOBS[@]}"
  search 'CORS_ALLOW_ALL_ORIGINS\s*=\s*True|allow_origin_regex|CORS_ORIGIN_REGEX_WHITELIST|origins\s*=\s*["'\'']\*' "23-CORS-REFLECT" "${PY_GLOBS[@]}"
  search 'xframe_options_exempt|X_FRAME_OPTIONS\s*=\s*["'\'']ALLOW' "23-CLICKJACKING" "${PY_GLOBS[@]}"
  search 'AsyncWebsocketConsumer|WebsocketConsumer|@\w+\.websocket\(|flask_sock|flask_socketio|cors_allowed_origins\s*=\s*["'\'']\*' "23-WEBSOCKET-CHECK-ORIGIN" "${PY_GLOBS[@]}"
  search '\[\s*:\s*(int\()?\s*request\.(args|GET|query_params)|\.limit\(\s*(int\()?\s*request\.|page_size_query_param' "24-UNBOUNDED-PAGE-SIZE" "${PY_GLOBS[@]}"
  search 'fields\s*=\s*["'\'']__all__["'\'']' "24-BOPLA-ALL-FIELDS" "${PY_GLOBS[@]}"
  search 're\.(compile|match|search|fullmatch|findall|sub)\([^)]*request\.' "25-REDOS-DYNAMIC-REGEX" "${PY_GLOBS[@]}"
  search 'MAX_IMAGE_PIXELS\s*=\s*None|from xml\.(etree|dom|sax)|import xml\.(etree|dom|sax)|xml\.dom\.minidom' "25-PARSER-BOMB" "${PY_GLOBS[@]}"
  search '\.extractall\(|\.extract\(|shutil\.unpack_archive\(' "14-ZIP-SLIP-CHECK" "${PY_GLOBS[@]}"
fi

# ============================================================================
# Elixir (Phoenix / Ecto)
# ============================================================================
if want elixir; then
  search 'System\.cmd\(.*(params|conn|input)|:os\.cmd|Code\.eval_string|Code\.eval_quoted' "A05-INJECTION-CMD-EVAL" "${EX_GLOBS[@]}"
  search 'Ecto\.Adapters\.SQL\.query|fragment\(\s*"[^"]*#\{|Repo\.query\(.*#\{' "A05-INJECTION-SQL" "${EX_GLOBS[@]}"
  search 'raw\(|{:safe' "A05-XSS-RAW" "${EX_GLOBS[@]}"
  search ':erlang\.binary_to_term|:erlang\.binary_to_atom|String\.to_atom\(' "A08-ATOM-DESERIALIZATION" "${EX_GLOBS[@]}"
  search 'cast\(.*,\s*__schema__\(:fields\)|cast_assoc.*with:.*&|\|>\s*cast\(params,' "A06-MASS-ASSIGNMENT" "${EX_GLOBS[@]}"
  search 'plug :protect_from_forgery|protect_from_forgery' "CSRF-CHECK" "${EX_GLOBS[@]}"
  search 'File\.(read|rm|stream|open)\(.*(params|conn)' "A01-PATH-TRAVERSAL" "${EX_GLOBS[@]}"
  search 'HTTPoison|Finch|Req\.|Tesla.*(params|conn|url)' "A01-SSRF" "${EX_GLOBS[@]}"
  search ':crypto\.hash\(\s*:(md5|sha)\b|:rand\.uniform|:crypto\.rand_uniform' "A04-WEAK-CRYPTO" "${EX_GLOBS[@]}"
  search 'verify:\s*:verify_none|secure:\s*false|http_only:\s*false' "A02-TLS-COOKIE" "${EX_GLOBS[@]}"
  # A10:2025 Mishandling of exceptional conditions
  search 'rescue\s+_\s*->|catch\s+_\s*,\s*_\s*->' "A10-SWALLOWED-ERROR" "${EX_GLOBS[@]}"
  search 'debug_errors:\s*true' "A10-ERROR-LEAK" "${EX_GLOBS[@]}"
  # 21-25
  search 'Samly|:esaml|samly' "21-SAML-CHECK-VERSION" "${EX_GLOBS[@]}" "mix.exs"
  search 'conn\.host\b|x-forwarded-host' "22-HOST-HEADER" "${EX_GLOBS[@]}"
  search 'put_resp_header\([^)]*params' "22-HEADER-INJECTION" "${EX_GLOBS[@]}"
  search 'check_origin:\s*false' "23-WEBSOCKET-CHECK-ORIGIN" "${EX_GLOBS[@]}"
  search 'origin:\s*["'\'']\*|origins:\s*["'\'']\*|CORSPlug' "23-CORS-REFLECT" "${EX_GLOBS[@]}"
  search 'limit\(\s*\^?\s*(params|String\.to_integer\(params)' "24-UNBOUNDED-PAGE-SIZE" "${EX_GLOBS[@]}"
  search '@derive\s+(\{\s*)?Jason\.Encoder\s*$|@derive\s+Jason\.Encoder\b[^,]' "24-BOPLA-DERIVE-ALL" "${EX_GLOBS[@]}"
  search 'Regex\.compile!?\([^)]*params|~r/.*#\{' "25-REDOS-DYNAMIC-REGEX" "${EX_GLOBS[@]}"
  search ':xmerl_scan|SweetXml' "25-PARSER-BOMB-XXE" "${EX_GLOBS[@]}"
  search ':zip\.(unzip|extract)|:erl_tar\.extract' "14-ZIP-SLIP-CHECK" "${EX_GLOBS[@]}"
fi

# ============================================================================
# Go (net/http, gin/echo/fiber, database/sql, gorm)
# ============================================================================
if want go; then
  search '\.(Query|QueryRow|Exec|QueryContext|ExecContext|Raw|Where)\(\s*fmt\.Sprintf|\.(Query|QueryRow|Exec|Raw|Where)\(\s*"[^"]*"\s*\+' "A05-INJECTION-SQL" "${GO_GLOBS[@]}"
  search 'exec\.Command(Context)?\(\s*"(sh|bash|/bin/sh|/bin/bash|cmd|powershell)"' "A05-INJECTION-CMD" "${GO_GLOBS[@]}"
  search '"text/template"|template\.(HTML|JS|URL|CSS|HTMLAttr)\(' "A05-XSS-TEMPLATE" "${GO_GLOBS[@]}"
  search '(os\.(Open|ReadFile|Create|Remove)|ioutil\.ReadFile|http\.ServeFile)\(.*(r\.|req\.|param|query|input|c\.Param|c\.Query)|filepath\.Join\([^)]*(r\.|req\.|param|query|input|c\.Param|c\.Query)' "A01-PATH-TRAVERSAL" "${GO_GLOBS[@]}"
  search 'http\.(Get|Post|Head|PostForm)\(.*(r\.|req\.|param|query|input|url|c\.Query)|http\.NewRequest(WithContext)?\(.*(r\.|param|query|url)' "A01-SSRF" "${GO_GLOBS[@]}"
  search 'http\.Redirect\([^)]*(r\.URL|r\.Form|c\.Query|param|query|next|returnTo)' "OPEN-REDIRECT" "${GO_GLOBS[@]}"
  search 'InsecureSkipVerify\s*:\s*true' "A02-TLS-VERIFY-OFF" "${GO_GLOBS[@]}"
  search 'crypto/md5|crypto/sha1|crypto/des|crypto/rc4|md5\.New|sha1\.New|"math/rand"|math/rand\.' "A04-WEAK-CRYPTO" "${GO_GLOBS[@]}"
  search 'SigningMethodNone|UnsafeAllowNoneSignature|jwt\.Parse\(' "A07-AUTH-JWT" "${GO_GLOBS[@]}"
  search 'encoding/gob|gob\.NewDecoder|yaml\.Unmarshal\([^)]*interface' "A08-DESERIALIZATION" "${GO_GLOBS[@]}"
  search 'Access-Control-Allow-Origin.*\*|AllowAllOrigins\s*:\s*true|AllowOrigins.*"\*"' "A02-CORS" "${GO_GLOBS[@]}"
  search '(c\.(Bind|BindJSON|ShouldBind|ShouldBindJSON)|json\.NewDecoder\([^)]*\)\.Decode)\(&' "A06-MASS-ASSIGNMENT" "${GO_GLOBS[@]}"
  # A10:2025 Mishandling of exceptional conditions
  search '^\s*_\s*=\s*[A-Za-z_][A-Za-z0-9_.]*\(' "A10-IGNORED-ERROR" "${GO_GLOBS[@]}"
  search 'http\.Error\([^,]+,\s*err\.Error\(\)' "A10-ERROR-LEAK" "${GO_GLOBS[@]}"
  search '^\s*go\s+func\s*\(' "A10-GOROUTINE-PANIC-CHECK" "${GO_GLOBS[@]}"
  # 21-25
  search 'crewjam/saml|gosaml2|goxmldsig' "21-SAML-CHECK-VERSION" "${GO_GLOBS[@]}" "go.mod"
  search 'r\.Host\b|X-Forwarded-Host' "22-HOST-HEADER" "${GO_GLOBS[@]}"
  search 'Header\(\)\.(Set|Add)\([^)]*,\s*r\.(URL|Form|Header)' "22-HEADER-INJECTION" "${GO_GLOBS[@]}"
  search 'CheckOrigin\s*:\s*func\([^)]*\)\s*bool\s*\{\s*return\s+true|InsecureSkipVerify:\s*true.*websocket|OriginPatterns:\s*\[\]string\{\s*"\*"' "23-WEBSOCKET-CHECK-ORIGIN" "${GO_GLOBS[@]}"
  search 'Header\(\)\.Set\(\s*"Access-Control-Allow-Origin"\s*,\s*r\.Header\.Get\(\s*"Origin"|AllowOriginFunc' "23-CORS-REFLECT" "${GO_GLOBS[@]}"
  search 'reflection\.Register\(|_ "net/http/pprof"' "24-DEBUG-SURFACE-IN-PROD" "${GO_GLOBS[@]}"
  search 'archive/zip|archive/tar' "14-ZIP-SLIP-CHECK" "${GO_GLOBS[@]}"
  search 'gzip\.NewReader\(|flate\.NewReader\(|zlib\.NewReader\(' "25-DECOMPRESSION-CAP-CHECK" "${GO_GLOBS[@]}"
fi

# ============================================================================
# Rust (axum / actix-web / rocket, sqlx / diesel, reqwest, askama / tera / maud)
# ============================================================================
if want rust; then
  search '(query|query_as|query_scalar|sql_query|from_string|execute)\(\s*&?\s*format!' "A05-INJECTION-SQL" "${RS_GLOBS[@]}"
  search 'Command::new\(\s*"(sh|bash|/bin/sh|/bin/bash|cmd|cmd\.exe|powershell)"' "A05-INJECTION-CMD" "${RS_GLOBS[@]}"
  search 'PreEscaped\(|\|\s*safe\b|inner_html\s*=|from_html_unchecked|Html\(\s*format!' "A05-XSS-TEMPLATE" "${RS_GLOBS[@]}" "*.html" "*.jinja*" "*.tera"
  search '\.join\([^)]*(param|query|path|name|file|req|input|body)|File::open\([^)]*(param|query|req|input|name)|fs::(read|read_to_string|write|remove_file)\([^)]*(param|query|req|input|name)' "A01-PATH-TRAVERSAL" "${RS_GLOBS[@]}"
  search 'reqwest::get\(|\.(get|post|put|request)\(\s*&?(url|target|callback|webhook|link|uri)\b' "A01-SSRF" "${RS_GLOBS[@]}"
  search 'danger_accept_invalid_(certs|hostnames)\(\s*true' "A02-TLS-VERIFY-OFF" "${RS_GLOBS[@]}"
  search 'CorsLayer::(permissive|very_permissive)|Cors::permissive\(|allow_origin\(\s*Any' "A02-CORS" "${RS_GLOBS[@]}"
  search '\bmd5::|\bsha1::|Md5::|Sha1::|seed_from_u64|SmallRng' "A04-WEAK-CRYPTO" "${RS_GLOBS[@]}"
  search 'insecure_disable_signature_validation|dangerous_insecure_decode|validate_exp\s*=\s*false' "A07-AUTH-JWT" "${RS_GLOBS[@]}"
  search 'bincode::(deserialize|decode_from)|rmp_serde::from_|postcard::from_bytes|disable_recursion_limit' "A08-DESERIALIZATION" "${RS_GLOBS[@]}"
  search '(Json|web::Json|Form|web::Form)<\s*(User|Account|Customer|Member|Profile|Order|Payment)\s*>' "A06-MASS-ASSIGNMENT" "${RS_GLOBS[@]}"
  # A10:2025 — panics as DoS, swallowed errors, silent overflow / truncation, leaky errors.
  # Tests, benches, examples and build scripts are filtered out: a panic there is not attacker-reachable.
  {
  search '\.unwrap\(\)|\.expect\(' "A10-PANIC-UNWRAP" "${RS_GLOBS[@]}"
  search '^\s*let\s+_\s*=\s*[^;]*\(|\)\s*\.ok\(\)\s*;' "A10-SWALLOWED-ERROR" "${RS_GLOBS[@]}"
  search '\bas\s+(u8|u16|u32|i8|i16|i32|usize)\b' "A10-SILENT-TRUNCATION" "${RS_GLOBS[@]}"
  search 'format!\(\s*"[^"]*\{(e|err|error)?:\?\}' "A10-ERROR-LEAK-CHECK" "${RS_GLOBS[@]}"
  search 'panic\s*=\s*"abort"' "A10-PANIC-ABORTS-PROCESS" "Cargo.toml"
  # Memory safety: every hit needs a // SAFETY: justification and review
  search '\bunsafe\s*(\{|fn|impl)|mem::transmute|from_raw_parts|get_unchecked|set_len\(|assume_init|static\s+mut\b' "MEM-UNSAFE" "${RS_GLOBS[@]}"
  } | grep -Ev '/(tests|benches|examples|fuzz)/|_test\.rs:|/build\.rs:' 
  # 21-25
  search 'samael|\bkid\b.*(format!|join)' "21-SAML-JWT-CHECK" "${RS_GLOBS[@]}" "Cargo.toml"
  search 'header::HOST|TypedHeader<Host>|\bHost\(|x-forwarded-host' "22-HOST-HEADER" "${RS_GLOBS[@]}"
  search 'WebSocketUpgrade|ws::start\(|actix_ws::handle' "23-WEBSOCKET-CHECK-ORIGIN" "${RS_GLOBS[@]}"
  search 'AllowOrigin::mirror_request|allow_origin\(\s*AllowOrigin::predicate|allowed_origin_fn' "23-CORS-REFLECT" "${RS_GLOBS[@]}"
  search 'tonic_reflection' "24-DEBUG-SURFACE-IN-PROD" "${RS_GLOBS[@]}"
  search 'DefaultBodyLimit::disable|fancy_regex' "25-RESOURCE-LIMIT-CHECK" "${RS_GLOBS[@]}"
  search 'zip::ZipArchive|tar::Archive|\.unpack\(' "14-ZIP-SLIP-CHECK" "${RS_GLOBS[@]}"
fi

# ============================================================================
# Cross-language API surface: GraphQL and gRPC config (category 24).
# Patterns are framework names, so they cannot cross-label between languages.
# ============================================================================
API_GLOBS=()
case "$ONLY_LANG" in
  "")                           API_GLOBS=("${JS_GLOBS[@]}" "${PY_GLOBS[@]}" "${EX_GLOBS[@]}" "${GO_GLOBS[@]}" "${RS_GLOBS[@]}") ;;
  node|typescript|react|solidjs) API_GLOBS=("${JS_GLOBS[@]}") ;;
  python) API_GLOBS=("${PY_GLOBS[@]}") ;;
  elixir) API_GLOBS=("${EX_GLOBS[@]}") ;;
  go)     API_GLOBS=("${GO_GLOBS[@]}") ;;
  rust)   API_GLOBS=("${RS_GLOBS[@]}") ;;
esac
if [ ${#API_GLOBS[@]} -gt 0 ]; then
  search 'introspection\s*[:=]\s*(true|True)|graphiql\s*[:=]\s*(true|True)|playground\s*[:=]\s*(true|True)|allowBatchedHttpRequests\s*:\s*true|csrfPrevention\s*:\s*false' "24-GRAPHQL-CONFIG" "${API_GLOBS[@]}"
  search 'new ApolloServer\(|createYoga\(|graphqlHTTP\(|mercurius|strawberry\.Schema\(|graphene\.Schema\(|use Absinthe\.Schema|handler\.NewDefaultServer\(|async_graphql::Schema' "24-GRAPHQL-CHECK-LIMITS" "${API_GLOBS[@]}"
  search 'grpc_reflection|@grpc/reflection|ReflectionService' "24-DEBUG-SURFACE-IN-PROD" "${API_GLOBS[@]}"
fi

# ============================================================================
# A03:2025 Software supply chain — language-neutral (CI, manifests, installers)
# ============================================================================
if want supply || [ -z "$ONLY_LANG" ]; then
  search 'uses:\s*[^@#[:space:]]+@(v?[0-9]+(\.[0-9]+)*|main|master|latest|dev)\s*$' "A03-ACTION-NOT-SHA-PINNED" "*.yml" "*.yaml"
  search 'pull_request_target' "A03-CI-UNTRUSTED-CHECKOUT" "*.yml" "*.yaml"
  search '(curl|wget)[^|]*\|\s*(sudo\s+)?(sh|bash)\b' "A03-CURL-PIPE-SHELL" "${CI_GLOBS[@]}" "*.md"
  search '\bnpm (install|i)\b' "A03-CI-NPM-INSTALL-NOT-CI" "*.yml" "*.yaml" "Dockerfile*"
  search '\bcargo (build|test|install)\b' "A03-CI-CARGO-CHECK-LOCKED" "*.yml" "*.yaml" "Dockerfile*"
  search 'GONOSUMDB|GONOSUMCHECK|GOINSECURE|GOPROXY=direct|-mod=mod' "A03-GO-CHECKSUM-OFF" "${CI_GLOBS[@]}" "*.env*"
  search '"(pre|post)?install"\s*:' "A03-INSTALL-SCRIPT" "package.json"
  search '"[^"]+"\s*:\s*"(\*|latest|git\+|github:|https?://)' "A03-UNPINNED-DEP" "package.json"
  search '--extra-index-url|git\+https?://' "A03-PY-INDEX-OR-GIT-DEP" "requirements*.txt" "pyproject.toml" "*.cfg"
  search '\bgit\s*=\s*"' "A03-RUST-GIT-DEP-CHECK-REV" "Cargo.toml"
  search '^replace\s' "A03-GO-REPLACE" "go.mod"

  # Missing lockfiles (directory scans only)
  if [ "$MODE" = "path" ] && [ -d "$TARGET" ]; then
    while IFS= read -r m; do
      d="$(dirname "$m")"
      case "$(basename "$m")" in
        package.json)  ls "$d"/package-lock.json "$d"/pnpm-lock.yaml "$d"/yarn.lock "$d"/bun.lock "$d"/bun.lockb >/dev/null 2>&1 || printf 'A03-NO-LOCKFILE\t%s:1\tpackage.json without a lockfile\n' "$m" ;;
        Cargo.toml)    [ -f "$d/Cargo.lock" ] || grep -q '^\[workspace\]' "$m" || printf 'A03-NO-LOCKFILE\t%s:1\tCargo.toml without Cargo.lock (may live at the workspace root)\n' "$m" ;;
        go.mod)        [ -f "$d/go.sum" ] || printf 'A03-NO-LOCKFILE\t%s:1\tgo.mod without go.sum\n' "$m" ;;
        pyproject.toml) ls "$d"/uv.lock "$d"/poetry.lock "$d"/pdm.lock "$d"/requirements*.txt >/dev/null 2>&1 || printf 'A03-NO-LOCKFILE\t%s:1\tpyproject.toml without a lockfile\n' "$m" ;;
      esac
    done < <(find "$TARGET" \( -name node_modules -o -name .git -o -name target -o -name .venv \) -prune -o \( -name package.json -o -name Cargo.toml -o -name go.mod -o -name pyproject.toml \) -print 2>/dev/null)
  fi
fi

exit 0
