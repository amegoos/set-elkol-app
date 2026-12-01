# Set El Kol (ست الكل) — Production Readiness & Release Checklist

**Verified Baseline Commits:** `5ae5900` • `f3e37c8`  
**Firebase Project:** `set-elkol` ([`.firebaserc`](.firebaserc))  
**Package / Bundle ID:** `com.setelkol.app` (Version `1.0.1+2`)

---

## 1. Android Production Signing

### Generate Upload Keystore (Run Outside the Git Repository)
```powershell
New-Item -ItemType Directory -Force -Path "D:\set elkol app\release-keys"
keytool -genkey -v `
  -keystore "D:\set elkol app\release-keys\setelkol-upload-keystore.jks" `
  -storetype JKS `
  -keyalg RSA `
  -keysize 2048 `
  -validity 10000 `
  -alias setelkol-upload
```
> Keep the `.jks` file and passwords in a secure password manager (never inside the repo or Git history).

### Configure Release Signing (Two Supported Options in `android/app/build.gradle`)
1. **Option A — Local properties file (gitignored):**
   Copy [`android/key.properties.example`](android/key.properties.example) to `android/key.properties` and fill your real values.
2. **Option B — CI / Shell Environment Variables:**
   - `ANDROID_KEYSTORE_PATH` (or `SIGNING_STORE_FILE`)
   - `ANDROID_KEYSTORE_PASSWORD` (or `SIGNING_STORE_PASSWORD`)
   - `ANDROID_KEY_ALIAS` (or `SIGNING_KEY_ALIAS`)
   - `ANDROID_KEY_PASSWORD` (or `SIGNING_KEY_PASSWORD`)

### Rebuild & Verify Release Signatures + Keep Debug Separate
```powershell
cd "d:\set elkol app\set_elkol_app"
flutter build apk --debug
flutter build apk --release
flutter build appbundle --release

# Verify APK signature (Android SDK apksigner)
apksigner verify --verbose --print-certs build\app\outputs\flutter-apk\app-release.apk

# Verify AAB signature (JDK jarsigner)
jarsigner -verify -verbose -certs build\app\outputs\bundle\release\app-release.aab
```

---

## 2. Firebase Production Deployment Checklist (DO NOT RUN WITHOUT EXPLICIT APPROVAL)

### Emulator vs Production Comparison
| Component | Emulator Configuration | Production Requirement |
|---|---|---|
| Firebase Plan | Local Spark/free execution | **Blaze (Pay-as-you-go)** required for Cloud Functions v2, Cloud Build & Secret Manager |
| Authentication | Auth Emulator (`127.0.0.1:19099`) | Enable Email/Password, Google Sign-In (add release SHA-1 & SHA-256!), Apple Sign-In, Phone Auth |
| Admin Access | Seeded `/admins/$uid` + `verifyAdminSession` claim | Bootstrap official admin `setelkol.support@gmail.com` in `/admins/$uid = true` and verify Custom Claim `admin: true` |
| Realtime Database Rules | `database.rules.json` loaded on `19000` | Deploy [`database.rules.json`](database.rules.json) (`orders`, `support_*`, immutable `admin_audit_logs`, `vendor_orders`) |
| Cloud Storage Rules | `storage.rules` loaded on `19199` | Enable Firebase Storage bucket `set-elkol.firebasestorage.app` and deploy [`storage.rules`](storage.rules) |
| Cloud Functions (13) | Node 24 host runtime (`15001`) | Node 22 runtime configured in [`functions/package.json`](functions/package.json); set Secret Manager secret `PAYMOB_HMAC_SECRET` |

### Exact Deployment Commands (Execute Only After Approval)
```powershell
cd "d:\set elkol app\set_elkol_app"

# 1. Authenticate & confirm target project (set-elkol)
firebase login
firebase use set-elkol

# 2. Set secret in Google Secret Manager (never commit to Git)
firebase functions:secrets:set PAYMOB_HMAC_SECRET

# 3. Validate TypeScript build & unit/emulator suites before deploy
cd functions
npm run build
npm run test:unit
cd ..

# 4. Deploy Database Rules, Storage Rules, and Cloud Functions
firebase deploy --only database,storage,functions
```

---

## 3. Production Payments Audit (Paymob & Local Wallet Flows)

- **Currently Ready:**
  - `cash_on_delivery`, `instapay` (manual transfer ref -> `awaiting_verification` -> Admin `adminVerifyPayment`), and `vodafone_cash` (manual transfer ref -> `awaiting_verification` -> Admin `adminVerifyPayment`).
  - Server-side `verifyPaymobWebhook` ([`functions/src/index.ts`](functions/src/index.ts)): validates HMAC-SHA512 using `crypto.timingSafeEqual`, rejects currency != `EGP`, checks `amount_cents` within `1` piaster of `orders/$id/total_amount * 100`, enforces duplicate callback idempotency (`payment_transactions/paymob_${txId}`), supports refunds/voids without downgrading already refunded/verified orders, handles intermediate `pending` events, and reads `PAYMOB_HMAC_SECRET` via Firebase Secret Manager (`defineSecret`).
- **Required Before Enabling Live Paymob Cards:**
  1. Upgrade Firebase project `set-elkol` to **Blaze Plan**.
  2. Store `PAYMOB_HMAC_SECRET` (and future `PAYMOB_API_KEY`) in Cloud Secret Manager.
  3. Implement client/server Paymob session initiation (`online_card` option + Paymob iframe/WebView in `CheckoutScreen` calling a server `initiatePaymobPayment` callable), as `CheckoutScreen` currently presents `cash_on_delivery`, `instapay`, and `vodafone_cash`.
  4. Register the deployed `verifyPaymobWebhook` HTTPS URL in Paymob Dashboard and complete full Paymob **Sandbox** E2E verification before enabling live credentials.

---

## 4. Final Real-Device QA Execution Plan

> Execute on at least two physical devices (Android + iOS) connected to deployed Firebase or local Emulator. Do not mark Passed until observed directly.

| # | Scenario | Steps & Verification Criteria | Status |
|---|---|---|---|
| 1 | Customer Registration & Login | Register new customer via Email/Google -> `/resolving-role` routes to Customer Home -> PII isolated under `/profiles/$uid` | `[ ] Pending Real Device` |
| 2 | Vendor Registration & Kitchen Setup | Register new vendor -> complete `VendorSetupScreen` -> verify kitchen writes to `/vendors/$uid` and appears live in Customer Home | `[ ] Pending Real Device` |
| 3 | Place Customer Order | Customer adds real vendor meal -> fills address on map -> submits Cash & InstaPay reference orders -> verify persisted in `/orders` | `[ ] Pending Real Device` |
| 4 | Real-Time Vendor Delivery | Verify Vendor device receives order immediately without restart (`vendorOrdersListProvider` bound to `authProvider`), including multi-vendor split (`vendor_orders/$uid`) | `[ ] Pending Real Device` |
| 5 | Accept / Reject & Status Updates | Vendor accepts Order A (`pending -> accepted -> preparing -> ready -> completed`) and rejects Order B with reason; verify Customer `OrderTrackingScreen` updates live & cross-vendor/customer writes fail | `[ ] Pending Real Device` |
| 6 | Support Tickets & Admin Replies | Customer/Vendor creates ticket from Support & from `My Orders` (`?orderId=...`) with priority; login as `setelkol.support@gmail.com` -> Admin Dashboard (`صندوق الدعم`) -> assign, reply, resolve -> user receives live notification & unread badge | `[ ] Pending Real Device` |
| 7 | Image & Screenshot Uploads | Upload meal image (`Vendor`) + ticket screenshot (`Customer`/`Vendor`, `<= 5 MB`) -> verify full zoom in `TicketConversationScreen` & Storage owner isolation | `[ ] Pending Real Device` |
| 8 | Arabic / English & RTL Layout | Toggle `عربي <-> EN` across Customer, Vendor, Admin, and Support -> verify RTL/LTR alignment and zero truncated critical labels | `[ ] Pending Real Device` |
| 9 | Small-Screen Layouts | Test `320dp–360dp` width phones in Dark/Light themes across Checkout, Vendor Orders, Support, and Admin Analytics (`0` RenderFlex overflows) | `[ ] Pending Real Device` |
| 10 | Network Loss & Reconnection | Disable Wi-Fi/Mobile Data -> send ticket/reply (`support_outbox_box` queues locally) -> reconnect -> tap `إعادة المحاولة` -> verify sent once cleanly (`client_request_id` prevents duplicates) | `[ ] Pending Real Device` |

---

## 5. iOS Release Instructions (`com.setelkol.app`)

1. **Prerequisites on macOS Host:**
   - macOS with Xcode installed (`xcode-select --install`), CocoaPods (`sudo gem install cocoapods`), and Flutter `3.29.3`.
   - Open `ios/Runner.xcworkspace` in Xcode -> Signing & Capabilities -> set your Apple **Development Team** (`DEVELOPMENT_TEAM`) and verify Provisioning Profile for `com.setelkol.app` (Apple Sign-In capability enabled if releasing to App Store).
2. **Option A — Local macOS Build & Archive:**
   ```bash
   flutter pub get
   cd ios && pod install && cd ..
   flutter analyze && flutter test
   flutter build ipa --release \
     --dart-define=FIREBASE_PROJECT_ID=set-elkol \
     --dart-define=FIREBASE_DB_URL=https://set-elkol-default-rtdb.firebaseio.com \
     --dart-define=INSTAPAY_ENABLED=true \
     --dart-define=VODAFONE_CASH_ENABLED=true
   ```
   Output signed IPA: `build/ios/ipa/*.ipa` (upload via Transporter / Xcode Organizer to App Store Connect / TestFlight).
3. **Option B — GitHub Actions CI ([`.github/workflows/build_ios.yml`](.github/workflows/build_ios.yml)):**
   - Push `main` to GitHub (`git push origin main`) or dispatch **Build iOS (IPA)** from GitHub Actions UI.
   - `macos-latest` builds `Runner.app` & unsigned `SetElKol.ipa` and uploads artifact `set-elkol-ios-ipa` (unsigned for simulator/re-signing; App Store distribution still requires Apple signing certificate + provisioning profile).
