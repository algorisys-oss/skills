---
name: mobile-sec
description: Find and (on request) fix security risks in mobile app source - Android (Kotlin/Java, AndroidManifest, network security config, Gradle), iOS (Swift/ObjC, Info.plist, entitlements), React Native, Flutter, and the Firebase/Supabase rules they talk to. Covers the OWASP Mobile Top 10 2024 (M1-M10) mapped to MASVS 2.1 - hard-coded secrets, client-side authorization, biometric checks not bound to a key, WebView JS bridges and file access, deep links, cleartext traffic and disabled TLS validation, tokens in SharedPreferences/UserDefaults/AsyncStorage, weak crypto, missing obfuscation and Play Integrity/App Attest, open Firebase rules - plus RBI digital payment security controls and NPCI UPI expectations for Indian payment apps. Use when the user asks to "run mobile-sec", "mobile app security review", "MASVS check", "Android/iOS/React Native/Flutter security", "is our app secure", or invokes /mobile-sec.
user-invocable: true
---

# mobile-sec

Review a mobile app's source for the risks that matter on a device the attacker controls. Explain each
one in context and fix it when asked.

## The one idea to keep

**The installed app belongs to the attacker.** Every string can be read, every check can be patched,
and every request can be forged. So the review has two halves:
1. **What the app exposes on the device**: stored data, network, WebViews, deep links, exported
   components, logs.
2. **What the backend wrongly trusts the app for**: authorization, KYC status, prices, limits, "the
   biometric passed".

The second half is where the critical findings usually are, and the fix is on the server.

## Default behavior

- **Report, do not auto-modify.** Fix only on `--fix` or an explicit request.
- **Default scope is the whole repository.** A path or flag narrows it.
- **Source review only.** It does not decompile, instrument or run the app. Dynamic testing (MobSF,
  Frida, a proxy) runs against real backends and needs `vapt`-style written authorization; see
  `references/platforms.md`.

## Invocation

```
/mobile-sec                          Whole repo
/mobile-sec <path>                   Narrow to a directory or file
/mobile-sec --diff | --staged        Changed or staged files only
/mobile-sec --android | --ios | --rn | --flutter   One platform only
/mobile-sec --fix [scope]            Review, then apply fixes
```

## Workflow

### 1. Detect platforms
Look for these:
- **Android:** `AndroidManifest.xml`, `build.gradle(.kts)`, `*.kt`/`*.java`
- **iOS:** `*.xcodeproj`, `Info.plist`, `Podfile`, `*.swift`
- **React Native:** `react-native` or `expo` in `package.json`
- **Flutter:** `pubspec.yaml`
- **Backends the app calls directly:** `firestore.rules`, `database.rules.json`,
  `google-services.json`, a Supabase client

React Native and Flutter apps also contain native `android/` and `ios/` folders. Review those too.

### 2. Run the pre-filter
```sh
scripts/scan.sh [PATH]     # or --diff / --staged
```
Output is `RULE \t file:line \t text`. Rule ids start with the Mobile Top 10 2024 id
(`M5-SSL-ERROR-IGNORED`, `M9-SECRET-IN-ASYNCSTORAGE`). The scanner is **high-recall,
low-precision**. Rules ending in `-CHECK` or `-INVENTORY` mark places to read. It cannot see whether
the server enforces what the app checks; that comes from step 3.

If MobSF is available, its static scan of a built APK or IPA adds binary-level checks (signing,
manifest of the built artifact, native libraries). Say whether it ran.

### 3. Triage in context
Read `references/masvs.md` (risk-by-risk checks, the severity guide and the India fintech context) and
`references/platforms.md` (what to read per platform, safe defaults, known false positives).

Questions that settle most hits:
- **Is it in a release build?** Debug-only code (`debug` build type, `#if DEBUG`, `__DEV__`,
  `<debug-overrides>`) is low unless it ships.
- **What does the stored or logged value unlock?** A session token, PIN or OTP is high. A theme
  preference is nothing.
- **Is this client check enforced again on the server?** Find the API call and read the endpoint, or
  hand it to `owasp` with the endpoint named. An unenforced check is critical.
- **What content does this WebView or deep link accept?** Only your own HTTPS origin, or anything?

### 4. Report
Lead with one line: counts by severity, platforms covered, and the worst server-trust issue if there
is one. Per finding:
- severity, Mobile Top 10 id and MASVS control
- `file:line`
- what an attacker with the device, or a malicious app on the device, does
- the fix

End with a coverage note: platforms reviewed, whether a built artifact was scanned, whether the backend
side of client checks was verified, and what needs dynamic confirmation.

For `sec-sweep`, write rows with `SKILL = mobile-sec` and the scanner rule as `RULE_ID`. Backend gaps
found through the app go to `owasp` as owner.

### 5. Fix (only on `--fix`)
Fix in this order:
1. **Rotate and remove** shipped secrets. The app version in users' hands still has them, so rotation
   is the fix.
2. **Restore TLS validation**, remove cleartext, and add pinning with a backup pin.
3. **Move secrets to Keystore/Keychain-backed storage.**
4. **Bind biometrics to a key.**
5. **Lock down WebViews and deep links.**
6. **Release-build hygiene:** `debuggable`, minify, log stripping, `allowBackup`.

**Confirm before:**
- adding or changing certificate pins. A wrong pin locks every user out until an app update.
- changing storage formats. Existing installs need a migration path.

Server-side fixes for client-trusted decisions belong to `owasp` and the backend code.

## Boundaries

- Source-level review. Binary protections (obfuscation, integrity checks, RASP) are judged on whether
  they exist and how they are verified, not by trying to bypass them.
- Backend authorization, injection and API flaws belong to `owasp`; PII masking to `pii-guard`;
  RBI, NPCI, DPDP and Play/App Store policy mapping to `regtech`.
- Dynamic testing follows every `vapt` rule: written authorization, test devices and accounts, no
  production data.

## Resources

- `references/masvs.md`: Mobile Top 10 2024 ↔ MASVS 2.1, severity guide, per-risk checks and fixes,
  RBI and NPCI context.
- `references/platforms.md`: Android, iOS, React Native, Flutter, Firebase/Supabase; safe defaults
  and false positives; dynamic testing.
- `scripts/scan.sh`: heuristic pre-filter (bash + grep; uses ripgrep when present).
- Sibling skills: `owasp`, `pii-guard`, `regtech`, `vapt`, `sec-sweep`.
