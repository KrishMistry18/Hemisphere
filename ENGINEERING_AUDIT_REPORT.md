# Hemisphere — Engineering Integrity & Portfolio Readiness Audit Report

- **Repository:** https://github.com/KrishMistry18/Hemisphere
- **Live Web Deployment:** https://hemisphere-dev.vercel.app/
- **Baseline Commit:** `e5e0b5e3d68570737267e5734db877c5cbc32b19`
- **Audit Date:** 2026-12-30

---

## Executive Summary

All seven audit phases have been remediated with verified local evidence across Flutter web, native Android compilation, unit/widget tests, Firestore security rules emulator tests, FlatBuffer ML binary inspection, and headless Chromium desktop/mobile QA. No production Firebase data was modified and no updated Firestore rules or composite indexes were deployed without explicit authorization.

---

## Phase-by-Phase Root Causes & Remediations

### Phase 1 — Emergency Reporting & Functional Integrity
- **Root causes found:**
  - `report_form_screen.dart` silently substituted hardcoded fallback coordinates `(12.9716, 77.5946)` when GPS failed or was denied and displayed `"Location Acquired"`.
  - `report_processing_screen.dart` invoked `_publishDummyData(...)` without `await`, impersonated `authorName: 'System Alert'`, claimed hospitals/police/BMC were notified, and treated `unrecognized` / unloaded models as `"No Issue Detected"`.
  - `report_confirmation_screen.dart` displayed fabricated routing cards (`Nearest Hospital`, `Traffic Police`, `Municipal Cleaning Staff`, `Ward Officer`).
  - `report_form_screen.dart` and `report_processing_screen.dart` used `dart:io File` and `Image.file`, which crash on web.
  - `sos_form_screen.dart` implied guaranteed live SMS delivery and continuous tracking without addressing unsupported web/desktop platforms.
- **Remediations:**
  - Removed all hardcoded `(12.9716, 77.5946)` fallbacks and fabricated authority-notification claims across `report_screen.dart`, `report_form_screen.dart`, `report_processing_screen.dart`, `report_confirmation_screen.dart`, and `sos_form_screen.dart`.
  - Required either a GPS-confirmed position or a deliberate manual OpenStreetMap pin selection (`ReportLocationSource.gps` vs `ReportLocationSource.manual`); submission is disabled otherwise.
  - Switched image handling to `XFile` + `Uint8List` + `Image.memory` (zero `dart:io` imports in reporting screens).
  - Awaited atomic `FirestoreService.addReportAndFeed(...)` (returns real document ID), guarded against duplicate submissions (`_isPersisting`), and added inline error + retry UI.
  - Replaced `authorName: 'System Alert'` with the authenticated user's display name (`Community Member` fallback).
  - Added explicit manual incident category selection whenever AI is unavailable, unsupported on web, low-confidence, or errored.
  - Updated SOS flow to describe opening the device SMS composer with a one-time GPS draft (no guaranteed transmission or live tracking), with a copy-to-clipboard draft fallback on web/desktop.

### Phase 2 — Native & Web ML Correctness
- **Root causes found:**
  - `pubspec.yaml` globally overrode `tflite_flutter` to `packages/tflite_flutter_stub`, causing even native Android builds to bundle a no-op stub.
  - `emission_logger_screen.dart` imported `ml_service_io.dart` directly, bypassing the conditional export.
  - `ml_service_io.dart` returned raw strings (`'Model not loaded'`, `'Prediction failed'`), skipped tensor shape/dtype validation, used `dart:io File`, and had a literal `\$e` logging bug.
  - `ml_service_web.dart` returned `'unrecognized'` instead of distinguishing unsupported platform.
  - After removing the stub override, native Android compilation exposed a Kotlin/Java JVM-target mismatch in `:tflite_flutter` (`compileDebugJavaWithJavac` = 11 vs `compileDebugKotlin` = 21 under JDK 21).
- **Remediations:**
  - Removed `dependency_overrides` for `tflite_flutter` and unused `packages/tflite_flutter_stub/` directory; removed unused `flutter_dotenv` dependency.
  - Added `lib/services/ml_types.dart` (`MlStatus`, `ClassificationResult`, `EmissionModelResult`, `TensorSpecValidator`).
  - Refactored `ml_service_io.dart` to use `Uint8List` bytes, validate tensor shapes and `float32` dtypes at `init()`, validate finite probability/emission outputs, and log exceptions accurately.
  - Updated `ml_service_web.dart` to return `MlStatus.unsupportedPlatform` explicitly.
  - Fixed `emission_logger_screen.dart` to import conditional `lib/services/ml_service.dart`.
  - Aligned `:tflite_flutter` Kotlin `jvmTarget` to `JVM_11` in `android/build.gradle.kts`.
- **FlatBuffer binary inspection (no external dataset/notebook committed):**
  - `emissions_model.tflite` (11,356 bytes, SHA-256 `EA5A4719...52C6B`): `IN [1,3] FLOAT32`, `OUT [1,1] FLOAT32`, 3 `FULLY_CONNECTED` ops (`RELU`, `RELU`, `NONE`). Sample NumPy eval: `2.0L, 4cyl, petrol(0)` → `199.74 g/km`.
  - `emissions_model_2.tflite` (11,356 bytes, SHA-256 `BB22FADD...15501`): `IN [1,3] FLOAT32`, `OUT [1,1] FLOAT32`, 3 `FULLY_CONNECTED` ops (`RELU`, `RELU`, `NONE`). Sample NumPy eval: `2.0L, age 5, petrol(2)` → `269.73 g/km`; `3.0L, age 10, diesel(3)` → `263.14 g/km`; **`0.0L, age 5, EV(0)` → `289.29 g/km`** (unphysical — flagged in code and excluded from primary totals).
  - `garbage_classification_model.tflite` (12,881,148 bytes, SHA-256 `16B8A81C...7A837`): `IN [1,224,224,3] FLOAT32`, `OUT [1,2] FLOAT32`, 122 ops (`first_op=MUL`, `last_op=SOFTMAX`).
  - `safety_model.tflite` (12,882,176 bytes, SHA-256 `A0AA2955...4B8F01`): `IN [1,224,224,3] FLOAT32`, `OUT [1,3] FLOAT32`, 122 ops (`first_op=MUL`, `last_op=SOFTMAX`).
  - **Honest limitation:** Original training datasets, notebooks, and validation metrics are not committed. No accuracy metrics are claimed. `tflite_flutter 0.12.1` is flagged discontinued on pub.dev (replaced by `flutter_litert`).

### Phase 3 — Restore Emissions Functionality
- **Remediations:**
  - Added pure-Dart `lib/services/emissions_calculator.dart` providing a complete **manual vehicle specification workflow** with zero Groq/API dependency (works identically on Web and Native).
  - Enforced finite, positive bounds validation (electric = `0.0 L` / `0` cylinders; combustion = `0.1–8.0 L`, `1–16` cylinders; dynamic year range `1980..(currentYear + 1)`).
  - Added user toggle between **Direct Distance (km)** and **Estimate from Time** (`days × hrs/day × editable avgSpeedKmh`, default `30 km/h` explicitly disclosed).
  - Replaced hardcoded `2024` reference year with `DateTime.now().year` and capped the heuristic age adjustment at `+40%`.
  - Disclosed clearly that the heuristic age multiplier is **not** an independently trained third ML model, and EV outputs reflect tailpipe CO₂ (`0 g/km`) excluding upstream grid generation.

### Phase 4 — Firebase Security & Privacy
- **Historical credential audit (from baseline remediation):** No live Groq, Mapbox, AWS, GitHub, OAuth secret, or service-account private keys were found in examined Git history or current client bundles. The previously tracked `.env` contained only empty keys (`GROQ_API_KEY=`, `MAPBOX_ACCESS_TOKEN=`). Public Firebase client identifiers in `lib/firebase_options.dart` are safe by design when restricted in Google Cloud Console.
- **Hardened local `firestore.rules` (not yet deployed to production — pending user authorization):**
  - Preserved strictly owner-only `users/{userId}` and auth-only allowlisted `public_profiles/{userId}` (now with string length and list size limits + impersonation rejection).
  - Added coordinate bounds (`[-90, 90]`, `[-180, 180]`), numeric bounds on `user_emissions` (`0..1e9 g`), message length limit (`<= 2000` chars), field allowlists on community collections, and authority impersonation blocking (`system alert`, `municipal`, `police`, `hospital`, `ambulance`, `ward officer`, `emergency service`, `bmc`).
- **Atomic writes:** Updated `FirestoreService.sendMessage` to use a `WriteBatch` committing both message creation and `chats/{chatId}` metadata (`lastMessage`, `lastMessageAt`) atomically.
- **Composite indexes:** Populated `firestore.indexes.json` with all 6 compound indexes actually queried by the app (`user_emissions`, `events`, `resources`, `hobbies`, `feed`, `map_markers`). *Pending deployment with user authorization.*

### Phase 5 — Public Portfolio Demo & Desktop Responsiveness
- Added `DemoModeProvider` and `lib/data/demo_data.dart` (`Demo Harbor (Sample Data)` fictional dataset — zero real user PII, zero Firestore reads/writes, zero SMS launching).
- Added **Explore Demo (No Account Needed)** on `LoginScreen` with a responsive two-column desktop layout (`>= 900px`) while preserving mobile layout.
- Added persistent yellow **DEMO MODE** banner with **Exit Demo** in `HomeScreen`.
- Added subtle `© OpenStreetMap contributors` attribution overlay on `MapScreen`.
- Lazy-initialized `GoogleSignIn` inside `AuthService` (Android/iOS only) — eliminated the uncaught `google.accounts.id.initialize` page error observed on web during initial QA.
- Fixed `report.svg` header overlap on wide desktop viewports in `ReportScreen`.

---

## Test Commands & Actual Results

| Check | Command | Actual Result |
| --- | --- | --- |
| Static analysis | `flutter analyze` | **0 errors**, 20 pre-existing warnings/infos |
| Unit & widget tests | `flutter test` | **16/16 passed** (`TEST_EXIT=0`) |
| Firestore rules & backfill tests | `firebase emulators:exec --only firestore --project hemisphere-rules-local-test "node scripts/test_firestore_rules.js"` | **88/88 rules tests passed**, **2/2 backfill projection tests passed** (`RULES_EXIT=0`) |
| Production schema compatibility (read-only) | Admin SDK keys/type check on `neighbourhood-hub-bbb75` | **100% compatible** (`events: 4`, `resources: 4`, `hobbies: 4`, `feed: 3`, `map_markers: 7`, `user_emissions: 0`, `public_profiles: 11`; 0 extra keys, 0 missing required fields, 0 bad timestamps, 0 bad coords, 0 impersonation names) — **no production migration needed** |
| Clean web release build | `flutter build web` | **Passed** (`WEB_EXIT=0`, Wasm dry run succeeded, `assets/.env` absent, zero `GROQ_API_KEY` / `api.groq.com` / `MAPBOX_ACCESS_TOKEN` / `12.9716` in `main.dart.js`) |
| Native Android debug build | `flutter build apk --debug --android-skip-build-dependency-validation` | **Passed** (`ANDROID_BUILD_EXIT=0`, 332.47 MB APK; verified `libtensorflowlite_jni.so` + GPU JNI packaged for `arm64-v8a`, `armeabi-v7a`, `x86_64`, plus all 4 `.tflite` assets) |
| Headless Chromium QA (1440×900 & 390×844) | `node run_qa.js` & `node run_qa_co2.js` | **Passed** (`CONSOLE_ERRORS=0`, `PAGE_ERRORS=0`; verified `2.39 kg CO₂` subscript glyph renders cleanly on web; shortened mobile `ChoiceChip` labels to prevent clipping on 390px screens) |

---

## Final Targeted Patch (Post-`6a159ab`)

- **Full-document Firestore validation on both `create` and `update`:** Added reusable validators (`validPublicProfile`, `validEmission`, `validEvent`, `validResourceOrHobby`, `validFeedPost`, `validMapMarker`) enforcing `hasOnly` allowlists, required fields, types, string lengths, explicit `optionalCoords` pair parentheses, `is timestamp` checks, numeric bounds, immutable ownership/timestamps (`createdBy`, `userId`, `timestamp`, `postedAt`), and authority-impersonation rejection on `displayName`, `organizer`, `ownerName`, `authorName`, and `reportedBy`.
- **Chat timestamp validation:** Required `messages.timestamp is timestamp` on create and validated `chats.lastMessageAt` type on update.
- **Emissions formula & reference citations:** Documented deterministic tailpipe factors (`petrol: 165`, `diesel: 155`, `hybrid: 105`, `ethanolE85: 140`, `electric: 0 g/km`), engine-size scaling (`0.65 + (clamp(engineSizeL, 0.1, 8.0) / 2.0) * 0.35`), and `+1%/yr` age heuristic (capped at `+40%`) as **illustrative heuristic estimates** — not scientific or regulatory figures — alongside reference context from the U.S. EPA and UK DESNZ. Preserved `0 g/km` tailpipe CO₂ for BEVs, explicitly distinct from upstream/lifecycle emissions.

### Final Production Verification Results (`neighbourhood-hub-bbb75`, Post-`d3f4629`)

| Check | Result | Notes |
| --- | --- | --- |
| Live Vercel web bundle (`https://hemisphere-dev.vercel.app/`) | **PASS** | `GET /` → `HTTP 200`; `/assets/.env` → SPA `index.html` fallback (`hasGROQ=False`); `main.dart.js` (`3,661,878` bytes) has `Distance (km)`, `From Time`, `Explore Demo`, excludes `12.9716` and `GROQ_API_KEY` |
| Six composite indexes registered | **PASS** | `firebase firestore:indexes` confirms `events`, `feed`, `hobbies`, `map_markers`, `resources`, `user_emissions` |
| Six composite indexes enabled | **USER-CONFIRMED** | Earlier unauthenticated `runQuery` probes showed `BUILDING` (`HTTP 400`); user subsequently confirmed all 6 are `Enabled` in Firebase Console (not re-probed after confirmation) |
| Unauthenticated Firestore REST reads (`9/9`) | **PASS** | `/users`, `/public_profiles`, `/user_emissions`, `/chats` → `HTTP 403`; `/events`, `/resources`, `/hobbies`, `/feed`, `/map_markers` → `HTTP 200` |
| Unauthenticated Firestore REST writes (`9/9`) | **PASS** | Synthetic PATCH rejected (`HTTP 403`) on all 9 collections |
| Client-SDK smoke test (`[SMOKE-TEST-1798644287011]`) | **2 PASS / 1 FAIL / 0 SKIPPED** | Account A sign-in: **PASS**; sign-out: **PASS**; Account B sign-in: **FAIL (`auth/invalid-email`)** — stopped before cross-account fixture tests; **0 fixtures created / 0 cleanup required** |
| Full two-account live prod flows (profile update, cross-account denials, follow/unfollow, event RSVP, resource toggle, chat, emissions, indexed queries) | **UNTESTED ON LIVE PROD** | Not executed after `auth/invalid-email`; covered locally by **88/88** Firestore emulator rules tests. Reusable scripts retained at `scripts/smoke_test_prod.js` and `scripts/run_prod_smoke_test.ps1` |
| Non-participant 3rd-account chat isolation | **EMULATOR-VERIFIED ONLY** | Covered by emulator suite; requires a 3rd test account on live prod |

---

## Unresolved Limitations & Manual Actions

1. **Optional re-run of full two-account live smoke test:** Whenever desired, run `.\scripts\run_prod_smoke_test.ps1` with valid credentials for both dedicated test accounts to verify all 11 authenticated production check groups end-to-end (note: the single `[SMOKE-TEST]` chat message doc created during a full run is immutable by rule and listed under `remainingManualCleanup` for optional Console deletion).
2. **Gradle 8.13 vs Flutter 3.41.4 minimum 8.14:** Native Android build succeeded with `--android-skip-build-dependency-validation`; consider upgrading `android/gradle/wrapper/gradle-wrapper.properties` to Gradle `8.14` and fixing local `android/gradle.properties` `org.gradle.java.home` to point to a valid JDK (e.g. Android Studio JBR).
3. **Device-level native checks not executed here:** Physical Android device SMS composer launch, live GPS hardware behavior, and on-device TFLite inference runtime accuracy were **not** executed (no physical Android device / `adb` attached in this environment).
4. **Discontinued `tflite_flutter 0.12.1`:** Plan a future migration to `flutter_litert`.
5. **Firebase API key restrictions:** Confirm HTTP referrer / Android package+SHA-1 / iOS bundle ID restrictions in Google Cloud Console for project `neighbourhood-hub-bbb75`.
6. **Optional future Groq proxy:** If LLM-assisted vehicle lookup is ever re-enabled, run it behind an authenticated, rate-limited server-side endpoint using a server-only `GROQ_API_KEY`.
7. **Test account cleanup:** Delete the two temporary dedicated test accounts in Firebase Console → Authentication once you finish any remaining manual checks.
