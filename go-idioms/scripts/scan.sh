#!/usr/bin/env bash
#
# scan.sh - grep pre-filter for go-idioms.
#
# HIGH-RECALL, LOW-PRECISION. It finds discarded errors, panics, Must calls,
# detached contexts, default HTTP clients, bare goroutines, error-string
# comparisons, deprecated APIs and similar, so the reviewer can triage each one
# against references/catalog.md. It can't see whether an error is checked later or
# a goroutine is waited on elsewhere. go vet and the linters are the authority.
#
# Usage:
#   scan.sh [PATH]     Scan a directory or file (default: current dir)
#   scan.sh --diff     Scan only files changed vs HEAD and the branch base
#   scan.sh --staged   Scan only staged files
#
# Output: ID \t file:line:matched text. Exit code is always 0.

set -uo pipefail

TARGET="."
MODE="path"

while [ $# -gt 0 ]; do
  case "$1" in
    --diff)   MODE="diff" ;;
    --staged) MODE="staged" ;;
    -h|--help) sed -n '2,16 p' "$0"; exit 0 ;;
    *)        TARGET="$1" ;;
  esac
  shift
done

if command -v rg >/dev/null 2>&1; then
  ENGINE="rg"
else
  ENGINE="grep"
  echo "# note: ripgrep (rg) not found, falling back to grep (slower, fewer features)" >&2
fi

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

matches_glob() {
  local f="$1"; shift
  local g
  for g in "$@"; do
    # shellcheck disable=SC2254
    case "$f" in $g) return 0 ;; esac
  done
  return 1
}

search() {
  local pattern="$1"; local category="$2"; shift 2
  local globs=("$@")

  if [ "$MODE" = "path" ] && [ -d "$TARGET" ]; then
    if [ "$ENGINE" = "rg" ]; then
      local args=(--no-heading --line-number --color never -e "$pattern")
      for g in "${globs[@]}"; do args+=(--glob "$g"); done
      rg "${args[@]}" "$TARGET" 2>/dev/null
    else
      local include=()
      for g in "${globs[@]}"; do include+=(--include="${g#*/}"); done
      grep -rEn --exclude-dir=testdata --exclude-dir=vendor --exclude-dir=.git "${include[@]}" -e "$pattern" "$TARGET" 2>/dev/null
    fi
  else
    local files=() matched=() f
    if [ "$MODE" = "path" ]; then files=("$TARGET"); else mapfile -t files < "$FILES_TMP"; fi
    for f in "${files[@]}"; do
      [ -f "$f" ] && matches_glob "$f" "${globs[@]}" && matched+=("$f")
    done
    [ ${#matched[@]} -eq 0 ] && return 0
    if [ "$ENGINE" = "rg" ]; then
      rg --no-heading --with-filename --line-number --color never -e "$pattern" "${matched[@]}" 2>/dev/null
    else
      grep -EnH -e "$pattern" "${matched[@]}" 2>/dev/null
    fi
  fi | sed "s/^/${category}\t/" | awk '!seen[$0]++'
}

GO=("*.go")

# Same as search, minus _test.go files: for checks that only matter in production code.
search_prod() { search "$@" | grep -v '_test\.go:'; }

# G-ERR
search '^\s*_\s*(,\s*_\s*)?=\s*[A-Za-z_][A-Za-z0-9_.]*\(|,\s*_\s*:?=\s*[A-Za-z_][A-Za-z0-9_.]*\('  "G-ERR-01-DISCARDED?"   "${GO[@]}"
search '^\s*defer\s+[a-z][A-Za-z0-9_]*\.Close\(\)'             "G-ERR-02-DEFER-CLOSE?" "${GO[@]}"
search 'Errorf\(.*%v.*\berr\)'                              "G-ERR-04-V-NOT-W?"     "${GO[@]}"
search 'err\.Error\(\)\s*(==|!=)|Contains\(err\.Error\(\)'     "G-ERR-05-STRING-CMP"   "${GO[@]}"
search 'err\s*(==|!=)\s*(sql\.ErrNoRows|pgx\.ErrNoRows|io\.EOF|context\.(Canceled|DeadlineExceeded)|Err[A-Z])' "G-ERR-06-EQ-NOT-IS?" "${GO[@]}"
search '(errors\.New|Errorf)\("[A-Z]'                          "G-ERR-07-CAPITALISED?" "${GO[@]}"

# G-PANIC
search_prod '\bpanic\('                                             "G-PANIC-01-PANIC?"     "${GO[@]}"
search '\bMust[A-Z]?[A-Za-z]*\('                               "G-PANIC-02-MUST?"      "${GO[@]}"
search 'log\.Fatal|log\.Panic|os\.Exit\('                      "G-PANIC-03-EXIT?"      "${GO[@]}"
search_prod '\.\([A-Za-z*.\[\]]+\)\s*$|=\s*[a-z][A-Za-z0-9_]*\.\([A-Za-z*.]+\)\s*$' "G-PANIC-04-ASSERT?" "${GO[@]}"

# G-CTX
search_prod 'context\.(Background|TODO)\(\)'                        "G-CTX-01-DETACHED?"    "${GO[@]}"
search '\.(Query|QueryRow|Exec|Prepare|Begin)\('               "G-CTX-02-NO-CTX?"      "${GO[@]}"
search '\bctx\s+context\.Context\s*$|^\s+ctx\s+context\.Context' "G-CTX-03-CTX-FIELD?" "${GO[@]}"
search 'context\.WithValue\('                                  "G-CTX-05-WITHVALUE?"   "${GO[@]}"

# G-CONC
search_prod '\bgo\s+(func\b|[a-zA-Z_][A-Za-z0-9_.]*\()'             "G-CONC-01-OWNER?"      "${GO[@]}"
search 'time\.Sleep\('                                         "G-CONC-07-SLEEP?"      "${GO[@]}"

# G-TYPE
search '=\s*iota\s*$'                                          "G-TYPE-02-IOTA-ZERO?"  "${GO[@]}"
search_prod '\bfloat(32|64)\b'                                      "G-TYPE-05-FLOAT?"      "${GO[@]}"

# G-IFACE
search 'interface\{\}'                                         "G-IFACE-05-ANY?"       "${GO[@]}"

# G-STRUCT
search '^func init\(\)'                                        "G-STRUCT-02-INIT"      "${GO[@]}"
search '^package (util|utils|common|helpers?|base|misc|models?)$' "G-STRUCT-03-GRAB-BAG" "${GO[@]}"
search_prod '^var\s+[A-Za-z_]+\s+(\*|map\[)?[A-Za-z.]*(DB|Pool|Client|Conn|Config|Cache|Mutex|Logger)\b' "G-STRUCT-01-GLOBAL?" "${GO[@]}"

# G-HTTP
search_prod 'http\.(Get|Post|Head|PostForm)\(|http\.DefaultClient|&?http\.Client\{\}' "G-HTTP-01-NO-TIMEOUT" "${GO[@]}"
search_prod 'io(util)?\.ReadAll\('                                  "G-HTTP-03-UNCAPPED?"   "${GO[@]}"
search_prod 'http\.Server\{|fiber\.New\('                           "G-HTTP-04-SRV-TIMEOUT?" "${GO[@]}"
search_prod 'json\.Unmarshal\(|\.BodyParser\(|\.Bind\(\)\.Body\('    "G-HTTP-05-UNKNOWN-FIELDS?" "${GO[@]}"

# G-NAME
search 'func \([a-z]+ \*?[A-Z][A-Za-z]*\) Get[A-Z][A-Za-z]*\(' "G-NAME-02-GETTER?"     "${GO[@]}"
search 'func \((this|self) '                                   "G-NAME-03-RECEIVER"    "${GO[@]}"
search '[a-z](Id|Url|Uri|Http|Json|Api|Sql|Uuid)(\b|[A-Z(])' "G-NAME-01-INITIALISM?" "${GO[@]}"

# G-TEST
search 't\.Skip\('                                             "G-TEST-06-SKIP"        "*_test.go"

# G-MOD
search '"io/ioutil"'                                           "G-MOD-IOUTIL"          "${GO[@]}"
search '^\s+[a-z][A-Za-z0-9_]* := [a-z][A-Za-z0-9_]*\s*$'      "G-MOD-LOOPVAR-COPY?"   "${GO[@]}"
exit 0
