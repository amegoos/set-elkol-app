# Set El Kol (ست الكل) — Release Readiness Assessment

**Release Candidate Version:** `1.0.1+2` (`set_elkol_app`, package `com.setelkol.app`)  
**Target Firebase Project:** `set-elkol`  
**Phase 12 Assessment Date:** December 1, 2026 (`2026-12-01`)

---

## 1. Final Release Artifacts Verified After Phase 12 Fixes

| Artifact | Path | Exact Size | Timestamp | Signing & Shrinking |
| :--- | :--- | :--- | :--- | :--- |
| Android APK (`SetElKol_v2.apk`) | `d:\set elkol app\set_elkol_app\build\app\outputs\flutter-apk\SetElKol_v2.apk` | `63,203,455` bytes (60.3 MB) | `2026-12-01 00:07:48` | R8 minified + resource shrunk; **debug-signed** (`CN=Android Debug`, `android/key.properties` absent) |
| Android APK (Latest Builds Copy) | `d:\set elkol app\LATEST_BUILDS\SetElKol_v2.apk` | `63,203,455` bytes (60.3 MB) | `2026-12-01 00:07:48` | Byte-identical copy of rebuilt `SetElKol_v2.apk` |
| Android APK (`app-release.apk`) | `d:\set elkol app\set_elkol_app\build\app\outputs\flutter-apk\app-release.apk` | `63,203,455` bytes (60.3 MB) | `2026-12-01 00:07:48` | R8 minified + resource shrunk; **debug-signed fallback** |
| Android AAB (`app-release.aab`) | `d:\set elkol app\set_elkol_app\build\app\outputs\bundle\release\app-release.aab` | `33,070,451` bytes (31.5 MB) | `2026-12-01 00:08:21` | R8 minified + resource shrunk; **debug-signed fallback** |
| iOS IPA / Archive | `.github/workflows/build_ios.yml` | N/A | N/A | **NOT BUILT LOCALLY** (requires macOS/Xcode + Apple certificates) |

---

## 2. Engineering Verdict: CLEARED FOR STAGING / PRE-RELEASE QA — **NOT YET CLEARED FOR PUBLIC APP STORE LAUNCH**

All automated quality gates pass after Phase 12 fixes:
- `flutter analyze`: **0 issues** (`46.2s`)
- `flutter test`: **53 / 53 passed** (`00:23`, including 16 responsive dark/light/AR/EN UI matrix tests across 27+ screens & 6 Admin tabs)
- Cloud Functions unit tests (`npm run test:unit`): **3 / 3 passed**
- Firebase Emulator security & payment sandbox tests (`npm run test:emulator`): **5 / 5 passed** (`SEC-04`, `SEC-07`, `SEC-05 & SEC-06`, `SEC-06B` Paymob HMAC/amount/duplicate/refund verification)
- Live Android emulator install & launch (`emulator-5554`): **PASS** (`PID 8000`, zero ANRs, zero `[core/duplicate-app]` errors, home feed verified visually)

However, **6 mandatory operational and credential blockers** must be completed by the release operator before public release.

---

## 3. Mandatory Pre-Launch Blockers

### BLOCKER 1 — Android Production Upload Keystore Missing (`android/key.properties`)
- `apksigner verify --print-certs` confirms `SetElKol_v2.apk` currently uses `CN=Android Debug` (`SHA-1: 2c94193020a9d363e1fdbf403bec6616afdfe1c0`).
- **Action:** Create your release keystore (`keytool`), create untracked `android/key.properties`, and rebuild `flutter build appbundle --release` & `flutter build apk --release`.

### BLOCKER 2 — Production Firebase Deployment Pending (`database.rules.json` & `functions`)
- Local `firebase-tools` has no authenticated account, and `emulator-5554` runtime logs confirmed production `set-elkol` still lacks `.indexOn` indexes from the hardened local rules.
- **Action:** Run `firebase login`, set production `PAYMOB_HMAC_SECRET`, and deploy `firebase deploy --only database,functions --project set-elkol`.

### BLOCKER 3 — Initial Admin Provisioning (`seedAdmin.js`)
- Hardcoded client email backdoors were removed (`_resolveIsAdmin()` checks Firebase custom claim `admin == true` or `/admins/$uid == true`).
- **Action:** Run `node functions/scripts/seedAdmin.js` with Firebase Admin SDK service-account credentials.

### BLOCKER 4 — Google Maps API Key Rotation & Platform Restrictions
- Rotate the previously exposed Google Maps API key in Google Cloud Console, restrict the new key to `com.setelkol.app` + release SHA-1 (Android) and `com.setelkol.app` (iOS), and supply it via `MAPS_API_KEY` / GitHub Actions secret `GOOGLE_MAPS_API_KEY`.

### BLOCKER 5 — Paymob Live Integration & End-to-End PSP Sandbox/Live Verification
- `verifyPaymobWebhook` passed full local HMAC-SHA512 emulator sandbox tests (including duplicate replay & refund handling), but live Paymob merchant credentials, callback URL registration, and real card/wallet E2E settlement have not run against Paymob's live servers.
- **Action:** Configure live Paymob integration keys and register the deployed `verifyPaymobWebhook` HTTPS URL in Paymob dashboard.

### BLOCKER 6 — iOS Build, Apple Signing & Two-Device Live QA
- `ios/Runner.xcodeproj/project.pbxproj` bundle ID (`com.setelkol.app`) and deployment target (`13.0`) were aligned cleanly, but Windows cannot compile/sign `.ipa` binaries (`DEVELOPMENT_TEAM` / provisioning profiles unset).
- **Action:** Run `.github/workflows/build_ios.yml` with Apple signing secrets on macOS, then execute a live two-device QA check (Customer + Vendor + Admin against deployed `set-elkol`).
