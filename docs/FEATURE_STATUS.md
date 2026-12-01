# Set El Kol (ست الكل) — Feature Status Matrix

This matrix reflects the verified engineering status of the transformed codebase in `d:\set elkol app\set_elkol_app` (`version: 1.0.1+2`) as of November 30, 2026.

Status definitions:
- **VERIFIED WORKING**: Implemented in code and exercised by static analysis, unit/widget tests, Release APK/AAB compilation, or local Firebase Emulator Suite tests.
- **IMPLEMENTED — NEEDS PROD VERIFICATION**: Implemented in Flutter/TypeScript/RTDB rules, but end-to-end execution against the live `set-elkol` Firebase project has not yet run (awaiting production rules/functions deployment and live two-device QA).
- **BLOCKED BY EXTERNAL CREDENTIALS**: Requires external keys, signing certificates, hardware, or console actions outside this Windows workspace.

---

## 1. Security, Authentication & Authorization

| Area | Baseline Issue | Current Implementation | Status |
| :--- | :--- | :--- | :--- |
| Admin Authentication | Client-side email check (`isSetElKolAdminEmail`) and 1-tap demo switch | `_resolveIsAdmin()` verifies Firebase ID token custom claim `admin == true` or RTDB `/admins/$uid == true`; demo switch removed from vendor UI | **VERIFIED WORKING** (Emulator + Unit Tests) |
| Phone / OTP Auth | Hardcoded bypass (`01000000000` / `123456`) and auto fallback on failure | Removed test phone/OTP shortcuts and UI bypass hints; standard Firebase Phone Auth flow only | **VERIFIED WORKING** (Analyzer + Widget Tests) |
| Social Auth (Google / Apple) | Client email prompt bypass (`requires_google_email` / `requires_apple_email`) | Removed email-spoofing dialog and bypass helpers in `auth_provider.dart` and `auth_screen.dart` | **VERIFIED WORKING** (Code + Unit Checks) |
| Demo Login Mode | Accessible without build/config guard | `signInAsDemo` strictly gated behind `kDebugMode && AppConfig.enableDemoAuth && role != UserRole.admin` (`enableDemoAuth = false` default) | **VERIFIED WORKING** |
| Route & Role RBAC | Weak guards; `vendor` role could be overwritten on load | `router.dart` enforces strict `/admin` and `/vendor-dashboard` RBAC guards; `_loadProfile()` preserves `vendor` role and blocks `isSuspended` accounts | **VERIFIED WORKING** |
| Account Deletion & Profile Edit | Failed without recent-login handling or incomplete cleanup | `deleteAccount()` handles `requires-recent-login` and cleans user data; `updateProfile()` persists allowed fields | **IMPLEMENTED — NEEDS PROD VERIFICATION** |
| RTDB Profile & Admin Rules | Permissive client writes could escalate roles or expose PII | `database.rules.json` locks `/admins/$uid` read-only and blocks client edits to `is_admin`, `is_suspended`, `verified`, and `role='admin'` | **VERIFIED WORKING** (`SEC-04` Emulator) |
| Secret & Network Hygiene | `.env` bundled in assets; `usesCleartextTraffic="true"`; exposed Maps key in manifests | `.env` removed from `pubspec.yaml`; runtime uses `--dart-define` via `AppConfig`; cleartext HTTP disabled via `network_security_config.xml`; manifests use `${MAPS_API_KEY}` | **VERIFIED WORKING** (APK/AAB Build) |

---

## 2. Backend & Cloud Functions (`set-elkol`)

| Capability | Current Implementation | Status |
| :--- | :--- | :--- |
| Server-Side Order Creation | Callable `createOrder` resolves product prices/discounts, rejects deleted/unavailable items, calculates promo caps/expiry, writes immutable `items` snapshot and `/vendor_orders/$vendorId/$orderId` | **VERIFIED WORKING** (`SEC-05 & SEC-06` Emulator + Unit) |
| Order Status Transitions | Callable `updateOrderStatus` + RTDB rules enforce strict customer/vendor/admin state machine and immutability of order items | **VERIFIED WORKING** (`SEC-05 & SEC-06` Emulator + Unit) |
| Paymob Webhook Verification | HTTP function `verifyPaymobWebhook` validates HMAC-SHA512 before marking payment status | **VERIFIED WORKING** (`SEC-06B` Emulator) |
| Admin Cloud Functions | `adminManageVendor`, `adminManageUser`, `adminVerifyPayment`, plus RTDB trigger `syncVendorRatingOnReview` | **IMPLEMENTED — NEEDS PROD VERIFICATION** (`adminVerifyPayment` verified in `SEC-05 & SEC-06`) |
| Production Rules & Functions Deploy | `.firebaserc` & `firebase.json` configured for `set-elkol`, not deployed to production without Firebase CLI login + approval | **BLOCKED BY EXTERNAL CREDENTIALS** (Firebase CLI Auth & Approval) |
| Admin Bootstrap Script | `functions/scripts/seedAdmin.js` operator CLI created | **BLOCKED BY EXTERNAL CREDENTIALS** (Service Account / Operator Execution) |

---

## 3. Customer Experience, Location & Ordering

| Feature | Current Implementation | Status |
| :--- | :--- | :--- |
| Theme & Bilingual RTL/LTR | `AppColors`, `BuildContextX` (`isDark`, `isAr`, `tr(ar, en)`), `theme_ext.dart` across customer, auth, vendor, and admin screens | **VERIFIED WORKING** (Widget Tests + Analyzer) |
| Home, Categories & Search | `home_screen.dart`, `search_screen.dart` (+ Drinks `cat-12` & Ramadan `cat-13` in `DemoDataService`), vendor search, category filter & recent queries | **VERIFIED WORKING** (Widget Tests) |
| Cart & Stock Guards | Persisted Hive `cart_box` in `customer_providers.dart`; rejects unavailable/soft-deleted meals; multi-vendor cart index support | **VERIFIED WORKING** (`marketplace_journey_test.dart`) |
| Favorites & Product Reviews | Fixed `favorites_screen.dart` against `allProductsProvider`; added `rate_review_screen.dart` wired to `/reviews/$productId` | **IMPLEMENTED — NEEDS PROD VERIFICATION** |
| Real Maps & GPS Addresses | `LocationService` (`geolocator`), `AddressMapPicker` (`flutter_map` + `latlong2` OpenStreetMap), `address_providers.dart` (`/addresses/$uid`), `addresses_screen.dart`, `add_edit_address_screen.dart` | **VERIFIED WORKING** (Compiled + Unit/Widget; Live GPS requires device QA) |
| Live Order Tracking Map | `live_tracking_map_widget.dart` migrated from static custom painter/hardcoded driver string to `flutter_map` | **IMPLEMENTED — NEEDS PROD VERIFICATION** |
| Checkout & Payments | Client `PaymentService` restricted to `pending`/`awaiting_verification` (never self-marks `paid`); wired to `createOrder` & `checkout_screen.dart` | **VERIFIED WORKING** (Emulator + Unit; Live Paymob keys needed for PSP) |
| Support Tickets & Notifications | `support_screen.dart` wired to `SupportService.createTicket` (demo fallback removed when empty); `notifications_screen.dart` updated | **IMPLEMENTED — NEEDS PROD VERIFICATION** |

---

## 4. Vendor & Admin Dashboards

| Feature | Current Implementation | Status |
| :--- | :--- | :--- |
| Vendor Product CRUD & Security | `vendor_products_screen.dart`, `add_edit_product_screen.dart` (contrast fixed in dark mode), soft delete (`is_deleted`), RTDB locks `vendor_id`, `price > 0`, and non-admin `is_featured` | **VERIFIED WORKING** (`SEC-07` Emulator + UI) |
| Vendor Orders & Multi-Vendor Index | `vendor_orders_screen.dart` queries `/vendor_orders/$uid` via `vendor_providers.dart`, enforces transitions + cancel reason dialog via `updateOrderStatus` | **VERIFIED WORKING** (Emulator + Analyzer) |
| Vendor Earnings & Storefront Profile | Real net earnings minus platform commission (fake `645`/`4850` fallback removed); `vendor_biz_profile_screen.dart` & `vendor_setup_screen.dart` (logo compression check, open/close, hours, map pin, theme/locale/logout) | **IMPLEMENTED — NEEDS PROD VERIFICATION** |
| Admin Dashboard (6 Real Modules) | `admin_dashboard_screen.dart` + `admin_providers.dart`: Overview KPIs, Vendor Approve/Suspend, Category CRUD & Product Moderation, Order/Promo CRUD & InstaPay/Vodafone Payment Verification, Customer Suspend & Support Tickets, Platform Settings & Banners | **IMPLEMENTED — NEEDS PROD VERIFICATION** |

---

## 5. Mobile Packaging & CI/CD

| Deliverable | Current Implementation | Status |
| :--- | :--- | :--- |
| Android Release APK & AAB | Built with AGP `8.6.0`, Kotlin `2.2.0`, R8 (`minifyEnabled true`, `shrinkResources true`) and ProGuard rules | **VERIFIED WORKING** (Compiled `SetElKol_v2.apk` 60.2 MB & `app-release.aab` 31.5 MB) |
| Play Store Release Signing | `build.gradle` reads `android/key.properties` when present; currently falls back to debug keystore because `android/key.properties` is absent | **BLOCKED BY EXTERNAL CREDENTIALS** |
| iOS Build & TestFlight Signing | `.github/workflows/build_ios.yml` hardened with `--dart-define` & `GOOGLE_MAPS_API_KEY` secret; requires macOS runner + Apple certificates | **BLOCKED BY EXTERNAL CREDENTIALS** |
