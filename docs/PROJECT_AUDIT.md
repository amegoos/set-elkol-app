# Set El Kol (ست الكل) — Comprehensive Project Discovery & Engineering Audit

**Audit Date:** 2026-11-29  
**Audited Commit:** `5e92c5f` (tag: `checkpoint-phase1-discovery`)  
**Repository:** `d:\set elkol app\set_elkol_app`  
**Primary Backend:** Firebase (`projectId: set-elkol`, RTDB: `https://set-elkol-default-rtdb.firebaseio.com`)  
**Flutter / Dart Toolchain:** Flutter 3.29.3 (stable), Dart 3.7.2, Java OpenJDK 17.0.20.1, Node.js v24.19.0

---

## 1. Executive Summary

The **Set El Kol** Flutter application has a clean visual foundation and Egyptian homemade-food marketplace branding, with basic customer browsing, vendor meal CRUD, cart/checkout, notifications, legal compliance screens, and unit tests compiling with zero analyzer issues (`26/26` baseline tests passing).

However, a deep file-by-file technical and security audit reveals **severe production blockers** across authentication, Firebase Realtime Database security rules, backend business logic, financial/payment verification, fake map/tracking data, stubbed customer address flows, and an un-integrated mock Admin Dashboard.

---

## 2. Architecture & Configuration Inventory

| Component | Current Implementation | Status |
|---|---|---|
| **App Entry & State** | `lib/main.dart`, Riverpod (`flutter_riverpod`), `SharedPreferences`, `Hive` (initialized, unused for cart) | PARTIALLY IMPLEMENTED |
| **Navigation** | `GoRouter` (`lib/core/routing/router.dart`) with customer/vendor `StatefulShellRoute` | PARTIALLY IMPLEMENTED |
| **Firebase Project** | `set-elkol` across `firebase_options.dart`, `google-services.json`, `GoogleService-Info.plist` | PARTIALLY IMPLEMENTED |
| **Firebase CLI / Deploy Config** | No `firebase.json`, no `.firebaserc`, no `functions/`, CLI not logged in | BROKEN / MISSING |
| **Database Used** | Firebase Realtime Database (`firebase_database ^11.3.1`) — Firestore & Storage not used | PARTIALLY IMPLEMENTED |
| **Security Rules** | `database.rules.json` present locally (42 lines), deployment unverified, contains critical flaws | BROKEN |
| **Android Build** | `com.setelkol.app`, `minSdk 23`, `targetSdk 34`, debug signing on release, `usesCleartextTraffic=true` | BROKEN (for store release) |
| **iOS Build** | `com.setelkol.app`, GitHub Actions unsigned IPA (`--no-codesign`), leftover Supabase scheme | PARTIALLY IMPLEMENTED |
| **Legacy Artifacts** | Parent `docs/database/0001..0007.sql` (Supabase), `.env.example` Supabase vars, `io.supabase.setelkol` deep link | TECHNICAL DEBT |

---

## 3. Feature-by-Feature Classification Matrix

Classification Criteria:
- **VERIFIED WORKING**: Inspected end-to-end and confirmed functional with real tests or verified runtime behavior.
- **IMPLEMENTED BUT NOT VERIFIED**: Implemented in code against Firebase, not yet runtime-tested end-to-end against Firebase/Emulator.
- **PARTIALLY IMPLEMENTED**: Exists in UI/code, missing critical real backend wiring, edge cases, persistence, or role/theme/localization support.
- **BROKEN**: Contains critical runtime, logic, security, or UX failures that violate requirements.
- **MISSING**: Required module, screen, backend rule, or integration does not exist yet.

### 3.1 Authentication & Authorization

| Feature | Classification | Evidence & Findings |
|---|---|---|
| Email/Password Sign In & Sign Up | IMPLEMENTED BUT NOT VERIFIED | `auth_provider.dart:323-404` uses Firebase Auth, writes `/profiles/$uid`, relies on unverified RTDB rule. |
| Password Reset | IMPLEMENTED BUT NOT VERIFIED | `forgot_password_screen.dart` calls `sendPasswordResetEmail`. Hardcoded light theme. |
| Google Sign-In | PARTIALLY IMPLEMENTED / BROKEN (Security) | Android uses `google_sign_in`; iOS uses `signInWithProvider`. On error, `auth_screen.dart:158-297` triggers **unauthenticated email-only login (`signInWithGoogleEmail`)** — **CRITICAL AUTH BYPASS**. |
| Apple Sign-In | PARTIALLY IMPLEMENTED / BROKEN (Security) | Falls back to `_showSocialEmailDialog(isApple: true)` -> `signInWithGoogleEmail()` with NO credential verification (**CRITICAL AUTH BYPASS**). |
| Phone OTP Sign-In | BROKEN (Security) | `auth_provider.dart:560-708` falls back on SMS region blocks to hardcoded `'123456'`/`'000000'` OTP & `_signInWithDirectPhone` without Firebase Auth! |
| Admin Detection & Access | BROKEN (Critical Vulnerability) | `isSetElKolAdminEmail()` checks regex substrings (`*setelkol*admin*`) client-side; `VendorDashboardScreen:38-46` exposes a **1-tap Admin Dashboard switch** (`signInAsDemo(UserRole.admin)`); `database.rules.json` lets any user write `role: "admin"` on `/profiles/$uid`! |
| Vendor Role Persistence | BROKEN | `auth_provider.dart:214` overrides existing DB `role` (`vendor`) back to `UserRole.customer` on every `_loadProfile` call! |
| Account Deletion (Apple 5.1.1) | PARTIALLY IMPLEMENTED | `auth_provider.dart:984-1017` silently swallows `requires-recent-login` from `currentUser.delete()` and leaves vendor/address/notification orphan nodes. |
| Role Selection Screen | PARTIALLY IMPLEMENTED | `role_select_screen.dart` exists; client writes `role` directly to RTDB without server control. Hardcoded light theme. |

### 3.2 Customer Application

| Feature | Classification | Evidence & Findings |
|---|---|---|
| Splash & Onboarding | VERIFIED WORKING | `splash_screen.dart` displays animated hero asset (`molokhia_hero.jpg`), checks auth & logout state cleanly. |
| Home Screen & Category Filter | PARTIALLY IMPLEMENTED | `home_screen.dart` has cache-first `AllProductsNotifier` + category filtering (`5e92c5f`), but lacks dynamic delivery address selector, real backend banners, personalized/recent sorting, and full bilingual `en` category names. |
| Food Categories Taxonomy | PARTIALLY IMPLEMENTED | `demo_data_service.dart:230-255` defines 11 static categories; RTDB `/categories` works if seeded, otherwise falls back to demo; missing Drinks, Ramadan Specials, active/inactive admin filtering. |
| Search & Discovery | PARTIALLY IMPLEMENTED | `search_screen.dart` searches name/description/category only — **misses vendor name**, lacks recent searches persistence, filters (price/dietary), sorting, and dark mode support. |
| Product Details | PARTIALLY IMPLEMENTED | `product_detail_screen.dart` displays photo, tags, price, description, quantity selector, favorites toggle. **Missing**: vendor info card/link, ingredients/allergens, reviews list, stock limit check, dark mode. |
| Vendor Detail Storefront | PARTIALLY IMPLEMENTED | `vendor_detail_screen.dart` shows vendor info, delivery/pickup chips, menu items. Hardcoded light mode, doesn't check `isActive`/`isOpen`/delivery coverage. |
| Favorites | BROKEN | `customer_providers.dart:432-450` matches favorite IDs **only against `demoData.products`**, failing for real Firebase meals! Also uses hardcoded light colors. |
| Cart Management | PARTIALLY IMPLEMENTED | `CartNotifier` supports multi-vendor items (`customer_providers.dart:89-166`). **Missing**: persistence across restarts, quantity upper bounds/stock checks, promo code UI, dark mode. |
| Checkout & Payments | BROKEN (Security & Missing Flow) | `checkout_screen.dart` calculates totals purely client-side, simulates a 1.4s fake Paymob bottom sheet, and **self-writes `payment_status: 'verified'` / `'paid'`** from client! No saved address picker, no promo input UI, no dark mode. |
| Order History & Live Tracking | BROKEN (Fake Tracking) | `customer_providers.dart:471` uses 1-time `.get()` instead of stream and falls back to fake `demoData.customerOrders` on empty; `order_tracking_screen.dart` + `live_tracking_map_widget.dart` display a **fake static Cairo vector map with a simulated moving motorcycle (`كابتن أحمد سعيد`, `01067322605`)** even without driver personnel or GPS coordinates, and ignores `cancelled` status! |
| Saved Addresses | MISSING (Stub Only) | `addresses_screen.dart` is a 20-line empty placeholder with a non-functional `'إضافة عنوان'` button; `RouteNames.addAddress` has no route in `router.dart`. |
| Support Screen | PARTIALLY IMPLEMENTED | `support_screen.dart` has Gmail/phone/WhatsApp links + FAQs (`dialog_test.dart` passes), **but `_sendTicket()` uses fake `Future.delayed` instead of calling `SupportService.createTicket()`**! Hardcoded light colors. |
| Legal & Privacy Policy Screen | VERIFIED WORKING | `legal_screen.dart` works with dark/light modes and 3 compliance tabs (`legal_screen_test.dart` passes). |
| Notifications Center | PARTIALLY IMPLEMENTED | `notifications_screen.dart` reads `/notifications/$uid` when authenticated, falls back to demo items, lacks mark-as-read interaction, dark mode, or FCM push setup. |
| Edit Profile & Reviews | MISSING | `RouteNames.editProfile` & `RouteNames.rateReview` exist as constants only — no screens or router entries. |

### 3.3 Vendor Application

| Feature | Classification | Evidence & Findings |
|---|---|---|
| Vendor Onboarding (`VendorSetupScreen`) | PARTIALLY IMPLEMENTED | Writes to `vendors/$userId`, requires real `auth.currentUser`, hardcoded light colors, no image upload. |
| Vendor Dashboard | BROKEN (Security) / PARTIALLY IMPLEMENTED | `vendor_dashboard_screen.dart` reads earnings & recent orders, **exposes Admin escalation button to any vendor**, uses light-only `Scaffold` background in parts, lacks quick links/toggles. |
| Meal Menu CRUD (`VendorProductsScreen` & `AddEditProductScreen`) | VERIFIED WORKING (Unit/Widget) | Add, Edit, Soft-Delete (`is_deleted`), preset/camera/gallery images, and ownership guards tested in `vendor_meal_crud_test.dart` (8 tests). Needs Ingredients/Allergens support, dark mode polish in `VendorProductsScreen`, and compressed base64 size/Storage limits. |
| Vendor Orders Management | PARTIALLY IMPLEMENTED | `vendor_orders_screen.dart` shows order items & updates status in RTDB. **Gaps**: `orderByChild('vendor_id')` misses secondary vendors in multi-vendor orders; no state transition validation; no rejection reason capture; falls back to fake `demoData.vendorOrders` when a real vendor has 0 orders! |
| Vendor Earnings | BROKEN (Data Fallback) / PARTIALLY IMPLEMENTED | `vendor_earnings_screen.dart` & `vendorEarningsProvider` fall back to fake `645 / 4850 EGP` for a new vendor with 0 orders, ignore commission deduction, and use hardcoded light theme. |
| Vendor Store Profile | PARTIALLY IMPLEMENTED | `vendor_biz_profile_screen.dart` edits name/desc/gov/area/delivery fee. Missing store logo/cover upload, business hours (`open/close`), and dark mode support. |

### 3.4 Admin Dashboard

| Feature | Classification | Evidence & Findings |
|---|---|---|
| Overview KPIs | BROKEN (Fake Mock Data) | `admin_dashboard_screen.dart:41-230` displays hardcoded `'142 عميل'`, `'38 متصل'`, `'48,500 ج.م'` and reads only `DemoDataService`. |
| Customer Management | MISSING | No customer list, search, status management, or support ticket resolution UI. |
| Vendor Management | PARTIALLY IMPLEMENTED (Read-Only Demo) | Shows `demoData.vendors` cards only — cannot approve/verify/suspend vendors or view real RTDB vendors. |
| Product & Category Management | PARTIALLY IMPLEMENTED / MISSING | Shows `demoData.rawProducts` read-only list; NO category CRUD UI (despite `CategoryModel` & DB rules), NO moderation/feature toggles. |
| Order & Payment Management | PARTIALLY IMPLEMENTED (Read-Only Demo) | Shows `demoData.vendorOrders` read-only; cannot filter, inspect details, verify InstaPay/Vodafone Cash receipts, cancel/dispute, or manage promo codes (even though `PromoService` has Admin CRUD!). |
| Platform Settings | MISSING (UI) | `AppSettingsService` exists in `lib/core/services/`, zero Admin UI controls for delivery fees, commissions, maintenance mode, or banners. |

### 3.5 Security, Secrets, & Platform Readiness

| Area | Severity / Status | Evidence |
|---|---|---|
| Authentication Bypass (`signInWithGoogleEmail`, `123456` OTP, `signInAsDemo(admin)`) | **CRITICAL** | `auth_provider.dart`, `auth_screen.dart`, `vendor_dashboard_screen.dart` |
| RTDB Privilege Escalation (`profiles/$uid` write `role`/`verified`, public PII `.read: true`) | **CRITICAL** | `database.rules.json:20-30` |
| RTDB Unrestricted Order Write & Read (`orders`: `.read: auth != null`, `.write: auth != null`) | **CRITICAL** | `database.rules.json:14-19` |
| Client-Side Payment & Price Trust (`total_amount`, `payment_status: 'verified'`) | **CRITICAL** | `checkout_screen.dart:168-193`, `payment_service.dart:54,77-80` |
| Product Ownership Mutability (`vendor_id` changeable on update) | **HIGH** | `database.rules.json:10` |
| Google Maps API Key Committed & `.env` Bundled in Client Binary | **HIGH** | `AndroidManifest.xml:40`, `build_ios.yml:32`, `pubspec.yaml:89` |
| Cleartext HTTP Enabled (`usesCleartextTraffic="true"`) | **HIGH** | `android/app/src/main/AndroidManifest.xml:35` |
| Android Release Signed with Debug Keystore & No ProGuard | **CRITICAL (Release Blocker)** | `android/app/build.gradle:53-58` |
| Firebase Security Rules Deployment Unverified (No `firebase.json`, CLI unauthenticated) | **HIGH** | Workspace check via `firebase-tools 15.37.0` |
| Missing Server-Side Logic (Cloud Functions & Admin Claims) | **HIGH** | No `functions/` directory exists |
