#!/usr/bin/env bash
#
# fingerprint.sh - fill in the FINGERPRINT column of a sec-sweep findings.tsv.
#
# A fingerprint is a stable identity for a finding, so the same issue keeps the
# same id across re-scans even when lines move. It is derived from the rule id,
# the file path, and the NORMALISED TEXT of the referenced source line - never
# from the line number, and never from the LLM-authored title (which varies
# between runs and would break the baseline).
#
#   fingerprint = sha1( RULE_ID \x1f FILE \x1f normalise(source line) )  [first 16 hex]
#
# normalise() = strip leading/trailing whitespace, collapse internal whitespace
# runs to a single space. So reindenting or moving code keeps the fingerprint;
# changing the code itself (i.e. fixing it) does not.
#
# For design-level findings with no real line (LINE = 0 or the file is missing),
# it falls back to sha1( RULE_ID \x1f FILE \x1f TITLE ) and marks nothing special
# - such findings are inherently less stable, which is expected.
#
# Usage:
#   fingerprint.sh [FINDINGS_TSV]     Rewrite in place (default: security-sweep/findings.tsv)
#   fingerprint.sh -    < in > out    Read stdin, write stdout
#   fingerprint.sh --force [FILE]     Recompute every fingerprint, not just blank ones
#
# Rows whose FINGERPRINT is already set are left alone unless --force is given.
# Comment lines (starting with #) and blank lines pass through untouched.

set -uo pipefail

FILE="security-sweep/findings.tsv"
FORCE=0
STDIO=0

while [ $# -gt 0 ]; do
  case "$1" in
    --force) FORCE=1 ;;
    -)       STDIO=1 ;;
    -h|--help) sed -n '2,30p' "$0"; exit 0 ;;
    *)       FILE="$1" ;;
  esac
  shift
done

# Pick an available SHA-1 implementation.
if command -v sha1sum >/dev/null 2>&1; then
  sha1() { sha1sum | cut -c1-16; }
elif command -v shasum >/dev/null 2>&1; then
  sha1() { shasum -a 1 | cut -c1-16; }
elif command -v openssl >/dev/null 2>&1; then
  sha1() { openssl dgst -sha1 | awk '{print $NF}' | cut -c1-16; }
else
  echo "fingerprint.sh: need one of sha1sum, shasum, or openssl" >&2
  exit 2
fi

US=$'\x1f'   # unit separator - cannot appear in a TSV field

# normalise SOURCE_LINE -> trimmed, whitespace-collapsed
normalise() {
  printf '%s' "$1" | tr '\t' ' ' | sed -e 's/^ *//' -e 's/ *$//' -e 's/  */ /g'
}

emit() {
  # emit FILE LINE RULE_ID TITLE  -> fingerprint on stdout
  local f="$1" ln="$2" rule="$3" title="$4" src="" basis
  if [ -n "$ln" ] && [ "$ln" -gt 0 ] 2>/dev/null && [ -f "$f" ]; then
    src="$(sed -n "${ln}p" "$f" 2>/dev/null || true)"
  fi
  if [ -n "$src" ]; then
    basis="${rule}${US}${f}${US}$(normalise "$src")"
  else
    basis="${rule}${US}${f}${US}${title}"
  fi
  printf '%s' "$basis" | sha1
}

process() {
  local raw sev conf skill rule cwe file line fp verdict title desc fix
  while IFS= read -r raw || [ -n "$raw" ]; do
    # Pass comments and blank lines through verbatim.
    case "$raw" in
      '#'*|'') printf '%s\n' "$raw"; continue ;;
    esac
    IFS=$'\t' read -r sev conf skill rule cwe file line fp verdict title desc fix <<< "$raw"
    # A row without a file reference cannot be fingerprinted - pass it through.
    if [ -z "${file:-}" ]; then
      printf '%s\n' "$raw"; continue
    fi
    if [ "$FORCE" = "1" ] || [ -z "${fp:-}" ] || [ "${fp:-}" = "-" ]; then
      fp="$(emit "${file:-}" "${line:-0}" "${rule:-}" "${title:-}")"
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
      "$sev" "$conf" "$skill" "$rule" "$cwe" "$file" "$line" "$fp" \
      "${verdict:-unverified}" "$title" "$desc" "$fix"
  done
}

if [ "$STDIO" = "1" ]; then
  process
else
  [ -f "$FILE" ] || { echo "fingerprint.sh: no such file: $FILE" >&2; exit 1; }
  TMP="$(mktemp)"
  trap 'rm -f "$TMP"' EXIT
  process < "$FILE" > "$TMP"
  cat "$TMP" > "$FILE"
  echo "fingerprint.sh: updated $FILE" >&2
fi
