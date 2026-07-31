#!/usr/bin/env bash
#
# sarif.sh - convert a sec-sweep findings.tsv into SARIF 2.1.0.
#
# SARIF is what makes findings machine-consumable: GitHub code scanning
# (`github/codeql-action/upload-sarif`), GitLab, Azure DevOps, and most IDE
# problem panes ingest it directly. This emitter is fully deterministic - no
# model involved - so the same findings.tsv always produces the same SARIF.
#
# Pure POSIX awk. No jq, no python, no network.
#
# Usage:
#   sarif.sh [FINDINGS_TSV] > findings.sarif
#   sarif.sh --include-refuted [FILE]   Keep refuted findings (as level "none")
#   sarif.sh --min high [FILE]          Only critical/high (critical|high|medium|low|info)
#
# Default input: security-sweep/findings.tsv
# Refuted findings are EXCLUDED by default - the whole point of the verify pass
# is that they do not reach CI.
#
# Severity mapping (GitHub reads properties."security-severity" as a CVSS-like number):
#   critical -> level error,   security-severity 9.0
#   high     -> level error,   security-severity 7.5
#   medium   -> level warning, security-severity 5.0
#   low      -> level note,    security-severity 3.0
#   info     -> level note,    security-severity 1.0

set -uo pipefail

FILE="security-sweep/findings.tsv"
INCLUDE_REFUTED=0
MIN="info"

while [ $# -gt 0 ]; do
  case "$1" in
    --include-refuted) INCLUDE_REFUTED=1 ;;
    --min) shift; MIN="${1:-info}" ;;
    -h|--help) sed -n '2,28p' "$0"; exit 0 ;;
    *) FILE="$1" ;;
  esac
  shift
done

[ "$FILE" = "-" ] || [ -f "$FILE" ] || { echo "sarif.sh: no such file: $FILE" >&2; exit 1; }
[ "$FILE" = "-" ] && FILE=/dev/stdin

awk -F'\t' -v include_refuted="$INCLUDE_REFUTED" -v min="$MIN" '
function jesc(s,   i, c, out, n) {
  out = ""; n = length(s)
  for (i = 1; i <= n; i++) {
    c = substr(s, i, 1)
    if      (c == "\\") out = out "\\\\"
    else if (c == "\"") out = out "\\\""
    else if (c == "\t") out = out "\\t"
    else if (c == "\r") out = out "\\r"
    else if (c == "\n") out = out "\\n"
    else if (c <  " ")  out = out " "
    else out = out c
  }
  return out
}
function lc(s) { return tolower(s) }
function rank(s) {
  s = lc(s)
  if (s == "critical") return 5
  if (s == "high")     return 4
  if (s == "medium")   return 3
  if (s == "low")      return 2
  return 1
}
function level(s) {
  s = lc(s)
  if (s == "critical" || s == "high") return "error"
  if (s == "medium") return "warning"
  return "note"
}
function secsev(s) {
  s = lc(s)
  if (s == "critical") return "9.0"
  if (s == "high")     return "7.5"
  if (s == "medium")   return "5.0"
  if (s == "low")      return "3.0"
  return "1.0"
}

BEGIN { minrank = rank(min); nres = 0; nrules = 0 }

# Skip comments, blank lines, an optional header row, and short rows.
/^#/    { next }
NF < 8  { next }
lc($1) == "severity" { next }

{
  sev = $1; conf = $2; skill = $3; rule = $4; cwe = $5
  file = $6; line = $7; fp = $8; verdict = lc($9)
  title = $10; desc = $11; fix = $12

  if (verdict == "refuted" && include_refuted == 0) { dropped++; next }
  if (rank(sev) < minrank) { belowmin++; next }

  if (!(rule in ruleidx)) {
    ruleidx[rule] = nrules
    rule_name[nrules]  = rule
    rule_title[nrules] = title
    rule_skill[nrules] = skill
    rule_cwe[nrules]   = cwe
    rule_sev[nrules]   = sev
    nrules++
  }

  r_rule[nres] = rule; r_idx[nres] = ruleidx[rule]
  r_sev[nres] = sev; r_conf[nres] = conf; r_skill[nres] = skill
  r_cwe[nres] = cwe; r_file[nres] = file; r_line[nres] = line
  r_fp[nres] = fp; r_verdict[nres] = verdict
  r_title[nres] = title; r_desc[nres] = desc; r_fix[nres] = fix
  nres++
}

END {
  print "{"
  print "  \"$schema\": \"https://json.schemastore.org/sarif-2.1.0.json\","
  print "  \"version\": \"2.1.0\","
  print "  \"runs\": ["
  print "    {"
  print "      \"tool\": {"
  print "        \"driver\": {"
  print "          \"name\": \"sec-sweep\","
  print "          \"informationUri\": \"https://github.com/algorisys-oss/skills/tree/main/sec-sweep\","
  print "          \"rules\": ["

  for (i = 0; i < nrules; i++) {
    printf "            {\n"
    printf "              \"id\": \"%s\",\n", jesc(rule_name[i])
    printf "              \"name\": \"%s\",\n", jesc(rule_name[i])
    printf "              \"shortDescription\": { \"text\": \"%s\" },\n", jesc(rule_title[i])
    printf "              \"defaultConfiguration\": { \"level\": \"%s\" },\n", level(rule_sev[i])
    printf "              \"properties\": {\n"
    printf "                \"security-severity\": \"%s\",\n", secsev(rule_sev[i])
    printf "                \"tags\": [\"security\", \"%s\"", jesc(rule_skill[i])
    if (rule_cwe[i] != "" && rule_cwe[i] != "-") printf ", \"external/cwe/%s\"", jesc(lc(rule_cwe[i]))
    printf "]\n"
    printf "              }\n"
    printf "            }%s\n", (i < nrules - 1 ? "," : "")
  }

  print "          ]"
  print "        }"
  print "      },"
  print "      \"results\": ["

  for (i = 0; i < nres; i++) {
    msg = r_title[i]
    if (r_desc[i] != "" && r_desc[i] != "-") msg = msg " - " r_desc[i]
    if (r_fix[i]  != "" && r_fix[i]  != "-") msg = msg " Fix: " r_fix[i]

    printf "        {\n"
    printf "          \"ruleId\": \"%s\",\n", jesc(r_rule[i])
    printf "          \"ruleIndex\": %d,\n", r_idx[i]
    printf "          \"level\": \"%s\",\n", (r_verdict[i] == "refuted" ? "none" : level(r_sev[i]))
    printf "          \"message\": { \"text\": \"%s\" },\n", jesc(msg)
    printf "          \"locations\": [\n"
    printf "            {\n"
    printf "              \"physicalLocation\": {\n"
    printf "                \"artifactLocation\": { \"uri\": \"%s\" }", jesc(r_file[i])
    if (r_line[i] + 0 > 0) {
      printf ",\n                \"region\": { \"startLine\": %d }\n", r_line[i] + 0
    } else {
      printf "\n"
    }
    printf "              }\n"
    printf "            }\n"
    printf "          ],\n"
    printf "          \"partialFingerprints\": { \"secSweep/v1\": \"%s\" },\n", jesc(r_fp[i])
    printf "          \"properties\": {\n"
    printf "            \"skill\": \"%s\",\n", jesc(r_skill[i])
    printf "            \"confidence\": \"%s\",\n", jesc(r_conf[i])
    printf "            \"verdict\": \"%s\",\n", jesc(r_verdict[i])
    printf "            \"security-severity\": \"%s\"\n", secsev(r_sev[i])
    printf "          }\n"
    printf "        }%s\n", (i < nres - 1 ? "," : "")
  }

  print "      ]"
  print "    }"
  print "  ]"
  print "}"

  if (dropped   > 0) printf "sarif.sh: excluded %d refuted finding(s)\n", dropped > "/dev/stderr"
  if (belowmin  > 0) printf "sarif.sh: excluded %d finding(s) below --min %s\n", belowmin, min > "/dev/stderr"
  printf "sarif.sh: emitted %d result(s) across %d rule(s)\n", nres, nrules > "/dev/stderr"
}
' "$FILE"
