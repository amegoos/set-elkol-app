# Set El Kol (ست الكل) — Engineering Transformation Changelog

**Target Release:** `1.0.1+2`  
**Date:** November 30, 2026

---

## Security & Authentication Hardening
- **Removed authentication bypasses:** Deleted `isSetElKolAdminEmail()`, `_signInWithDirectPhone()`, `signInWithGoogleEmail()`, test SMS `'123456'` fallback/prefill, and `'requires_google_email'` / `'requires_apple_email'` client dialogs across `auth_provider.dart`, `auth_screen.dart`, `phone_login_screen.dart`, and `phone_otp_screen.dart`.
- **True role-based access control:** Replaced client email admin checks with `_resolveIsAdmin()` inspecting Firebase ID token custom claims (`admin == true`) and `/admins/$uid == true`; preserved real `vendor` role in `_loadProfile()`; blocked suspended accounts (`isSuspended`); strengthened `/admin` and `/vendor-dashboard` route guards in `router.dart`; removed the 1-tap Admin switch button from `vendor_dashboard_screen.dart`.
- **Debug-only demo guard:** Gated `signInAsDemo` strictly behind `kDebugMode && AppConfig.enableDemoAuth && role != UserRole.admin` with `enableDemoAuth = false` by default (`lib/core/config/app_config.dart`).
- **Safe account deletion:** Updated `deleteAccount()` to handle `requires-recent-login` cleanly and purge user-owned data.
- **Secret & transport hygiene:** Stopped bundling `.env` as an asset in `pubspec.yaml` and removed runtime `flutter_dotenv` loading from `lib/main.dart`; switched runtime flags to `--dart-define`; added `android/app/src/main/res/xml/network_security_config.xml` disabling cleartext HTTP in release; replaced exposed Google Maps key in `AndroidManifest.xml` and `.github/workflows/build_ios.yml` with `${MAPS_API_KEY}` / GitHub Secrets; removed legacy `io.supabase.setelkol` schemes from `AndroidManifest.xml` and `ios/Runner/Info.plist`.

## Firebase Realtime Database Rules & Cloud Functions
- **Hardened `database.rules.json`:**
  - Enforced fail-closed root rules and strict PII/privilege scoping on `/admins/$uid`, `/profiles/$uid`, `/vendors/$vendorId`, `/vendors_private/$vendorId`, `/products/$productId`, `/orders/$orderId`, and `/vendor_orders/$vendorId/$orderId`.
  - Blocked clients from modifying protected flags (`is_admin`, `is_suspended`, `verified`, `role='admin'`, vendor `is_verified`/`is_active`, product `vendor_id`/`is_featured`, soft-deleted products, order `items` snapshots, or direct `paid` transitions).
  - Added rules for `categories`, `banners`, `addresses`, `favorites`, `reviews`, `promo_codes`, `promo_code_usage`, `payment_transactions`, `support_tickets`, `support_messages`, `notifications`, and `app_settings`.
- **Implemented TypeScript Cloud Functions (`functions/`):**
  - `createOrder`, `updateOrderStatus`, `verifyPaymobWebhook` (HMAC-SHA512), `adminManageVendor`, `adminManageUser`, `adminVerifyPayment`, `syncVendorRatingOnReview`, plus pure `orderLogic.ts` and `functions/scripts/seedAdmin.js`.
  - Added `.firebaserc` & `firebase.json` targeting `set-elkol` with local emulator ports (`auth:19099`, `functions:15001`, `database:19000`, `hub:14400`, `logging:14500`).

## Customer Experience, Maps & UI/UX
- **Real GPS & OpenStreetMap integration:** Added `geolocator` (`14.0.2`), `flutter_map` (`8.3.2`), and `latlong2` (`0.10.1`); built `LocationService`, interactive `AddressMapPicker`, `/addresses/$uid` RTDB CRUD (`address_providers.dart`, `addresses_screen.dart`, `add_edit_address_screen.dart`), and replaced the static custom-painter tracking canvas and hardcoded driver name in `live_tracking_map_widget.dart` with real `flutter_map`.
- **Dark mode & bilingual RTL/LTR parity:** Expanded `AppColors`, `AppTypography` (`priceTag`), `AppStrings`, `BuildContextX` (`isDark`, `isAr`, safe widget-test fallbacks, `tr(ar, en)`), and `theme_ext.dart` across Auth, Customer, Vendor, and Admin UIs (fixing dark card contrast issues and phone screen overflow).
- **Ordering, cart & catalog accuracy:** Added Hive persistence (`cart_box`, `search_history_box`) with unavailable/deleted meal checks; fixed Favorites lookup against `allProductsProvider`; added Drinks (`cat-12`) & Ramadan (`cat-13`) categories; removed hardcoded fake fallback orders/tickets on empty streams; added `edit_profile_screen.dart` and `rate_review_screen.dart` (`/reviews/$productId`); wired `SupportService.createTicket`; restricted client payment creation in `PaymentService` to `pending` / `awaiting_verification`.

## Vendor & Admin Dashboards
- **Vendor operations:** Switched vendor order lookup to `/vendor_orders/$uid` for multi-vendor correctness; added strict transition validation and cancel reason modal calling `updateOrderStatus`; removed hardcoded fake earnings (`645`/`4850`) in favor of real net earnings minus platform commission; upgraded `vendor_biz_profile_screen.dart` and `vendor_setup_screen.dart`; fixed dark-mode legibility in `add_edit_product_screen.dart`.
- **Full Admin Dashboard (`admin_dashboard_screen.dart` + `admin_providers.dart`):** Implemented 6 real Firebase-backed management views: Overview KPIs, Vendor Approval/Suspension, Category CRUD & Product Moderation, Order/Promo CRUD & InstaPay/Vodafone Cash Payment Verification, Customer Moderation & Support Tickets, and Platform Settings & Banners.

## Android Build System, Packaging & QA
- **Build toolchain & R8 optimization:** Updated AGP to `8.6.0`, Kotlin to `2.2.0` (`android/settings.gradle`), disabled cross-drive incremental cache bug on Windows (`kotlin.incremental=false` in `android/gradle.properties`), increased Gradle heap (`-Xmx3072m`), enabled R8 minification & resource shrinking (`android/app/build.gradle`), and configured `android/app/proguard-rules.pro` (`-dontwarn com.google.android.play.core.**`).
- **Release outputs:** Compiled `SetElKol_v2.apk` (60.2 MB) and `app-release.aab` (31.5 MB).
- **Automated testing:** Added `test/unit/security_regression_test.dart`, `test/widget/marketplace_journey_test.dart`, `functions/test/orderLogic.test.mjs`, and `functions/test/emulator_security.test.mjs`. Verified `flutter analyze` (0 issues), `flutter test` (37/37), `npm run test:unit` (3/3), and `npm run test:emulator` (5/5).
