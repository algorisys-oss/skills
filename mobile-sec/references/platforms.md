# Platform notes: Android, iOS, React Native, Flutter

What to read in each platform, the safe defaults, and false positives the scanner produces.

## Android (Kotlin/Java)

Read first:
- `AndroidManifest.xml`: `debuggable`, `allowBackup` + `dataExtractionRules`, `usesCleartextTraffic`,
  `networkSecurityConfig`, every `exported="true"` component and its `permission`, intent filters and
  `autoVerify`.
- `res/xml/network_security_config.xml`: base config, `domain-config`, `<pin-set>`,
  `<debug-overrides>`.
- `build.gradle(.kts)`: release `isMinifyEnabled`/`isShrinkResources`, `minSdk`/`targetSdk`,
  `buildConfigField` values, signing config (no keystore passwords in the repo).
- WebView setup, `onReceivedSslError`, custom `TrustManager`/`HostnameVerifier`, OkHttp
  `CertificatePinner`.

Safe defaults:
```xml
<application android:allowBackup="false" android:usesCleartextTraffic="false"
             android:networkSecurityConfig="@xml/network_security_config"
             android:dataExtractionRules="@xml/data_extraction_rules">
```
```xml
<network-security-config>
  <base-config cleartextTrafficPermitted="false">
    <trust-anchors><certificates src="system"/></trust-anchors>
  </base-config>
  <domain-config>
    <domain includeSubdomains="true">api.example.in</domain>
    <pin-set expiration="2027-06-30">
      <pin digest="SHA-256">primary-spki-base64=</pin>
      <pin digest="SHA-256">backup-spki-base64=</pin>
    </pin-set>
  </domain-config>
  <debug-overrides><trust-anchors><certificates src="user"/></trust-anchors></debug-overrides>
</network-security-config>
```

False positives:
- `exported="true"` on the launcher activity (`MAIN`/`LAUNCHER`) is required.
- `X509TrustManager` used to **add** pinning correctly is fine. Read the `checkServerTrusted` body;
  empty or catch-all is the finding.
- `debuggable` set only in the `debug` build type is fine.
- `javaScriptEnabled = true` alone is common. It matters with a bridge, file access or untrusted
  content.

## iOS (Swift/Objective-C)

Read first:
- `Info.plist`: `NSAppTransportSecurity` exceptions (each needs a written reason), `CFBundleURLTypes`
  schemes, `LSApplicationQueriesSchemes`.
- `*.entitlements`: associated domains (Universal Links), keychain access groups, `get-task-allow`
  (false in distribution).
- `PrivacyInfo.xcprivacy`: required-reason APIs and declared data collection. Compare with the SDKs in
  use.
- Keychain wrappers: the `kSecAttrAccessible…` value, and `SecAccessControl` for biometric items.
- `URLSession` delegates handling `didReceive challenge`.
- `WKWebView`: `WKScriptMessageHandler`s, `allowingReadAccessTo`, `javaScriptEnabled`.

Safe defaults:
- Keychain: `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`.
- Biometric-gated secrets: `SecAccessControlCreateWithFlags(…, .biometryCurrentSet, …)`.
- ATS with no exceptions. Pinning via `NSPinnedDomains`, or a delegate that compares SPKI hashes and
  calls `.cancelAuthenticationChallenge` on mismatch.
- Hide sensitive screens in the app switcher (overlay in `sceneWillResignActive`).

False positives:
- `URLCredential(trust:)` after a correct pin comparison is how pinning is implemented. The finding is
  calling it with no check.
- `NSAllowsArbitraryLoadsInWebContent` for a browser-like feature with a documented reason.

## React Native

Read first:
- Storage: `AsyncStorage`, MMKV (`new MMKV({ id, encryptionKey })`), `expo-secure-store`,
  `react-native-keychain`.
- `react-native-webview` props: `originWhitelist`, `onMessage`, `injectedJavaScript`,
  `allowFileAccess`, `onShouldStartLoadWithRequest`.
- `Linking` and React Navigation `linking` config: every deep-link route that performs an action.
- `.env`, `react-native-config`, `app.config.(js|ts)` `extra`: everything there is **in the bundle**.
  `EXPO_PUBLIC_*` is public by definition.
- Hermes bytecode is not obfuscation. Strings are recoverable.
- Native modules in `android/` and `ios/` get the Android and iOS review above.
- OTA updates (EAS Update, CodePush): require code signing on updates. An unsigned OTA channel is a
  remote code path into every install.

## Flutter

Read first:
- Storage: `shared_preferences`, Hive (`encryptionCipher: HiveAesCipher(key)` with the key in
  `flutter_secure_storage`), `sqflite`.
- `HttpClient.badCertificateCallback`, `dio` adapters, pinning (`http_certificate_pinning` or a
  custom `SecurityContext`).
- `webview_flutter`: `JavaScriptMode`, `addJavaScriptChannel`, navigation delegate.
- `--dart-define` and `String.fromEnvironment` values are compiled in and recoverable.
- Release builds with `--obfuscate --split-debug-info`.
- Platform folders (`android/`, `ios/`) get the native review.

## Backend-as-a-service the app talks to directly

- **Firebase:** Firestore, Realtime Database and Storage rules (`M8-FIREBASE-*`). Turn on App Check.
  Restrict API keys by app.
- **Supabase:** RLS on every table reachable with the anon key, and `service_role` never in the app.
- The app's backend API is reviewed by `owasp` (and `vapt` if it is running). Most mobile
  "authorization" findings are really backend findings.

## Dynamic testing (authorized only)

Static review finds most issues. Dynamic testing confirms them:
- MobSF (static + dynamic)
- Frida and objection (runtime hooking: bypass root checks, dump the Keychain or Keystore, test
  biometric binding)
- an intercepting proxy, to confirm pinning and cleartext

These tests run the app against real backends, so they need the same written authorization and scope
as `vapt`. Test devices and test accounts only. Record results as `vapt` findings with `mobile-sec` as
the fix owner.
