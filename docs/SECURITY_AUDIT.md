# Set El Kol (ست الكل) — Security Hardening & Penetration Audit

**Original Audit Date:** 2026-11-29  
**Phase 12 Security Re-Verification Date:** 2026-12-01  
**Standards:** OWASP MASVS, OWASP ASVS, Firebase RTDB Least-Privilege Principle

---

## 1. Vulnerability Register & Remediation Matrix

| ID | Severity | Vulnerability | Location | Remediation | Verification (Phase 12) |
|---|---|---|---|---|---|
| **SEC-01** | **CRITICAL** | Unauthenticated Social Auth Bypass (`signInWithGoogleEmail`) logs into app by bare email string with `FirebaseAuth.currentUser == null` | `auth_provider.dart`, `auth_screen.dart` | Removed `signInWithGoogleEmail()` and email-prompt dialog completely; real Firebase OAuth providers only | **PASS** (Unit + Widget tests) |
| **SEC-02** | **CRITICAL** | Hardcoded OTP `'123456'` & `_signInWithDirectPhone` bypass on SMS error | `auth_provider.dart`, `phone_otp_screen.dart` | Removed `_signInWithDirectPhone` and `'123456'` fallback/prefill; surface explicit Firebase Phone Auth error + retry | **PASS** (`marketplace_journey_test.dart`) |
| **SEC-03** | **CRITICAL** | Client-side Admin Escalation: `isSetElKolAdminEmail()` substring check + 1-tap `signInAsDemo(UserRole.admin)` in `VendorDashboardScreen` | `auth_provider.dart`, `vendor_dashboard_screen.dart`, `router.dart` | Removed Admin shortcut button and substring check; verify Admin strictly via `/admins/$uid` and ID token claim `admin == true`; gate demo login to `kDebugMode && AppConfig.enableDemoAuth` (`false` default) | **PASS** (Auth & Widget tests + Route RBAC) |
| **SEC-04** | **CRITICAL** | RTDB Privilege Escalation & Public PII: `/profiles/$uid` `.read: true` and self-writable `role`/`verified`/`is_admin` | `database.rules.json` | Restricted `/profiles/$uid` `.read` to owner or Admin; blocked `is_admin`, `role: "admin"`, `verified`, `is_suspended`; moved admin grants to read-only `/admins/$uid`; locked `vendors_private` & `app_settings` | **PASS** (Emulator `SEC-04`) |
| **SEC-05** | **CRITICAL** | Unrestricted Orders Node exposing PII/addresses & permitting price/`payment_status` tampering | `database.rules.json` | Scoped `/orders/$orderId` `.read`/`.write` to customer, vendor, `vendor_ids/$uid`, or Admin; made `items`, `subtotal`, `total_amount`, fees, discounts immutable; blocked customer & vendor writes changing `payment_status` to `verified` or `refunded` | **PASS** (Emulator `SEC-05 & SEC-06`) |
| **SEC-06** | **CRITICAL** | Client-Trusted Payment & Price Calculation (`paid`/`verified` written from client) | `checkout_screen.dart`, `payment_service.dart`, `functions/src/index.ts` | Enforced server callable `createOrder`; client submissions restricted to `pending`/`awaiting_verification`; `adminVerifyPayment` & `verifyPaymobWebhook` own `verified`/`refunded` transitions; added webhook amount/currency check, idempotent `payment_transactions`, and refund/replay protection | **PASS** (Emulator `SEC-05 & SEC-06`, `SEC-06B` Sandbox) |
| **SEC-07** | **HIGH** | Product Ownership Mutability, Negative Prices, & Un-Deletion | `database.rules.json` | Enforced immutable `vendor_id`, `price > 0`, `is_deleted` one-way lock, admin-only `is_featured`, and rejected deleted/unavailable items during order creation | **PASS** (Emulator `SEC-07` + `vendor_meal_crud_test.dart`) |
| **SEC-08** | **HIGH** | Exposed Compromised Google Maps API Key & `.env` bundled in `pubspec.yaml` | `AndroidManifest.xml`, `build_ios.yml`, `pubspec.yaml` | Never print key; Android uses `${MAPS_API_KEY}` manifestPlaceholder (`local.properties`/env); iOS CI uses `${{ secrets.GOOGLE_MAPS_API_KEY }}`; `.env` removed from assets | **PASS** (Build/Config Verified; **Key rotation in Google Console still pending operator action**) |
| **SEC-09** | **HIGH** | Cleartext HTTP Allowed globally (`usesCleartextTraffic="true"`) | `AndroidManifest.xml`, `network_security_config.xml` | Removed `usesCleartextTraffic="true"`; enforced HTTPS in release builds | **PASS** (XML/Manifest verified) |
| **SEC-10** | **CRITICAL (Release)** | Android Release builds signed with `signingConfigs.debug` | `android/app/build.gradle` | Enabled R8 minification & `signingConfigs.release` reading `android/key.properties`; **falls back to debug keystore because `android/key.properties` is absent** | **FAIL (Blocker)** (`apksigner` confirms `CN=Android Debug`) |
| **SEC-11** | **HIGH** | Personal Vendor Contact Info / Private Info Exposed on Public `/vendors` | `database.rules.json`, `vendor_providers.dart` | Blocked sensitive keys on public `/vendors`; isolated PII to owner/admin-only `/vendors_private/$vendorId` and `/profiles/$uid` | **PASS** (Emulator rules test) |
| **SEC-12** | **MEDIUM** | Unspecified Rules on Secondary Collections (`categories`, `banners`, `addresses`, `favorites`, `notifications`, `promo_codes`, `reviews`, `payment_transactions`, `support_tickets`, `app_settings`) | `database.rules.json` | Applied explicit fail-closed root (`.read: false, .write: false`) and per-node rules + indexes | **PASS** (Emulator rules verified) |
| **SEC-13** | **INFO** | Firebase Storage Security Rules (`storage.rules`) | `firebase.json`, `pubspec.yaml` | Audited repository (`git grep firebase_storage`): Firebase Storage SDK is not integrated (`images` stored as compressed base64/URLs in RTDB) | **NOT TESTED / N/A** (Verify console Storage rules remain locked closed) |

---

## 2. Firebase Production Deployment Audit Status

- **Workspace CLI Check:** `firebase login:list` reported `No authorized accounts`. Production Firebase project `set-elkol` (`https://set-elkol-default-rtdb.firebaseio.com`) was **NOT modified or deployed** without explicit authorization.
- **Emulator Runtime Evidence (`emulator-5554` live logcat):** Running `SetElKol_v2.apk` against `set-elkol` emitted `Index not defined, add ".indexOn": "vendor_id", for path "/orders", to the rules` / `customer_id`, confirming that the **hardened local `database.rules.json` (which already contains those indexes) has NOT yet been deployed to production**.
- **Required Release Operator Actions:**
  1. Run `npx firebase login` with an authorized project owner account.
  2. Configure production `PAYMOB_HMAC_SECRET` for Cloud Functions.
  3. Deploy hardened RTDB rules and Cloud Functions: `npx firebase deploy --only database,functions --project set-elkol`.
  4. Execute `node functions/scripts/seedAdmin.js` with Admin SDK service-account credentials to provision initial admin access.
  5. Rotate the previously compromised Google Maps API key in Google Cloud Console and lock it to Android package `com.setelkol.app` + release SHA-1 and iOS bundle ID `com.setelkol.app`.
