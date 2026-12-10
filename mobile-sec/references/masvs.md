# OWASP Mobile Top 10 (2024) and MASVS 2.1: what to check and how bad it is

- **Mobile Top 10 2024** names the risks. Scanner rule ids start with these (M1–M10).
- **MASVS v2.1** is the control standard: 8 groups, 24 controls. Cite it in fixes.
- **MASTG** (Mobile Application Security Testing Guide) is the test procedure for each control.

| Mobile Top 10 2024 | MASVS group | Scanner rules |
|--------------------|-------------|---------------|
| M1 Improper Credential Usage | MASVS-AUTH, MASVS-STORAGE | `M1-*` |
| M2 Inadequate Supply Chain Security | MASVS-CODE | Reading + SCA (see below) |
| M3 Insecure Authentication/Authorization | MASVS-AUTH | `M3-*` |
| M4 Insufficient Input/Output Validation | MASVS-PLATFORM, MASVS-CODE | `M4-*` |
| M5 Insecure Communication | MASVS-NETWORK | `M5-*` |
| M6 Inadequate Privacy Controls | MASVS-PRIVACY, MASVS-PLATFORM | `M6-*` |
| M7 Insufficient Binary Protections | MASVS-RESILIENCE | `M7-*` |
| M8 Security Misconfiguration | MASVS-PLATFORM, MASVS-CODE | `M8-*` |
| M9 Insecure Data Storage | MASVS-STORAGE | `M9-*` |
| M10 Insufficient Cryptography | MASVS-CRYPTO | `M10-*` |

## The ground rule for mobile

**The app and everything in it belongs to the attacker.** A user, or malware on a rooted device, can:
- read every string in the binary
- change any check
- hook any function (Frida)
- replay or forge any request

So:
- **No secret in the app is secret.** Keys for your own backend, third-party secret keys and signing
  keys do not belong in the app at all.
- **No decision in the app is a control.** Authorization, KYC status, limits, prices and "is premium"
  must be enforced by the server. A client check is UX.
- Binary protections (M7) **raise the cost** of attacks. They never replace server-side controls.
  Rate them on that basis.

## Severity guide

| Finding | Typical severity |
|---------|------------------|
| Third-party **secret** key or private key in the app (`M1-HARDCODED-SECRET`, `M1-SECRET-IN-BUNDLE`) | Critical (rotate it) |
| Server trusts a client-side role, KYC or price decision (`M3-CLIENT-SIDE-AUTHZ-CHECK` confirmed on the API) | Critical |
| TLS validation disabled (`M5-SSL-ERROR-IGNORED`, `-TRUST-ALL-CHECK`, `-HOSTNAME-VERIFIER-ALLOWS-ALL`) | Critical in release builds |
| Open Firebase rules (`M8-FIREBASE-OPEN-RULES`) | Critical: the database is public |
| WebView JS bridge exposed to remote or third-party content (`M4-WEBVIEW-JS-BRIDGE`) | High → Critical |
| Tokens, PIN or OTP in plain preferences or AsyncStorage (`M9-SECRET-IN-*`) | High |
| Cleartext traffic allowed (`M5-CLEARTEXT-TRAFFIC`, ATS exceptions) | High if any API uses it; Medium otherwise |
| `debuggable` release, exported components without permission | High |
| Biometric unlock not bound to a key (`M3-BIOMETRIC-WITHOUT-CRYPTO`) | High for payment or login unlock |
| Sensitive data in logs (`M6-SENSITIVE-DATA-LOGGED`) | Medium (High for PIN, OTP or card data) |
| `allowBackup`, external storage, pasteboard | Medium |
| Weak cipher or hash, hard-coded key or IV, seeded random | Medium → High depending on what it protects |
| No obfuscation or integrity checks in a payment app | Medium (the RBI expectation; see below) |
| Custom-scheme deep links | Medium (High if they trigger actions without confirmation) |

## M1 Improper Credential Usage
Hard-coded API secrets; `BuildConfig`/`react-native-config`/`--dart-define` values treated as secret;
long-lived tokens; shared credentials across users.
**Fix:** move the call to your backend. Issue short-lived, per-user tokens. Client identifiers that
must be in the app (Firebase config, Maps keys, publishable payment keys) must be restricted by app
signature, bundle id and API scope in the provider console.

## M2 Inadequate Supply Chain Security
Third-party SDKs (analytics, ads, attribution, KYC/OCR) run with the app's full permissions and see its
data.
**Check:** the SDK inventory (`build.gradle`, `Podfile.lock`, `package.json`, `pubspec.lock`). For each
SDK, ask what data it collects, whether its version is current, and whether it is needed. Run
`npm audit`, `osv-scanner` and Dependabot on the lockfiles; `owasp` A03 owns the CVE side.
**Fix:** remove unused SDKs; pin versions; check the privacy manifests (iOS
`PrivacyInfo.xcprivacy`) and the Play Data safety form against what the SDKs actually do.

## M3 Insecure Authentication/Authorization
- Client-side authorization (`isAdmin`, `kycStatus == 'verified'`) gating features or API calls. Find
  the API endpoint and confirm the server re-checks. If it does not, this is an `owasp` A01 finding
  on the backend.
- Biometric "unlock" that only checks a callback (`M3-BIOMETRIC-WITHOUT-CRYPTO`,
  `-LOCALAUTH-EVENT-ONLY-CHECK`, `-BIOMETRIC-EVENT-ONLY-CHECK`). Frida flips the result. **Fix:**
  - Android: `BiometricPrompt.authenticate(promptInfo, CryptoObject(cipher))` with a Keystore key
    created with `setUserAuthenticationRequired(true)`.
  - iOS: a Keychain item with `SecAccessControl` `.biometryCurrentSet`, read only after
    authentication.
  - The server should require a signature from that key.
- Offline PIN checked on the device against a stored hash: brute-forceable. Verify on the server, or
  hold the secret in hardware-backed storage with a retry limit.
- Session tokens that never expire; no server-side logout.

## M4 Insufficient Input/Output Validation
- **WebViews.** JavaScript plus a JS bridge (`addJavascriptInterface`, `WKScriptMessageHandler`, RN
  `onMessage`, Flutter channels) loading remote or third-party content means any script on that page
  calls native code. File access from file URLs means local file theft. RN `originWhitelist={['*']}`
  lets navigation go anywhere.
  **Fix:** load only your own HTTPS origins. Check the origin and the message schema in the bridge.
  Turn off file access. Open external links in the system browser or a Custom Tab, not the WebView.
- **Deep links.** Custom schemes can be claimed by any app. Links that trigger actions (pay, transfer,
  change settings) without confirmation are a CSRF equivalent.
  **Fix:** verified App Links / Universal Links (`autoVerify`, `apple-app-site-association`). Validate
  parameters. Confirm sensitive actions in the UI. Never pass a token in a link.
- **Intent redirection** (`M4-INTENT-REDIRECTION-CHECK`). Starting an Intent taken from another app's
  extras reaches unexported components.
- **Local SQL injection** (`M4-SQL-INJECTION`). Use parameterised `rawQuery(sql, args)` and Room/
  sqflite placeholders.

## M5 Insecure Communication
- Cleartext allowed (`usesCleartextTraffic`, `cleartextTrafficPermitted`, ATS
  `NSAllowsArbitraryLoads`, `M5-HTTP-URL-CHECK`).
- TLS validation disabled. This is usually "temporary" dev code that shipped. Always critical in
  release.
- `<certificates src="user">` in the base config trusts user-installed CAs, so traffic can be
  intercepted. Allow it only in `<debug-overrides>`.
- **Pinning.** Required by most bank security teams for payment apps. Use the platform mechanism
  (network security config `<pin-set>` with a backup pin and an expiry; `NSPinnedDomains` on iOS) or a
  maintained library. Pin the SPKI of the intermediate or leaf, and plan rotation, because a bad pin
  bricks the app.

## M6 Inadequate Privacy Controls
- PII, PIN, OTP or card data in logs (`M6-SENSITIVE-DATA-LOGGED`). Release builds should strip debug
  logs (R8 `-assumenosideeffects`, `#if DEBUG`). `pii-guard` owns the masking patterns.
- Screens showing card numbers, OTPs or balances without `FLAG_SECURE` (Android) or a snapshot cover
  (iOS app switcher) are captured by screenshots and screen recorders.
  `M6-SCREEN-PROTECTION-INVENTORY` shows where protection exists; check the sensitive screens without
  it.
- Clipboard: OTP or account numbers copied to a pasteboard that other apps can read.
- Permissions requested but unused; location or contacts collected without purpose (DPDP consent,
  handed to `regtech`).

## M7 Insufficient Binary Protections
- R8/ProGuard off in release (`M7-NO-SHRINK-OBFUSCATION-CHECK`); no Swift symbol stripping.
- **SafetyNet Attestation is shut down.** Migrate to the **Play Integrity API** (`M7-SAFETYNET-DEPRECATED`).
- Device and app integrity: Play Integrity (Android), App Attest / DeviceCheck (iOS). **Verify the
  verdict on the server**, never on the device. Root and jailbreak detection and anti-hooking (RASP)
  raise the cost of attack.
- `M7-INTEGRITY-CONTROL-INVENTORY` lists what exists. Absence is the finding for payment apps.

## M8 Security Misconfiguration
- `debuggable` in release; exported activities, services, receivers and providers without
  `android:permission` (Android 12+ requires explicit `exported`); mutable `PendingIntent`s; WebView
  debugging enabled; `get-task-allow` in a distribution entitlement; `UIWebView`.
- **Firebase/Supabase rules.** `allow read, write: if true` or `".read": true` means the whole database
  is public to anyone with the project id, which is in the app. Test-mode rules that expire by date are
  the same until they expire. Supabase: tables without RLS, reachable with the anon key.
- Old `minSdk` (< 24) brings in old WebView and TLS defaults. Note it; it is a business decision.

## M9 Insecure Data Storage
- Tokens or PINs in `SharedPreferences`, `UserDefaults`, `AsyncStorage`, unencrypted MMKV or Hive, or
  SQLite. Readable on rooted devices, in backups and by forensic tools.
  **Fix:**
  - Android: Keystore-backed encryption. Jetpack `EncryptedSharedPreferences` is deprecated; use
    Keystore with Tink or DataStore with your own Keystore-wrapped key.
  - iOS: Keychain with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` (or `AfterFirstUnlockThisDeviceOnly`
    for background refresh). Never `…Always`.
  - React Native: `react-native-keychain` or `expo-secure-store`.
  - Flutter: `flutter_secure_storage`.
- `allowBackup="true"` without `dataExtractionRules`/`fullBackupContent` excludes: app data goes to
  cloud backup and `adb backup`.
- External storage is readable by other apps on older Android versions. Keep sensitive files in
  internal storage.
- Caches: WebView cache, keyboard cache on sensitive fields (`autocorrect` off, `secureTextEntry`),
  screenshots in the task switcher.

## M10 Insufficient Cryptography
- ECB, DES/3DES/RC4, `"AES"` alone (that means ECB on Android), RSA with PKCS#1 v1.5 for encryption,
  MD5/SHA-1 for integrity or passwords.
- Hard-coded keys and IVs (`M10-HARDCODED-KEY-OR-IV`): "encryption" with a key in the APK is encoding.
- Seeded `SecureRandom`, or `java.util.Random` for tokens or nonces.
- **Fix:** AES-GCM with a random 12-byte nonce per message; keys generated in Android Keystore or iOS
  Secure Enclave and never exported; Tink or CryptoKit instead of hand-rolled code. Ask why the app
  encrypts locally at all. Often the right fix is not to store the data.

## India fintech context
- **RBI Master Direction on Digital Payment Security Controls (February 2021)** expects payment apps
  to have, among other things:
  - device binding
  - root and jailbreak detection
  - code obfuscation and anti-tampering
  - no storage of sensitive payment data on the device
  - secure session handling
  These turn several M7 "Medium" findings into compliance gaps for regulated entities. `regtech` owns
  the mapping.
- **UPI apps (NPCI):** device binding through an SMS sent from the registered SIM, MPIN entered only
  in the NPCI common library, and no storage of the MPIN. Flag any custom MPIN entry or storage.
- **CERT-In** reporting obligations apply to incidents found in testing that hit production.
