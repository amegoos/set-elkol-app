# Set El Kol (ست الكل) — Test & Verification Report

**Date:** November 30, 2026  
**Workspace:** `d:\set elkol app\set_elkol_app` (`version: 1.0.1+2`)

---

## 1. Automated Verification Summary

| Suite | Command | Result | Scope & Duration |
| :--- | :--- | :--- | :--- |
| Flutter Static Analysis | `flutter analyze` | **PASS — 0 issues** | Full Dart/Flutter codebase (`ran in 33.2s`) |
| Flutter Unit & Widget Tests | `flutter test` | **PASS — 37 / 37 passed** | Original 26 tests + `test/unit/security_regression_test.dart` + `test/widget/marketplace_journey_test.dart` (`00:07`) |
| Functions TypeScript Build | `npm run build` | **PASS** | Compiled `functions/src` cleanly into `functions/lib` |
| Functions Unit Tests | `npm run test:unit` | **PASS — 3 / 3 passed** | Pure domain logic in `test/orderLogic.test.mjs` (`441.80ms`) |
| Firebase Emulator Security Suite | `FUNCTIONS_DISCOVERY_TIMEOUT=30 npm run test:emulator` | **PASS — 5 / 5 passed** | Live local `auth`, `database`, and `functions` emulators running `test/emulator_security.test.mjs` (`17208.16ms`) |
| Android Release APK Build | `flutter build apk --release` | **PASS — 60.2 MB** | R8 enabled; `app-release.apk` (`63,121,530` bytes) synced as `SetElKol_v2.apk` |
| Android Release AAB Build | `flutter build appbundle --release` | **PASS — 31.5 MB** | R8 enabled; `app-release.aab` (`33,061,128` bytes); debug signing fallback (no `android/key.properties`) |
| Production Firebase Live Checks | — | **NOT TESTED** | Local `firebase-tools` CLI has no authorized account; production `set-elkol` untouched |
| Multi-Device Physical QA | — | **NOT TESTED** | No two physical test devices connected for live sync verification |
| iOS Archive / IPA Build | `.github/workflows/build_ios.yml` | **NOT TESTED LOCALLY** | Windows workstation cannot execute Xcode/iOS release signing |

---

## 2. Detailed Suite Outputs

### 2.1 Flutter Static Analysis (`flutter analyze`)
- Outcome: `No issues found! (ran in 33.2s)`
- Errors: `0` | Warnings: `0` | Info lints: `0`

### 2.2 Flutter Unit & Widget Tests (`flutter test`)
- Outcome: `00:07 +37: All tests passed!`
- Covers existing 26 baseline tests plus newly added suites:
  - `test/unit/security_regression_test.dart`
  - `test/widget/marketplace_journey_test.dart`

### 2.3 Cloud Functions Unit Tests (`functions/test/orderLogic.test.mjs`)
- Command: `npm run test:unit` (in `d:\set elkol app\set_elkol_app\functions`)
- Cases (`3` passed, `0` failed, `0` skipped, `441.7999ms`):
  1. `Order state machine enforces valid role transitions` (`4.6848ms`)
  2. `Server product price resolution rejects deleted/unavailable items and uses valid discount` (`2.7996ms`)
  3. `Server promo discount handles caps, limits, and expiry` (`6.3268ms`)

### 2.4 Firebase Emulator Security & Cloud Functions Suite (`functions/test/emulator_security.test.mjs`)
- Command: `$env:FUNCTIONS_DISCOVERY_TIMEOUT="30"; npm run test:emulator`
- Emulators active on local dedicated ports: `auth` (`19099`), `database` (`19000`), `functions` (`15001`), `hub` (`14400`), `logging` (`14500`).
- Loaded functions (`7/7`): `createOrder`, `updateOrderStatus`, `verifyPaymobWebhook`, `adminManageVendor`, `adminManageUser`, `adminVerifyPayment`, `syncVendorRatingOnReview`.
- Cases (`5` tests counted — `1` suite + `4` security scenarios, `5` passed, `0` failed, `0` skipped, `17208.1594ms`):
  1. `SEC-04: Blocks profile privilege escalation & cross-user PII read` (`215.8553ms`)
  2. `SEC-07: Product ownership, price validation & soft-delete locking` (`108.3191ms`)
  3. `SEC-05 & SEC-06: Cloud Function createOrder computes server prices & RTDB enforces immutability` (`13754.1026ms`)
  4. `SEC-06B: Paymob HMAC webhook rejects forged signatures & verifies authentic HMAC` (`2573.4342ms`)

> [!NOTE]
> Initial emulator attempt before adding `FUNCTIONS_DISCOVERY_TIMEOUT=30` failed source discovery at the default 10,000ms threshold immediately after a Gradle release build. Setting `FUNCTIONS_DISCOVERY_TIMEOUT=30` resolved cold-start loading and produced the clean `5/5` pass above.

---

## 3. Verification Gaps Before Public Store Launch

1. Deploy `database.rules.json` and `functions/` to a staging or approved `set-elkol` Firebase project and repeat smoke tests with real tokens and App Check enabled.
2. Execute two-device real-time sync testing (Vendor adds/edits/soft-deletes meal -> Customer sees update live and cannot order deleted/unavailable meal; Customer places order -> Vendor receives `/vendor_orders/$vendorId/$orderId`).
3. Verify Play Store release signing with production keystore (`android/key.properties`) and run iOS macOS runner workflow.
