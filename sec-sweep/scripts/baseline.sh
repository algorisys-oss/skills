#!/usr/bin/env bash
#
# baseline.sh - triage a sec-sweep findings.tsv against an accepted baseline.
#
# Without a baseline, every re-scan re-reports the same known and accepted
# findings, and the genuinely new one gets lost in the noise. This script splits
# the current findings into three buckets by fingerprint:
#
#   NEW    - in findings, not in baseline   -> this is what a PR gate should fail on
#   KNOWN  - in both                        -> already accepted/deferred, report quietly
#   FIXED  - in baseline, not in findings   -> the signature is gone; candidate for pruning
#
# Baseline format (tab-separated, human-editable - add an accepted-risk line by hand):
#   FINGERPRINT \t SEVERITY \t FILE \t TITLE \t REASON
# Lines starting with # are comments and are preserved by --update.
#
# Usage:
#   baseline.sh [FINDINGS_TSV]                 Triage; prints STATUS-prefixed rows
#   baseline.sh --baseline FILE [FINDINGS]     Use a non-default baseline path
#   baseline.sh --only new|known|fixed [F]     Print just one bucket
#   baseline.sh --update [FINDINGS]            Accept current findings as the baseline
#   baseline.sh --quiet [FINDINGS]             Summary only (exit 1 if any NEW)
#
# Defaults: findings  security-sweep/findings.tsv
#           baseline  security-sweep/.sec-baseline.tsv
#
# Exit code: 1 if there is at least one NEW finding, else 0. Usable as a CI gate.

set -uo pipefail

FINDINGS="security-sweep/findings.tsv"
BASELINE="security-sweep/.sec-baseline.tsv"
ONLY=""
UPDATE=0
QUIET=0

while [ $# -gt 0 ]; do
  case "$1" in
    --baseline) shift; BASELINE="${1:-}" ;;
    --only)     shift; ONLY="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')" ;;
    --update)   UPDATE=1 ;;
    --quiet)    QUIET=1 ;;
    -h|--help)  sed -n '2,30p' "$0"; exit 0 ;;
    *)          FINDINGS="$1" ;;
  esac
  shift
done

[ -f "$FINDINGS" ] || { echo "baseline.sh: no such findings file: $FINDINGS" >&2; exit 2; }
[ -f "$BASELINE" ] || : > "$BASELINE"

# Feed both files to awk as ONE stream split by an explicit marker. The usual
# `NR==FNR` two-file idiom silently breaks when the first file is empty (awk
# then reads the second file with NR==FNR still true, so a fresh run would treat
# the current findings as their own baseline and report everything as "known").
SPLIT='###sec-sweep-split###'
joined() { printf '%s\n' "$SPLIT"; cat "$BASELINE"; printf '%s\n' "$SPLIT"; cat "$FINDINGS"; }

# ---------------------------------------------------------------------------
# --update: rewrite the baseline from the current findings, preserving any
# REASON text already recorded for a fingerprint (so accepted-risk notes and
# hand-written comments survive).
# ---------------------------------------------------------------------------
if [ "$UPDATE" = "1" ]; then
  TMP="$(mktemp)"
  trap 'rm -f "$TMP"' EXIT
  {
    echo "# sec-sweep baseline - accepted/known findings, keyed by fingerprint."
    echo "# FINGERPRINT<TAB>SEVERITY<TAB>FILE<TAB>TITLE<TAB>REASON"
    echo "# Edit REASON by hand to record why a finding is accepted. Regenerate with:"
    echo "#   scripts/baseline.sh --update"
    joined | awk -F'\t' -v mark="$SPLIT" '
      $0 == mark { phase++; next }
      /^#/ { next }
      phase == 1 { if (NF >= 1 && $1 != "") reason[$1] = $5; next }
      NF < 8 { next }
      tolower($1) == "severity" { next }
      tolower($9) == "refuted" { next }
      !seen[$8]++ {
        r = ($8 in reason) ? reason[$8] : ""
        printf "%s\t%s\t%s\t%s\t%s\n", $8, $1, $6, $10, r
      }
    '
  } > "$TMP"
  cat "$TMP" > "$BASELINE"
  n=$(grep -cv '^#' "$BASELINE" 2>/dev/null) || n=0
  echo "baseline.sh: baseline updated -> $BASELINE (${n:-0} finding(s) accepted)" >&2
  exit 0
fi

# ---------------------------------------------------------------------------
# Triage
# ---------------------------------------------------------------------------
joined | awk -F'\t' -v only="$ONLY" -v quiet="$QUIET" -v mark="$SPLIT" '
  $0 == mark { phase++; next }
  # Phase 1: the baseline, keyed by fingerprint.
  phase == 1 {
    if ($0 !~ /^#/ && NF >= 1 && $1 != "") { base[$1] = $0; baseline_n++ }
    next
  }
  # Phase 2: current findings.
  /^#/ { next }
  NF < 8 { next }
  tolower($1) == "severity" { next }
  {
    fp = $8
    seen[fp] = 1
    if (tolower($9) == "refuted") { refuted++; next }
    if (fp in base) {
      known++
      if (quiet == 0 && (only == "" || only == "known")) print "KNOWN\t" $0
    } else {
      new++
      if (quiet == 0 && (only == "" || only == "new")) print "NEW\t" $0
    }
  }
  END {
    for (fp in base) {
      if (!(fp in seen)) {
        fixed++
        if (quiet == 0 && (only == "" || only == "fixed")) print "FIXED\t" base[fp]
      }
    }
    printf "baseline.sh: %d new, %d known, %d fixed, %d refuted (baseline had %d)\n", \
      new + 0, known + 0, fixed + 0, refuted + 0, baseline_n + 0 > "/dev/stderr"
    exit (new + 0 > 0 ? 1 : 0)
  }
'
