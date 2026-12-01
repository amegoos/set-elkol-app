# Set El Kol (ست الكل) — Architectural Decision Records (ADRs)

---

## ADR-001: Firebase Remains the Sole Backend (`set-elkol`)

- **Context:** Legacy documentation in the parent repository (`../docs/database/*.sql`, `.env.example`, and an `io.supabase.setelkol` URL scheme in `Info.plist`) reflects an abandoned Supabase prototype, while the Flutter app actively runs against Firebase (`set-elkol` Auth + RTDB).
- **Decision:** Keep Firebase (`Auth`, `Realtime Database`, and new `Cloud Functions`) as the single authoritative backend. Remove dead Supabase URL schemes/config placeholders while preserving existing tested method names (`AppValidators.formatEgyptianPhoneForSupabase` kept with a deprecation note if tested by `validators_test.dart`).
- **Consequences:** Single authentication authority, unified RTDB rules, lower operational overhead.

---

## ADR-002: Hybrid Interactive Maps (`flutter_map` + `geolocator` + Conditional Google Maps)

- **Context:** The existing `LiveTrackingMapWidget` used a fake static Cairo vector painter and simulated moving bike (`كابتن أحمد سعيد`), while `Google Maps` SDK requires active billing and API key restrictions not yet completed by the project owner.
- **Decision:** Implement real GPS location services via `geolocator` and real interactive OpenStreetMap map views via `flutter_map` + `latlong2` (which work immediately without billing dependencies) alongside clean `MAPS_API_KEY` secret placeholder wiring for native Android/iOS Maps metadata. Real courier telemetry (`driver_location`) is rendered **only** when live driver GPS coordinates exist on the order record; otherwise, honest static vendor-to-delivery pins + Haversine distance + estimated delivery fee/ETA are shown.
- **Consequences:** Zero fake location/captain telemetry, full real interactive map picker for customer addresses & vendor kitchens.

---

## ADR-003: Server-Side Cloud Functions + Fail-Safe RTDB Rules

- **Context:** Client apps previously calculated prices, applied promo discounts, and self-verified InstaPay/Paymob transactions in RTDB directly.
- **Decision:** Implement TypeScript Cloud Functions (`functions/`) for `createOrder`, `updateOrderStatus`, `verifyPaymentCallback`, `adminManageVendor`, `adminManageUser`, `adminVerifyPayment`, and `syncVendorRating`, backed by hardened `database.rules.json` rules that deny tampered prices, tampered `vendor_id`, unauthorized role escalation, and client-side `payment_status = 'verified'`.
- **Consequences:** Financial integrity and RBAC enforced independently of client binary tampering; client falls back cleanly on RTDB createOrder ONLY as `pending` payment status if Functions aren't deployed yet on Spark plan, while still blocked from setting `'verified'` or invalid totals by RTDB rules!

---

## ADR-004: Strict Role Verification & Preservation of Vendor Role

- **Context:** `AuthNotifier._loadProfile` previously forced non-admin emails to `UserRole.customer`, erasing real vendors' roles on reload, while `isSetElKolAdminEmail()` inferred admin access from email substrings.
- **Decision:** Verify `admin` role strictly via Firebase custom token claim `admin == true` OR read-only `/admins/$uid == true`. Preserve `vendor` role from `/profiles/$uid/role` (and `/vendors/$uid`) across sessions. Gate all demo logins behind `kDebugMode && bool.fromEnvironment('ENABLE_DEMO_AUTH')`.
- **Consequences:** Zero unauthorized admin logins; home cooks retain immediate vendor access upon login.

---

## ADR-005: Image Size & Storage Guard

- **Context:** Firebase Storage billing/rules are not yet provisioned; vendor meal/storefront images are stored as compressed base64 data URIs or HTTPS URLs.
- **Decision:** Compress camera/gallery images aggressively (`<= 800px`, JPEG quality 65%) and enforce a hard encoded payload cap (`<= 350 KB` client warning / `<= 500 KB` RTDB validation limit) to protect RTDB bandwidth and memory. Ready for clean swap to Firebase Storage upload later.
