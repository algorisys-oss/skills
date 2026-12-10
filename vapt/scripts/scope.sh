#!/usr/bin/env bash
#
# scope.sh - the authorization and scope gate for the vapt skill.
#
# Every request vapt sends, and every tool it runs, goes through this first.
# It reads a plain-text scope file and FAILS CLOSED: a missing file, a missing
# authorization line, an expired or unparseable test window, or a host that is
# not explicitly allowed all mean "do not test".
#
# Usage:
#   scope.sh show                 Validate the scope file and print a summary
#   scope.sh check URL|HOST...    Exit 0 only if every target is in scope
#   scope.sh rate                 Print the max requests/second (default 2)
#   scope.sh forbids TEST         Exit 0 if TEST is forbidden (e.g. dos, bruteforce)
#   scope.sh env                  Print the environment (staging|production|...)
#
# Scope file: $VAPT_SCOPE, else ./vapt-scope.txt. Format (one directive per line, # comments):
#   authorization  <reference to the written permission: letter, ticket, email + date>   REQUIRED
#   owner          <who granted it>
#   env            staging | production | uat | dev
#   window         <ISO start> <ISO end>       e.g. 2026-12-10T09:00:00+05:30 2026-12-12T18:00:00+05:30
#   rate           <max requests per second>   default 2
#   allow          <host | *.domain | IPv4>    at least one REQUIRED; wildcard matches subdomains only
#   deny           <host | *.domain | IPv4>    deny always wins over allow
#   forbid         <test> [<test>...]          e.g. dos bruteforce data-modification social-engineering
#   accounts       <label> [<label>...]        test-account labels only, never passwords
#
# Exit codes: 0 = ok / in scope, 1 = out of scope / not forbidden, 2 = scope file invalid (do not test).

set -uo pipefail

SCOPE="${VAPT_SCOPE:-./vapt-scope.txt}"

die() { echo "scope: $*" >&2; exit 2; }

[ -f "$SCOPE" ] || die "no scope file at $SCOPE - write one (see vapt/references/engagement.md) before any testing"

# directive VALUE...  - all values for a directive, one per line
values() { awk -v k="$1" '{sub(/#.*/,"")} $1==k { for (i=2;i<=NF;i++) print $i }' "$SCOPE"; }
first()  { values "$1" | head -n1; }

to_epoch() {
  date -d "$1" +%s 2>/dev/null && return 0
  # BSD/macOS: try the common ISO forms
  date -j -f "%Y-%m-%dT%H:%M:%S%z" "$(printf '%s' "$1" | sed -E 's/([+-][0-9]{2}):([0-9]{2})$/\1\2/')" +%s 2>/dev/null && return 0
  return 1
}

validate() {
  local auth start end now s e
  auth="$(awk '{sub(/#.*/,"")} $1=="authorization" { $1=""; sub(/^ +/,""); print; exit }' "$SCOPE")"
  [ -n "$auth" ] || die "missing 'authorization' line - no written permission recorded, refusing to test"
  [ -n "$(first allow)" ] || die "no 'allow' entries - nothing is in scope"
  read -r start end <<<"$(values window | tr '\n' ' ')"
  if [ -n "${start:-}" ]; then
    [ -n "${end:-}" ] || die "'window' needs a start and an end"
    s="$(to_epoch "$start")" || die "cannot parse window start '$start' (failing closed)"
    e="$(to_epoch "$end")"   || die "cannot parse window end '$end' (failing closed)"
    now="$(date +%s)"
    [ "$now" -ge "$s" ] || die "test window has not started (starts $start)"
    [ "$now" -le "$e" ] || die "test window has ended (ended $end)"
  fi
  return 0
}

host_of() {
  local t="$1"
  t="${t#*://}"; t="${t%%/*}"; t="${t%%\?*}"; t="${t%%#*}"; t="${t##*@}"
  case "$t" in \[*\]*) t="${t%%]*}"; t="${t#[}";; *) t="${t%%:*}";; esac
  printf '%s' "$t" | tr 'A-Z' 'a-z' | sed 's/\.$//'
}

# matches HOST PATTERN
matches() {
  local h="$1" p
  p="$(printf '%s' "$2" | tr 'A-Z' 'a-z')"
  case "$p" in
    \*.*) case "$h" in *."${p#\*.}") return 0 ;; esac; return 1 ;;
    *)    [ "$h" = "$p" ] ;;
  esac
}

in_scope() {
  local h="$1" p
  [ -n "$h" ] || return 1
  while IFS= read -r p; do matches "$h" "$p" && return 1; done < <(values deny)
  while IFS= read -r p; do matches "$h" "$p" && return 0; done < <(values allow)
  return 1
}

cmd="${1:-show}"; shift || true
case "$cmd" in
  show)
    validate
    echo "authorization: $(awk '{sub(/#.*/,"")} $1=="authorization" { $1=""; sub(/^ +/,""); print; exit }' "$SCOPE")"
    echo "owner:         $(first owner)"
    echo "env:           $(first env)"
    echo "window:        $(values window | tr '\n' ' ')"
    echo "rate:          $(first rate) req/s (default 2)"
    echo "allow:         $(values allow | tr '\n' ' ')"
    echo "deny:          $(values deny | tr '\n' ' ')"
    echo "forbid:        $(values forbid | tr '\n' ' ')"
    echo "accounts:      $(values accounts | tr '\n' ' ')"
    ;;
  check)
    validate
    [ $# -gt 0 ] || die "usage: scope.sh check URL|HOST..."
    rc=0
    for t in "$@"; do
      h="$(host_of "$t")"
      if in_scope "$h"; then printf 'IN\t%s\n' "$t"; else printf 'OUT\t%s\n' "$t"; rc=1; fi
    done
    exit "$rc"
    ;;
  rate)    validate; r="$(first rate)"; echo "${r:-2}" ;;
  env)     validate; first env ;;
  forbids)
    validate
    [ $# -eq 1 ] || die "usage: scope.sh forbids TEST"
    values forbid | grep -qix -- "$1"
    ;;
  -h|--help) sed -n '2,30p' "$0" ;;
  *) die "unknown command '$cmd' (show|check|rate|env|forbids)" ;;
esac
