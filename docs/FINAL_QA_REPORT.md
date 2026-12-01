# Set El Kol (ست الكل) — Phase 12 Final End-to-End QA Report

**QA Date:** December 1, 2026 (`2026-12-01`)  
**Workspace:** `d:\set elkol app\set_elkol_app` (`version: 1.0.1+2`, package `com.setelkol.app`)  
**Target Firebase Project:** `set-elkol` (`https://set-elkol-default-rtdb.firebaseio.com`)

> Legend: **PASS** = verified with direct runtime/automated/build execution; **FAIL** = verified broken during QA (fixed if noted, otherwise open); **NOT TESTED** = cannot be verified in this environment (explained transparently).

---

## Executive Summary

During Phase 12 execution, running the release build on a live Android emulator (`emulator-5554`) and executing an expanded automated UI/UX & security test matrix uncovered **critical runtime bugs** that were fixed and re-verified before closing:
1. **Vendor Dashboard ANR Loop (Fixed & Verified):** `vendorOrdersListProvider` and `myProductsProvider` used `.onValue.listen((_) => ref.invalidateSelf())` inside `FutureProvider`, causing an endless main-thread RTDB query loop (`ست الكل isn't responding` captured in `logcat` & screenshot). Both providers were converted to `StreamProvider` with `StreamController` and `onError` guards; re-tested cleanly on `emulator-5554` (`PID 8000`) with zero ANRs.
2. **Paymob Webhook Idempotency, Amount Integrity & Refund Gaps (Fixed & Verified):** Hardened `verifyPaymobWebhook` (`functions/src/index.ts`) to check order existence, validate currency (`EGP`) & `amount_cents`, persist `payment_transactions/paymob_<txId>` idempotently (`duplicate: true` on replays), process `is_refunded`/`is_voided` -> `refunded`, and block stale failure downgrades.
3. **SupportScreen Button Layout Crash & 15+ Narrow-Screen Overflows (Fixed & Verified):** Fixed `OutlinedButton.icon` infinite-width constraint error in `support_screen.dart:294` (triggered by `AppTheme.outlinedButtonTheme` default `Size(double.infinity, 48)` inside `Row`), fixed `ProfileScreen` provider lookup (`currentProfileProvider`), and fixed `RenderFlex` overflows across `app_button.dart`, `auth_screen.dart`, `role_select_screen.dart`, `address_map_picker.dart`, `home_screen.dart`, `cart_screen.dart`, `checkout_screen.dart`, `orders_screen.dart`, `add_edit_address_screen.dart`, `add_edit_product_screen.dart`, `vendor_orders_screen.dart`, `vendor_earnings_screen.dart`, `vendor_biz_profile_screen.dart`, `vendor_setup_screen.dart`, and `admin_dashboard_screen.dart`.
4. **iOS Bundle Identifier & Deployment Target Mismatch (Fixed):** Aligned `ios/Runner.xcodeproj/project.pbxproj` (`com.setelkol.app`, `IPHONEOS_DEPLOYMENT_TARGET = 13.0`) to match `Info.plist`, `GoogleService-Info.plist`, and `ios/Podfile`.

---

## Step-by-Step Verification Matrix

### Step 1 — Android Release & Emulator Execution

| Check | Status | Evidence / Output |
| :--- | :--- | :--- |
| Flutter static analysis (`flutter analyze`) | **PASS** | `No issues found! (ran in 46.2s)` (`task-7876`) |
| Release APK build with R8 (`flutter build apk --release`) | **PASS** | `app-release.apk` & `SetElKol_v2.apk` = `63,203,455` bytes (60.3 MB), `12/1/2026 12:07:48 AM` (`assembleRelease` 207.8s, tree-shaken MaterialIcons by 98.6%) |
| Release AAB build with R8 (`flutter build appbundle --release`) | **PASS** | `app-release.aab` = `33,070,451` bytes (31.5 MB), `12/1/2026 12:08:21 AM` (`bundleRelease` 25.2s) |
| APK metadata (`aapt2 dump badging`) | **PASS** | `package: name='com.setelkol.app' versionCode='2' versionName='1.0.1'`, `sdkVersion:'23'`, `targetSdkVersion:'34'`, `compileSdkVersion:'35'`, `application-label:'ست الكل'` |
| APK production Play Store signing (`apksigner verify`) | **FAIL (Blocker)** | `android/key.properties` absent; `apksigner` confirms `CN=Android Debug` (`SHA-1: 2c94...c0`). Not cleared for Play Store upload without release keystore. |
| Emulator install, startup & UI stability (`emulator-5554`) | **PASS** | Rebuilt `SetElKol_v2.apk` installed cleanly (`Performing Streamed Install -> Success`), launched `MainActivity` (`PID 8000`), restored Firebase Auth session (`uid=10S95kG8IZg1cYgoe0IyGcF6dKv2`), routed to `/home`, zero `[core/duplicate-app]` errors, zero ANR/crashes, visually verified home feed screenshot |
| Physical real Android device install & two-device sync | **NOT TESTED** | Only `emulator-5554` connected via `adb devices`; no physical Android hardware attached |

### Step 2 — Complete Customer Journey

| Area | Status | Evidence |
| :--- | :--- | :--- |
| Registration & Login (`AuthScreen`, `PhoneLoginScreen`, `RoleSelectScreen`, `ForgotPasswordScreen`, Auth state transitions & validators) | **PASS** | `auth_state_test.dart` (7 tests), `validators_test.dart` (7 tests), `marketplace_journey_test.dart`, & `phase12_qa_matrix_test.dart` (all 4 theme/locale/size variants); live Firebase Auth sign-in verified in `emulator-5554` logs |
| Home & Categories (`HomeScreen`, Drinks/Ramadan categories, banners) | **PASS** | Rendered cleanly in `phase12_qa_matrix_test.dart` (`4/4` matrix variants) & live on `emulator-5554` |
| Search & Filters (`SearchScreen`) | **PASS** | Rendered with populated results across all `4` theme/locale/size variants |
| Meal Details & Vendor Kitchen Details (`ProductDetailScreen`, `VendorDetailScreen`) | **PASS** | Rendered cleanly across all `4` matrix variants |
| Favorites (`FavoritesScreen`) | **PASS** | Rendered populated & empty states across Dark/Light & AR/EN |
| Addresses & Map Pin Selection (`AddressesScreen`, `AddEditAddressScreen`, `AddressMapPicker`, `LocationService`) | **PASS** | `LocationService` Haversine & zone checks passed (`security_regression_test.dart`); map screens passed all `4` matrix variants (`flutter_map` + OSM mock) |
| Cart & Checkout (`CartScreen`, `CheckoutScreen`, Cart stock & deletion guards) | **PASS** | Hive persistence, deleted/out-of-stock rejection tested in `vendor_meal_crud_test.dart` & `security_regression_test.dart`; UI rendered across all `4` matrix variants |
| Promo Codes (Client + Server calculation) | **PASS** | Caps, min order, expiry, usage limits passed in `functions/test/orderLogic.test.mjs` (`3/3`) & live `createOrder` callable (`SEC-05 & SEC-06`) |
| Order Creation (`createOrder` Callable + RTDB snapshot) | **PASS** | Server-side calculation & immutable item snapshot passed in Firebase Emulator (`SEC-05 & SEC-06`) |
| Order Tracking (`OrdersScreen`, `OrderModel`) | **PASS** | `OrdersScreen` rendered across all `4` variants; `OrderModel` tested in `security_regression_test.dart` (Live map movement against prod RTDB **NOT TESTED** live) |
| Reviews & Notifications (`RateReviewScreen`, `NotificationsScreen`) | **PASS** | Screens rendered across all `4` variants (`syncVendorRatingOnReview` Cloud Function verified loaded; E2E RTDB write **NOT TESTED** live) |

### Step 3 — Complete Vendor Journey

| Area | Status | Evidence |
| :--- | :--- | :--- |
| Vendor Auth, Dashboard & Setup (`VendorDashboardScreen`, `VendorSetupScreen`, `VendorBizProfileScreen`) | **PASS** | Route guards tested (`auth_state_test.dart`), zero Admin privilege leak (`marketplace_journey_test.dart`), rendered across all `4` variants after fixing `vendor_providers.dart` ANR loop & dropdown overflow |
| Product CRUD, Availability & Soft Delete (`VendorProductsScreen`, `AddEditProductScreen`) | **PASS** | `vendor_meal_crud_test.dart` (8 tests: add, edit, delete, order preservation, cart guard, edit/delete UI, cross-vendor denial) + `SEC-07` Emulator rules + `4/4` UI variants |
| Vendor Order Reception, Accept/Reject, Status Updates & Earnings (`VendorOrdersScreen`, `VendorEarningsScreen`) | **PASS** | Multi-vendor `/vendor_orders/$uid` & `updateOrderStatus` state machine verified in `orderLogic.test.mjs` & `SEC-05 & SEC-06` Emulator; screens passed all `4` UI variants |
| Image Upload against live device Gallery/Camera | **NOT TESTED** | Base64 compression size checks audited; interactive device Camera/Gallery picker flow requires physical device QA |

### Step 4 — Admin Dashboard (All 6 Sections)

| Section / Tab | Status | Evidence |
| :--- | :--- | :--- |
| Overview KPIs & Alerts, Vendors Approve/Suspend, Categories & Meal Moderation, Orders/Promos/Payment Verification, Users & Support Tickets, Settings & Banners (`AdminDashboardScreen`) | **PASS (UI + Providers)** | `phase12_qa_matrix_test.dart` tapped & verified all 6 `Tab` views across Arabic RTL (`320x568`, `390x844`) & English LTR (`320x568`, `412x915`), Light & Dark themes with zero overflow/exceptions; `adminVerifyPayment` & `isAdminUser` verified in Emulator (`SEC-05 & SEC-06`); live production mutation against `set-elkol` **NOT TESTED** |

### Step 5 — Firebase Security (Database & Storage Rules)

| Check | Status | Evidence |
| :--- | :--- | :--- |
| RTDB Rules via Firebase Emulator Suite (`auth`, `database`, `functions`) | **PASS** | `npm run test:emulator` (`FUNCTIONS_DISCOVERY_TIMEOUT=30`, `PAYMOB_HMAC_SECRET=paymob_sandbox_test_secret`): **5 / 5 passed** (`SEC-04`, `SEC-07`, `SEC-05 & SEC-06`, `SEC-06B` covering privilege escalation, PII privacy, vendor ownership, `is_featured`, `vendors_private`, `app_settings`, immutable order items, status state machine) |
| Firebase Storage Rules (`storage.rules`) | **NOT TESTED / N/A** | `git grep firebase_storage` confirms Firebase Storage SDK is not used (`images` stored inline/URLs in RTDB); no `storage.rules` configured in repo |
| Production `database.rules.json` Deployment Check | **NOT TESTED** | Local `firebase-tools` unauthenticated; live emulator-5554 logcat confirmed existing production DB still lacked `.indexOn: "vendor_id"` / `"customer_id"` on `/orders` — rules must be deployed with approval |

### Step 6 — Payment Verification (Sandbox & Provider Flows)

| Check | Status | Evidence |
| :--- | :--- | :--- |
| Server Price / Promo Integrity (`createOrder`) | **PASS** | Client cannot tamper item price or total; rejected deleted products (`SEC-05 & SEC-06` Emulator) |
| Client Payment Self-Verification Blocked | **PASS** | Both customer & vendor attempts to write `payment_status = "verified"` or `"refunded"` directly to RTDB rejected with HTTP `401` (`SEC-05 & SEC-06`) |
| Paymob HMAC-SHA512 Sandbox Callback, Tampered Amount, Duplicate Callback & Refund Handling (`verifyPaymobWebhook`) | **PASS (Emulator Sandbox)** | `SEC-06B` verified: forged callback rejected (`401`), tampered `amount_cents` rejected (`400`), valid HMAC marks `verified` & logs `payment_transactions/paymob_<id>`, duplicate replay returns `duplicate: true`, refund marks `refunded` and blocks stale replay downgrade |
| Live Paymob PSP / InstaPay End-to-End Real Money Flow | **NOT TESTED** | Live Paymob API keys, webhook registration, and production merchant credentials are external to this repo |

### Step 7 — iOS Readiness

| Check | Status | Evidence |
| :--- | :--- | :--- |
| `Info.plist`, `GoogleService-Info.plist`, `Podfile`, `project.pbxproj`, CI workflow (`.github/workflows/build_ios.yml`) | **PASS (Config Aligned)** | Fixed bundle ID mismatch in `project.pbxproj` (`com.setelkol.setElkolApp` -> `com.setelkol.app`) and `IPHONEOS_DEPLOYMENT_TARGET` (`12.0` -> `13.0`); verified `CAMERA`/`PHOTO`/`LOCATION` permissions & URL schemes |
| Native IPA Compile & Xcode Release Signing | **NOT TESTED (Blocked)** | Windows workstation lacks macOS / Xcode; `.ipa` build requires macOS CI runner + Apple Distribution certificates & provisioning profiles |

### Step 8 — Final UI/UX Matrix (`test/widget/phase12_qa_matrix_test.dart`)

| Variant Tested (27+ Screens + All 6 Admin Tabs) | Status | Outcome |
| :--- | :--- | :--- |
| Arabic RTL Light (`320x568`) | **PASS** | `0` exceptions, `0` RenderFlex overflows |
| Arabic RTL Dark (`390x844`) | **PASS** | `0` exceptions, `0` RenderFlex overflows |
| English LTR Dark (`320x568`) | **PASS** | `0` exceptions, `0` RenderFlex overflows |
| English LTR Light (`412x915`) | **PASS** | `0` exceptions, `0` RenderFlex overflows |
| Full `flutter test` suite | **PASS** | `53 / 53` tests passed (`00:23`) |
| Functions unit tests (`npm run test:unit`) | **PASS** | `3 / 3` passed (`221.36ms`) |

---

## Final Artifact Paths

- APK (Release Build): `d:\set elkol app\set_elkol_app\build\app\outputs\flutter-apk\SetElKol_v2.apk` (`63,203,455` bytes, `2026-12-01 00:07:48`)
- APK (Latest Builds Copy): `d:\set elkol app\LATEST_BUILDS\SetElKol_v2.apk` (`63,203,455` bytes, `2026-12-01 00:07:48`)
- APK (`app-release.apk`): `d:\set elkol app\set_elkol_app\build\app\outputs\flutter-apk\app-release.apk` (`63,203,455` bytes, `2026-12-01 00:07:48`)
- Android App Bundle: `d:\set elkol app\set_elkol_app\build\app\outputs\bundle\release\app-release.aab` (`33,070,451` bytes, `2026-12-01 00:08:21`)
