#!/usr/bin/env bash
#
# scan-modes.sh - check that every skill's scripts/scan.sh finds changed files in
# --diff and --staged mode.
#
# For each scanner it builds a throwaway git repo: main, then dev adding dev_only/,
# then feat/x adding untracked backend/. backend/ and dev_only/ hold the same fixture.
# The scanner passes when:
#   - path mode finds something in backend/ (otherwise the fixture doesn't exercise it)
#   - --diff, run from backend/ and from the repo root, finds backend/ files and
#     nothing in dev_only/ (dev is the base, not main)
#   - --staged, run from backend/, reports every hit with its backend/ path
#
# The fixture is written to a temp directory at run time, so no vulnerable sample
# files live in this repo.
#
# Usage:
#   tests/scan-modes.sh              Test every */scripts/scan.sh
#   tests/scan-modes.sh owasp ...    Test the named skills only
#   SKILLS_DIR=/path tests/scan-modes.sh   Test scanners in another checkout
#
# Exit code: 0 if every scanner passes, 1 otherwise. Needs git and bash.

set -uo pipefail

SKILLS_DIR="${SKILLS_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

skills=()
if [ $# -gt 0 ]; then
  skills=("$@")
else
  for f in "$SKILLS_DIR"/*/scripts/scan.sh; do
    [ -f "$f" ] && skills+=("$(basename "$(dirname "$(dirname "$f")")")")
  done
fi
if [ ${#skills[@]} -eq 0 ]; then
  echo "no scanners found under $SKILLS_DIR" >&2
  exit 1
fi

# One file per language or config type the scanners read. Each line trips at least
# one pattern in at least one scanner.
FIX="$WORK/fixture"
mkdir -p "$FIX/.github/workflows" "$FIX/app/src/main"
cat > "$FIX/app.js" <<'JS'
const express = require('express'); const app = express();
app.get('/u', (req, res) => { eval(req.query.x); db.query("SELECT * FROM users WHERE id=" + req.params.id); res.send(req.query.name); });
console.log("user email", user.email, user.pan, user.aadhaar, password);
const amount = parseFloat(req.body.amount) * 0.18; balance = balance - amount; await transfer(amount);
const r = await fetch(url); axios.get(vendorUrl); for (let attempt = 0; attempt < 5; attempt++) { retry(); }
const resp = await openai.chat.completions.create({ messages: [{ role: "system", content: "You are" + req.body.prompt }] });
eval(resp.choices[0].message.content);
JS
cat > "$FIX/.github/workflows/ci.yml" <<'YML'
on: pull_request_target
jobs:
  b:
    runs-on: ubuntu-latest
    permissions: write-all
    steps:
      - uses: actions/checkout@main
        with: { ref: "${{ github.event.pull_request.head.sha }}" }
      - run: echo "${{ github.event.pull_request.title }}"
YML
cat > "$FIX/app/src/main/AndroidManifest.xml" <<'XML'
<manifest><application android:debuggable="true" android:allowBackup="true" android:usesCleartextTraffic="true">
<activity android:name=".Main" android:exported="true"/></application></manifest>
XML
printf 'fn a(v: Option<u8>) -> u8 { v.unwrap() }\n' > "$FIX/lib.rs"
printf 'package a\n\nfunc f() { _ = save(); panic("x") }\n' > "$FIX/a.go"

count() { grep -c -- "$1" <<<"$2"; }

fail=0
for s in "${skills[@]}"; do
  scan="$SKILLS_DIR/$s/scripts/scan.sh"
  if [ ! -x "$scan" ]; then
    printf '%-14s FAIL  %s is missing or not executable\n' "$s" "$scan"
    fail=1
    continue
  fi

  repo="$WORK/repo-$s"
  mkdir -p "$repo"
  (
    cd "$repo" || exit 1
    git init -q -b main
    git config user.email test@example.invalid
    git config user.name test
    echo x > README
    git add -A && git commit -qm init
    git switch -q -c dev
    mkdir dev_only && cp -R "$FIX"/. dev_only/
    git add -A && git commit -qm dev
    git switch -q -c feat/x
    mkdir backend && cp -R "$FIX"/. backend/
  ) || { printf '%-14s FAIL  could not build the test repo\n' "$s"; fail=1; continue; }

  path_out="$(cd "$repo" && "$scan" backend 2>/dev/null)"
  sub_out="$(cd "$repo/backend" && "$scan" --diff 2>/dev/null)"
  root_out="$(cd "$repo" && "$scan" --diff 2>/dev/null)"
  (cd "$repo" && git add -A)
  st_out="$(cd "$repo/backend" && "$scan" --staged 2>/dev/null)"

  p=$(count . "$path_out")
  sn=$(count backend/ "$sub_out");  sd=$(count dev_only/ "$sub_out")
  rn=$(count backend/ "$root_out"); rd=$(count dev_only/ "$root_out")
  tn=$(count backend/ "$st_out");   ta=$(count . "$st_out")

  why=()
  [ "$p" -gt 0 ]  || why+=("fixture gives no hits in path mode")
  [ "$sn" -gt 0 ] || why+=("--diff from a subdirectory missed the new files")
  [ "$rn" -gt 0 ] || why+=("--diff from the root missed the new files")
  [ "$sd" -eq 0 ] && [ "$rd" -eq 0 ] || why+=("--diff scanned files already on dev")
  [ "$tn" -gt 0 ] || why+=("--staged from a subdirectory missed the new files")
  [ "$tn" -eq "$ta" ] || why+=("--staged printed hits without a file path")

  if [ ${#why[@]} -eq 0 ]; then
    printf '%-14s PASS  path=%s diff-subdir=%s diff-root=%s staged=%s\n' "$s" "$p" "$sn" "$rn" "$tn"
  else
    fail=1
    printf '%-14s FAIL  path=%s diff-subdir=%s(dev_only=%s) diff-root=%s(dev_only=%s) staged=%s/%s\n' \
      "$s" "$p" "$sn" "$sd" "$rn" "$rd" "$tn" "$ta"
    for w in "${why[@]}"; do printf '               - %s\n' "$w"; done
  fi
done

exit $fail
