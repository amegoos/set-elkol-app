# Set El Kol (ست الكل) — System Architecture Specification

**Version:** 2.0 Architecture Target  
**Primary Backend:** Firebase (`projectId: set-elkol`)  
**Client Stack:** Flutter 3.29+ / Dart 3.7+ (Android & iOS)

---

## 1. High-Level Architecture

Set El Kol is a multi-role homemade food marketplace connecting **Customers**, **Home Cooks / Vendors**, and **Platform Administrators**.

```
+-------------------------------------------------------------------+
|                     Flutter Client (Android / iOS)                 |
|  +--------------+  +--------------+  +--------------------------+ |
|  | Customer App |  |  Vendor App  |  |     Admin Dashboard      | |
|  +--------------+  +--------------+  +--------------------------+ |
|         |                 |                        |              |
|  +--------------------------------------------------------------+ |
|  | Riverpod State + GoRouter (Role-Gated) + Theme/RTL (ar/en)   | |
|  +--------------------------------------------------------------+ |
|  | Offline/Cache Layer: Hive + SharedPreferences + CachedImages | |
|  | Location Layer: Geolocator + FlutterMap (OSM) + Haversine    | |
|  +--------------------------------------------------------------+ |
+----------------|---------------------------|----------------------+
                 | Firebase Auth + SDK       | HTTPS Callable / Webhook
                 v                           v
+-----------------------------------+  +----------------------------+
|   Firebase Realtime Database      |  |  Firebase Cloud Functions  |
|  - Strict Role & Ownership Rules  |  |  - createOrder (server calc)|
|  - Immutable Snapshot Enforcement |  |  - updateOrderStatus       |
|  - Server-Side Indexes (.indexOn) |  |  - verifyPaymentWebhook    |
|  - PII Isolation (vendors_private)|  |  - adminManageVendor/User  |
+-----------------------------------+  |  - syncVendorRating        |
                 ^                     +----------------------------+
                 |
       +-------------------+
       |  Firebase Auth    |
       |  - Email/Pass     |
       |  - Phone OTP      |
       |  - Google / Apple |
       |  - Custom Claims  |
       +-------------------+
```

---

## 2. Clean Feature-First Folder Structure

```text
lib/
+-- main.dart                              # App bootstrap (Hive, Firebase, SharedPreferences)
+-- core/
|   +-- config/
|   |   +-- app_config.dart                # Compile-time (--dart-define) env config (no bundled secrets)
|   |   +-- firebase_options.dart          # Generated Firebase options (set-elkol)
|   +-- constants/                         # AppConstants, RouteNames, StorageKeys
|   +-- data/                              # Demo fixtures (strictly opt-in/offline fallback for guest browse)
|   +-- domain/entities/                   # Typed immutable domain models (UserProfile, Product, Order, Address...)
|   +-- extensions/                        # BuildContext ThemeExt & localization helpers
|   +-- localization/                      # AppStrings (full Arabic RTL + English LTR parity)
|   +-- network/                           # Firebase Auth, RTDB & Cloud Functions Riverpod providers
|   +-- routing/                           # GoRouter configuration with server-verified role redirects
|   +-- services/                          # LocationService, PaymentService, PromoService, SupportService, AppSettingsService
|   +-- theme/                             # AppTheme (lightTheme, darkTheme), AppTypography, ThemeNotifier
|   +-- utils/                             # Validators, Distance/Haversine, Image compression helpers
|   +-- widgets/                           # Shared responsive/themed UI components (AppButton, AppSmartImage, MapPicker)
+-- features/
    +-- auth/                              # Firebase Auth (Email, Phone OTP, Google, Apple), ForgotPassword, RoleSelect
    +-- customer/                          # Home, Search, Categories, Product/Vendor Detail, Cart, Checkout, Addresses, Tracking, Favorites, Profile, EditProfile, RateReview, Support, Legal
    +-- vendor/                            # Vendor Onboarding, Dashboard, Menu CRUD, Orders State Machine, Net Earnings, Store Profile & Hours
    +-- admin/                             # Live KPI Overview, Vendor Approval/Suspend, Customer & Support Management, Product/Category CRUD, Orders/Payments/Promos, Settings & Banners
    +-- notifications/                     # Real-time user notifications & read receipts
```

---

## 3. State Management & Data Synchronization

1. **Authentication (`authProvider`)**:
   - Listens to `FirebaseAuth.instance.authStateChanges()`.
   - Resolves role securely from server state:
     1. Checks Firebase ID token custom claims (`admin == true`) OR RTDB `/admins/$uid == true`.
     2. Reads `/profiles/$uid/role` (`vendor` or `customer`), **never overwriting** an existing `vendor` role back to `customer`.
     3. Also checks `/vendors/$uid` existence if a vendor hasn't lost ownership.
2. **Real-Time Streams vs Cache-First Providers**:
   - **Customer Catalog (`allProductsProvider`, `vendorsProvider`, `categoriesProvider`, `bannersProvider`)**: Hydrates quickly from memory/prefs cache for fast startup and subscribes cleanly to RTDB `.onValue` updates.
   - **Orders (`customerOrdersProvider`, `vendorOrdersProvider`, `adminOrdersProvider`)**: Stream directly from Firebase RTDB `.onValue` filtered by indexed queries (`customer_id`, `vendor_id` + multi-vendor `vendor_ids/$vendorId == true`). Authenticated users with zero orders receive an **empty list `[]`**, never fake demo orders.
   - **Cart (`cartProvider`)**: Persisted in `SharedPreferences`/Hive per session, validates stock & product availability against `allProductsProvider`, calculates local UI preview only while **authoritative pricing, delivery fee, and promo discount** happen server-side on order creation.

---

## 4. Navigation & Role-Based Guarding

- `GoRouter` enforces role boundaries in `redirect`:
  - Unauthenticated users cannot enter `/checkout`, `/orders`, `/addresses`, `/favorites`, `/vendor/*`, or `/admin`.
  - Guest browsing is explicitly limited to public customer discovery routes (`/home`, `/search`, `/product/*`, `/vendor-detail/*`, `/cart`, `/support`, `/legal`) with an explicit prompt to sign in before checkout or saving personal data.
  - `/vendor/*` is accessible only when `profile.role == UserRole.vendor || profile.role == UserRole.admin`.
  - `/admin` is accessible **only** when `profile.role == UserRole.admin` verified from `/admins/$uid` or Firebase custom claim `admin == true`.

---

## 5. Theme & Localization Architecture

- **Theme**: `AppTheme` defines complete Material 3 `lightTheme` and `darkTheme`. All screens use `Theme.of(context).colorScheme` / `ScaffoldMessenger` / semantic `ThemeExt` colors (`cardColor`, `surfaceSubtle`, `borderColor`, `textPrimary`, `textSecondary`) rather than `Colors.white` or `Color(0xFF...)` hardcoded light hex values.
- **Localization**: `LocaleNotifier` switches cleanly between `Locale('ar')` (`Directionality.rtl`) and `Locale('en')` (`Directionality.ltr`). Navigation, labels, categories, order statuses, validation errors, and empty states use `AppStrings.tr(key, lang)` across Customer, Vendor, and Admin modules.

---

## 6. Security & Backend Boundary Design

- **Client Never Trusted for Money or Privileges**:
  - Clients submit item `{product_id, quantity}` and optional `{promo_code, payment_method, payment_reference}` to Firebase Cloud Function `createOrder` (or guarded RTDB write fallback only when price matches `/products/$id/price` in rules).
  - Clients can **never** set `payment_status = 'verified'` or `'paid'`.
  - Clients can **never** write `is_admin`, `role = 'admin'`, `verified`, `suspended`, or `vendor_id` privilege fields on `/profiles/$uid`.
  - Order transitions are validated both in **RTDB Security Rules** and **Cloud Functions (`updateOrderStatus`)**.
