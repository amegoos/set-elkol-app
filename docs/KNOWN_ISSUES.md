# Set El Kol (ست الكل) — Known Issues & Environment Limitations

**Last Updated:** December 1, 2026 (`2026-12-01`)

---

## 1. Deployment & Environment Blockers (Not Application Code Bugs)

| ID | Category | Description | Workaround / Resolution |
| :--- | :--- | :--- | :--- |
| **KI-01** | Release Signing (Android) | `android/key.properties` is not present locally; Release APK (`SetElKol_v2.apk`) & AAB (`app-release.aab`) fall back to `signingConfigs.debug` (`CN=Android Debug`). | Provide an upload keystore in untracked `android/key.properties` before Play Store upload. |
| **KI-02** | Firebase Production Deploy | Hardened `database.rules.json` (`.indexOn` rules, privilege-escalation protections, immutable orders) and `functions/` (`createOrder`, `verifyPaymobWebhook`, etc.) have not been deployed to live `set-elkol` (`firebase-tools` unauthenticated; explicit approval required). | Run `firebase login` and `firebase deploy --only database,functions --project set-elkol`. |
| **KI-03** | Production RTDB Missing Index Log | Running `SetElKol_v2.apk` on `emulator-5554` against un-deployed production RTDB logs `Index not defined, add ".indexOn": "vendor_id"` / `"customer_id"` at `/orders`. Local `database.rules.json` already defines both indexes. | Automatically resolved once **KI-02** (`database.rules.json`) is deployed. |
| **KI-04** | iOS Archive & Signing | Windows cannot run Xcode/CocoaPods; `ios/Runner.xcodeproj/project.pbxproj` bundle ID & deployment target (`13.0`) are aligned, but `DEVELOPMENT_TEAM` and Apple Distribution certificates must be configured on macOS/CI. | Configure Apple signing secrets and execute `.github/workflows/build_ios.yml`. |
| **KI-05** | Live Paymob PSP & InstaPay Verification | `verifyPaymobWebhook` is verified in Firebase Emulator with sandbox HMAC-SHA512 payloads; live Paymob PSP API keys and live merchant callback delivery are untested without production credentials. | Set `PAYMOB_HMAC_SECRET` in Cloud Functions and test with Paymob merchant credentials after deploy. |
| **KI-06** | Google Maps API Key Rotation | Legacy key must be rotated and restricted in Google Cloud Console (`com.setelkol.app` + release SHA-1). Current release build compiles with `${MAPS_API_KEY}` empty if not passed in `local.properties` / environment. | Pass new restricted key via `MAPS_API_KEY` env/Gradle property before production build. |
| **KI-07** | Multi-Device Physical Hardware QA | Verified on local Android emulator (`emulator-5554`) and Firebase Emulator Suite, not yet across two simultaneous physical Android/iOS phones connected to deployed `set-elkol`. | Perform 2-device smoke test (Customer + Vendor) immediately after **KI-02**. |

---

## 2. Non-Blocking Technical Notices Observed During Phase 12

| ID | Component | Observation | Impact & Plan |
| :--- | :--- | :--- | :--- |
| **KI-08** | OpenStreetMap Tile Policy (`flutter_map`) | `flutter_map` logs a development warning that `tile.openstreetmap.org` public tiles are unsuitable for high-volume production traffic (`operations.osmfoundation.org/policies/tiles`). | Acceptable for low-volume staging/QA; configure a commercial or self-hosted tile provider (e.g., Mapbox/Maptiler/OSM proxy) before scaling production traffic. |
| **KI-09** | Cold Emulator RTDB Timeout | On `emulator-5554`, initial cold RTDB `.get()` fetches timed out at `2.5s`–`3.5s` during TLS handshake before fallback; subsequent reads & Auth succeeded without crashing UI. | Monitor cold-start RTDB latency on real Egyptian cellular networks; consider increasing cold-start `.timeout()` from `2.5s`/`3.5s` to `6s` if rural 3G users experience premature timeouts. |
| **KI-10** | Base64 Image Storage Strategy | `firebase_storage` SDK is unused; compressed base64/URL strings are stored directly in RTDB (`<= 524,288` chars enforced by `database.rules.json`). | Works reliably within RTDB rule caps for MVP; migrate high-res media to Firebase Storage + `storage.rules` if catalog image volume grows substantially. |
| **KI-11** | Functions Node Engine Version Notice | Local host runs `node@24` while `functions/package.json` specifies `"node": "22"`, and `firebase-functions@6.3.2` notes an available update warning in emulator logs. | Zero functional impact in unit/emulator tests; deploy targets Node 22 Cloud Functions runtime normally. |
| **KI-12** | Scrollable Admin TabBar Widget Test Hit-Test Warning | In `phase12_qa_matrix_test.dart`, tapping index `5` (`Settings`) in `EN Light 412x915` printed a Flutter `TabBar` hit-test geometry warning even though `ensureVisible` + `TabController` rendered cleanly and passed (`53/53`). | Cosmetic widget-test scroll alignment note only; real device scrolling & tab switching work normally. |
