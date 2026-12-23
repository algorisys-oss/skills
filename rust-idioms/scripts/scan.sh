#!/usr/bin/env bash
#
# scan.sh - grep pre-filter for rust-idioms.
#
# HIGH-RECALL, LOW-PRECISION. It finds unwrap/expect, panicking macros, `as` casts,
# discarded results, silenced lints, blocking calls, clones and similar, so the
# reviewer can triage each one against references/catalog.md. It can't tell whether
# a clone is needed, a cast is lossless or a std::fs call is outside async code.
# Clippy with the standard lint block is the authority; this only points.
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
      grep -rEn --exclude-dir=target --exclude-dir=vendor --exclude-dir=.git "${include[@]}" -e "$pattern" "$TARGET" 2>/dev/null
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

RS=("*.rs")

# R-PANIC: unwrap and expect are findings everywhere, tests included.
search '\.unwrap(_err)?\(\)'                              "R-PANIC-01-UNWRAP"        "${RS[@]}"
search '\.expect(_err)?\('                                "R-PANIC-02-EXPECT"        "${RS[@]}"
search '\b(panic|todo|unimplemented|unreachable)!'      "R-PANIC-04-MACRO?"        "${RS[@]}"
search '[A-Za-z0-9_)]\[[A-Za-z0-9_ +*/-]*(\.\.=?[A-Za-z0-9_ +*/-]*)?\]' "R-PANIC-03-INDEX?"   "${RS[@]}"
search 'clippy::(unwrap_used|expect_used)'              "R-PANIC-06-SILENCED"      "${RS[@]}"

# R-CAST: `as` between numeric types.
search '\bas (u8|u16|u32|u64|u128|usize|i8|i16|i32|i64|i128|isize|f32|f64)\b' "R-CAST-01-AS?" "${RS[@]}"

# R-ERR
search 'let _ =|let _: '                                "R-ERR-01-DISCARDED?"      "${RS[@]}"
search '\.ok\(\);|unwrap_or_default\(\)'                "R-ERR-02-SWALLOWED?"      "${RS[@]}"
search 'Err\(_\)\s*=>'                                  "R-ERR-03-ERR-DROPPED?"    "${RS[@]}"
search 'Result<[^>]*,\s*String>|Box<dyn (std::error::)?Error' "R-ERR-04-STRINGLY?" "${RS[@]}"
search '\banyhow::|use anyhow'                          "R-ERR-05-ANYHOW?"         "${RS[@]}"

# R-TYPE
search '_\s*=>'                                         "R-TYPE-04-WILDCARD?"      "${RS[@]}"
search ':\s*f(32|64)\b'                                 "R-TYPE-06-FLOAT?"         "${RS[@]}"
search 'derive\([^)]*Deserialize'                       "R-TYPE-08-DENY-UNKNOWN?"  "${RS[@]}"

# R-OWN
search ':\s*&(mut\s+)?(String|Vec<|Box<)'               "R-OWN-01-PTR-ARG"         "${RS[@]}"
search '\.clone\(\)'                                    "R-OWN-02-CLONE?"          "${RS[@]}"
search 'Rc<RefCell<|Arc<Mutex<|Arc<RwLock<'             "R-OWN-05-SHARED-MUT?"     "${RS[@]}"

# R-ITER
search 'in 0\s*\.\.\s*[a-z_.]+\.len\(\)'                "R-ITER-01-INDEX-LOOP"     "${RS[@]}"

# R-ASYNC
search 'std::fs::|use std::fs\b|std::thread::sleep|reqwest::blocking|(^|[^:a-z_])fs::(read|write|create|open|remove|copy|rename|metadata)' "R-ASYNC-01-BLOCKING?" "${RS[@]}"
search 'std::sync::(Mutex|RwLock)'                      "R-ASYNC-02-SYNC-LOCK?"    "${RS[@]}"
search 'tokio::spawn\(|task::spawn\('                   "R-ASYNC-03-SPAWN-OWNER?"  "${RS[@]}"
search 'reqwest::get\(|Client::new\(\)'                 "R-ASYNC-05-CLIENT?"       "${RS[@]}"

# R-STRUCT
search 'macro_rules!'                                   "R-STRUCT-03-MACRO"        "${RS[@]}"
search 'static mut |static [A-Z_0-9]+:\s*(std::sync::)?(Mutex|RwLock|OnceLock|LazyLock)' "R-STRUCT-05-GLOBAL" "${RS[@]}"
search '\bunsafe\s*(\{|fn|impl)'                        "R-STRUCT-07-UNSAFE"       "${RS[@]}"

# R-LINT
search '#!?\[allow\('                                   "R-LINT-03-ALLOW"          "${RS[@]}"
search 'allow-(unwrap|expect)-in-tests'                 "R-LINT-02-RELAXED"        "clippy.toml" "*/clippy.toml" ".clippy.toml"
search '(unwrap|expect)_used\s*=\s*"(allow|warn)"|(unwrap_used|expect_used)\s*=\s*\{[^}]*"(allow|warn)"' "R-LINT-02-RELAXED" "Cargo.toml" "*/Cargo.toml"
exit 0
