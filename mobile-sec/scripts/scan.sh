#!/usr/bin/env bash
#
# scan.sh - heuristic candidate finder for mobile app risks (OWASP Mobile Top 10 2024, MASVS 2.1)
#           in Android (Kotlin/Java, manifest, network security config, Gradle), iOS (Swift/ObjC,
#           Info.plist, entitlements), React Native, Flutter and Firebase security rules.
#
# HIGH-RECALL, LOW-PRECISION. Rule ids start with the Mobile Top 10 2024 id (M1..M10).
# Rules ending in -CHECK need context. Triage every hit with references/masvs.md and
# references/platforms.md. This reads source only; it does not
# decompile, instrument or run the app.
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

MANIFEST=('AndroidManifest.xml')
NSC=('network_security_config.xml' '*/res/xml/*.xml')
JVM=('*.java' '*.kt')
GRADLE=('build.gradle' 'build.gradle.kts' 'gradle.properties')
APPLE=('*.swift' '*.m' '*.mm')
PLIST=('Info.plist' '*.plist' '*.entitlements')
JS=('*.js' '*.jsx' '*.ts' '*.tsx')
DART=('*.dart')
FBRULES=('firestore.rules' 'storage.rules' 'database.rules.json' '*.rules')
NATIVE=("${JVM[@]}" "${APPLE[@]}" "${DART[@]}")
ALL=("${NATIVE[@]}" "${JS[@]}")
SENS='(token|password|passwd|\bpin\b|mpin|\botp\b|secret|session_?token|session_?id\b|jwt|cvv|card_?number|aadhaar|pan_?number)'

# ---------------------------------------------------------------- M8 security misconfiguration
search 'android:debuggable\s*=\s*"true"' M8-ANDROID-DEBUGGABLE "${MANIFEST[@]}"
search '(isDebuggable\s*=\s*true|debuggable\s*(=\s*)?true)' M8-ANDROID-DEBUGGABLE "${GRADLE[@]}"
search 'android:exported\s*=\s*"true"' M8-EXPORTED-COMPONENT-CHECK "${MANIFEST[@]}"
search 'setWebContentsDebuggingEnabled\s*\(\s*true' M8-WEBVIEW-DEBUGGING "${JVM[@]}"
search '(minSdk(Version)?\s*(=\s*)?|minSdkVersion\s+)(1[0-9]|2[0-3])\b' M8-OLD-MIN-SDK-CHECK "${GRADLE[@]}" "${MANIFEST[@]}"
search '(FLAG_MUTABLE|PendingIntent\.get(Activity|Service|Broadcast)\s*\([^)]*,\s*0\s*\))' M8-MUTABLE-PENDING-INTENT-CHECK "${JVM[@]}"
search '<key>get-task-allow</key>' M8-IOS-DEBUG-ENTITLEMENT-CHECK "${PLIST[@]}"
search '\bUIWebView\b' M8-UIWEBVIEW-DEPRECATED "${APPLE[@]}"
search 'allow\s+[a-z, ]+(:\s*if\s+true\s*)?;' M8-FIREBASE-OPEN-RULES "${FBRULES[@]}"
search '"\.(read|write)"\s*:\s*(true|"true")' M8-FIREBASE-OPEN-RULES "${FBRULES[@]}"
search 'request\.time\s*<\s*timestamp\.date' M8-FIREBASE-TEST-MODE-RULES "${FBRULES[@]}"

# ---------------------------------------------------------------- M5 insecure communication
search 'android:usesCleartextTraffic\s*=\s*"true"' M5-CLEARTEXT-TRAFFIC "${MANIFEST[@]}"
search 'cleartextTrafficPermitted\s*=\s*"true"' M5-CLEARTEXT-TRAFFIC "${NSC[@]}"
search '<certificates\s+src\s*=\s*"user"' M5-TRUSTS-USER-CA-CHECK "${NSC[@]}"
search 'overridePins\s*=\s*"true"' M5-PIN-OVERRIDE-CHECK "${NSC[@]}"
search '\.proceed\s*\(\s*\)' M5-SSL-ERROR-IGNORED "${JVM[@]}"
search '(X509TrustManager|TrustAllCerts|trustAllCerts|InsecureTrustManager)' M5-CUSTOM-TRUST-MANAGER-CHECK "${JVM[@]}"
search '(ALLOW_ALL_HOSTNAME_VERIFIER|AllowAllHostnameVerifier|NoopHostnameVerifier|hostnameVerifier\s*\{\s*_\s*,\s*_\s*->\s*true|verify\s*\([^)]*\)\s*(:\s*Boolean\s*)?(=\s*true|\{\s*return\s+true))' M5-HOSTNAME-VERIFIER-ALLOWS-ALL "${JVM[@]}"
search '(NSAllowsArbitraryLoads|NSAllowsArbitraryLoadsInWebContent|NSExceptionAllowsInsecureHTTPLoads|NSExceptionMinimumTLSVersion)' M5-ATS-EXCEPTION-CHECK "${PLIST[@]}"
search '(completionHandler\s*\(\s*\.useCredential\s*,\s*URLCredential\s*\(\s*trust:|allowsAnyHTTPSCertificate|setAllowsAnyHTTPSCertificate)' M5-TRUST-ALL-CHECK "${APPLE[@]}"
search 'badCertificateCallback\s*=.*=>\s*true' M5-TRUST-ALL-CHECK "${DART[@]}"
search -x 'localhost|127\.0\.0\.1|10\.0\.2\.2|0\.0\.0\.0|w3\.org|xmlns|schemas\.|apple\.com/DTDs|example\.(com|org|net)|\.local[:/"'"'"'`]' '["'"'"'`]http://[^"'"'"'`]+["'"'"'`]' M5-HTTP-URL-CHECK "${ALL[@]}"

# ---------------------------------------------------------------- M9 insecure data storage
search 'android:allowBackup\s*=\s*"true"' M9-ANDROID-ALLOW-BACKUP-CHECK "${MANIFEST[@]}"
search 'android:requestLegacyExternalStorage\s*=\s*"true"' M9-LEGACY-EXTERNAL-STORAGE "${MANIFEST[@]}"
search '(MODE_WORLD_READABLE|MODE_WORLD_WRITEABLE)' M9-WORLD-READABLE-FILE "${JVM[@]}"
search -i 'putString\s*\(\s*["'"'"'][^"'"'"']*'"$SENS" M9-SECRET-IN-PREFERENCES "${JVM[@]}"
search '(getExternalStorage\w*|getExternalFilesDir|getExternalCacheDir|Environment\.getExternalStorage)' M9-EXTERNAL-STORAGE-CHECK "${JVM[@]}"
search -i 'UserDefaults.*(set|forKey).*'"$SENS" M9-SECRET-IN-USERDEFAULTS "${APPLE[@]}"
search '(kSecAttrAccessibleAlways\b|kSecAttrAccessibleAlwaysThisDeviceOnly)' M9-KEYCHAIN-ACCESSIBLE-ALWAYS "${APPLE[@]}"
search 'UIPasteboard\.general' M9-PASTEBOARD-CHECK "${APPLE[@]}"
search -i 'AsyncStorage\.setItem\s*\(\s*["'"'"'`][^"'"'"'`]*'"$SENS" M9-SECRET-IN-ASYNCSTORAGE "${JS[@]}"
search 'new MMKV\s*\(\s*\)|createMMKV\s*\(\s*\)' M9-MMKV-UNENCRYPTED-CHECK "${JS[@]}"
search -i '(prefs|preferences|sharedPreferences)\.set(String)?\s*\(\s*["'"'"'][^"'"'"']*'"$SENS" M9-SECRET-IN-PREFERENCES "${DART[@]}"
search -x 'encryptionCipher' 'Hive\.openBox\s*(<[^>]*>)?\s*\(' M9-HIVE-UNENCRYPTED-CHECK "${DART[@]}"

# ---------------------------------------------------------------- M6 inadequate privacy controls
search -i '(Log\.[dviwe]|Timber\.[dviwe]|println|NSLog|os_log|print|debugPrint|console\.(log|info|debug|warn))\s*\(.*'"$SENS" M6-SENSITIVE-DATA-LOGGED "${ALL[@]}"
search '(FLAG_SECURE|isSecureTextEntry|secureTextEntry)' M6-SCREEN-PROTECTION-INVENTORY "${ALL[@]}"

# ---------------------------------------------------------------- M4 insufficient input/output validation
search '(setJavaScriptEnabled\s*\(\s*true|javaScriptEnabled\s*=\s*true|JavaScriptMode\.unrestricted)' M4-WEBVIEW-JS-CHECK "${JVM[@]}" "${DART[@]}"
search '(addJavascriptInterface\s*\(|addJavaScriptChannel|JavascriptChannel|WKScriptMessageHandler|add\s*\(\s*self\s*,\s*name:)' M4-WEBVIEW-JS-BRIDGE "${JVM[@]}" "${DART[@]}" "${APPLE[@]}"
search '(setAllowFileAccess(FromFileURLs)?\s*\(\s*true|setAllowUniversalAccessFromFileURLs\s*\(\s*true|allowFileAccess(FromFileURLs)?\s*=\s*true|allowUniversalAccessFromFileURLs\s*=\s*true|allowFileAccess(FromFileURLs)?=\{true\}|allowUniversalAccessFromFileURLs=\{true\}|allowingReadAccessTo)' M4-WEBVIEW-FILE-ACCESS "${JVM[@]}" "${JS[@]}" "${APPLE[@]}"
search 'originWhitelist=\{\s*\[\s*["'"'"']\*["'"'"']\s*\]\s*\}' M4-WEBVIEW-ANY-ORIGIN "${JS[@]}"
search '(onMessage=\{|injectedJavaScript\w*=)' M4-WEBVIEW-BRIDGE-CHECK "${JS[@]}"
search 'android:scheme\s*=\s*"([^h"][^"]*|h[^t"][^"]*|ht[^t"][^"]*|htt[^p"][^"]*|http[^s"][^"]*|https[^"]+)"' M4-CUSTOM-SCHEME-DEEPLINK-CHECK "${MANIFEST[@]}"
search 'CFBundleURLSchemes' M4-CUSTOM-SCHEME-DEEPLINK-CHECK "${PLIST[@]}"
search '(Linking\.(addEventListener|getInitialURL)|useURL\s*\(|onOpenURL|application\s*\(\s*_?\s*\w*\s*,?\s*open\s+url|getInitialLink|uriLinkStream|appLinks\.)' M4-DEEPLINK-HANDLER-CHECK "${ALL[@]}"
search '(Intent\.parseUri|getParcelableExtra\s*(<Intent>)?\s*\(|startActivity\s*\(\s*intent\.getParcelableExtra)' M4-INTENT-REDIRECTION-CHECK "${JVM[@]}"
search '(rawQuery|execSQL)\s*\([^)]*(\+|\$\{|\$[a-zA-Z])' M4-SQL-INJECTION "${JVM[@]}"
search '(rawQuery|rawInsert|rawUpdate|rawDelete|execute)\s*\(\s*["'"'"'][^"'"'"']*\$' M4-SQL-INJECTION "${DART[@]}"

# ---------------------------------------------------------------- M10 insufficient cryptography
search 'Cipher\.getInstance\s*\(\s*"(DES|DESede|RC4|ARC4|Blowfish|AES"|AES/ECB|RSA"|RSA/ECB/PKCS1Padding)' M10-WEAK-CIPHER "${JVM[@]}"
search 'MessageDigest\.getInstance\s*\(\s*"(MD5|SHA-?1)"' M10-WEAK-HASH-CHECK "${JVM[@]}"
search '(kCCAlgorithmDES|kCCAlgorithm3DES|kCCAlgorithmRC4|kCCOptionECBMode|CC_MD5|CC_SHA1|Insecure\.MD5|Insecure\.SHA1)' M10-WEAK-CIPHER "${APPLE[@]}"
search '(SecretKeySpec\s*\(\s*"|SecretKeySpec\s*\(\s*\w+\.toByteArray\(\)|IvParameterSpec\s*\(\s*("|byteArrayOf|new byte\s*\[\s*\]\s*\{|ByteArray\s*\(\s*16\s*\)))' M10-HARDCODED-KEY-OR-IV "${JVM[@]}"
search '(\.setSeed\s*\(|SecureRandom\s*\(\s*[^)[:space:]]+\s*\))' M10-SEEDED-RANDOM "${JVM[@]}"
search '(java\.util\.Random|kotlin\.random\.Random|Math\.random\(\)|arc4random\b|Random\(\)\.next)' M10-INSECURE-RANDOM-CHECK "${NATIVE[@]}"

# ---------------------------------------------------------------- M3 insecure authentication/authorization
search '\.authenticate\s*\(\s*\w*[pP]romptInfo\s*\)' M3-BIOMETRIC-WITHOUT-CRYPTO "${JVM[@]}"
search 'evaluatePolicy\s*\(' M3-LOCALAUTH-EVENT-ONLY-CHECK "${APPLE[@]}"
search '(local_auth|LocalAuthentication\(\)\.authenticate|authenticateWithBiometrics|react-native-biometrics|expo-local-authentication|authenticateAsync)' M3-BIOMETRIC-EVENT-ONLY-CHECK "${DART[@]}" "${JS[@]}"
search -i '(isAdmin|is_admin|isPremium|is_premium|user\.role|userRole|user_role|isVerified|is_verified|kycStatus|kyc_status|kycVerified)\s*(==|===|!=|!==)\s*' M3-CLIENT-SIDE-AUTHZ-CHECK "${ALL[@]}"

# ---------------------------------------------------------------- M7 insufficient binary protections
search '(isMinifyEnabled\s*=\s*false|minifyEnabled\s+false|minifyEnabled\s*=\s*false)' M7-NO-SHRINK-OBFUSCATION-CHECK "${GRADLE[@]}"
search '(SafetyNet|safetynet)' M7-SAFETYNET-DEPRECATED "${JVM[@]}" "${GRADLE[@]}" "${JS[@]}" "${DART[@]}"
search '(IntegrityManager|StandardIntegrityManager|PlayIntegrity|DCAppAttestService|DCDevice|app_attest|play_integrity|jailbreak|JailMonkey|RootBeer|isRooted|freerasp|talsec)' M7-INTEGRITY-CONTROL-INVENTORY "${ALL[@]}" "${GRADLE[@]}"

# ---------------------------------------------------------------- M1 improper credential usage
search '(sk_live_[A-Za-z0-9]{8,}|sk_test_[A-Za-z0-9]{8,}|AKIA[0-9A-Z]{16}|-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----(\\n|\s)*[A-Za-z0-9+/=]{40}|xox[baprs]-[A-Za-z0-9-]{10,}|ghp_[A-Za-z0-9]{20,}|AIzaSy[A-Za-z0-9_-]{33}.*(secret|server))' M1-HARDCODED-SECRET "${ALL[@]}" "${PLIST[@]}" "${GRADLE[@]}" '*.xml' '*.json'
search -i '(client_?secret|api_?secret|private_?key|secret_?key)\s*[:=]\s*["'"'"'][^"'"'"']{8,}["'"'"']' M1-HARDCODED-SECRET "${ALL[@]}"
search '(Config\.[A-Z0-9_]*(SECRET|PRIVATE|PASSWORD)|String\.fromEnvironment\s*\(\s*["'"'"'][A-Z0-9_]*(SECRET|PRIVATE|PASSWORD)|BuildConfig\.[A-Z0-9_]*(SECRET|PRIVATE|PASSWORD)|buildConfigField\s*\(?\s*"String"\s*,\s*"[A-Z0-9_]*(SECRET|PRIVATE|PASSWORD))' M1-SECRET-IN-BUNDLE "${ALL[@]}" "${GRADLE[@]}"

exit 0
