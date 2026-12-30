<div align="center">

# HemiSphere

**Neighborhood Safety, Community Coordination & Emissions Estimation**

[![Live Demo](https://img.shields.io/badge/Live_Web_Demo-hemisphere--dev.vercel.app-FFD600?style=for-the-badge&logo=vercel&logoColor=0B101A)](https://hemisphere-dev.vercel.app/)
[![Flutter](https://img.shields.io/badge/Flutter-3.41-02569B?style=for-the-badge&logo=flutter&logoColor=white)](https://flutter.dev)
[![Firebase](https://img.shields.io/badge/Firebase-Auth_%26_Firestore-039BE5?style=for-the-badge&logo=firebase&logoColor=white)](https://firebase.google.com)
[![OpenStreetMap](https://img.shields.io/badge/Maps-OpenStreetMap-7EBC6F?style=for-the-badge&logo=openstreetmap&logoColor=white)](https://www.openstreetmap.org/copyright)

*Built for **Colloquium '25** (Runner-Up).*

</div>

---

## Live Preview & Demo Mode

**[Launch Live Web App → https://hemisphere-dev.vercel.app/](https://hemisphere-dev.vercel.app/)**

Click **Explore Demo (No Account Needed)** on the sign-in screen to explore the app immediately with **isolated, fictional sample data** (`Demo Harbor (Sample Data)`):
- Zero recruiter account or personal data required.
- Zero Firestore reads of private user data or production writes.
- Real SMS/SOS launching and incident publishing are disabled inside Demo Mode.

---

## Screenshots

*(Captured via headless Chromium from the production Flutter web build in Demo Mode.)*

| Desktop Login (Responsive Split View) | Desktop Map & OpenStreetMap Pins |
| :---: | :---: |
| ![Desktop Login](docs/screenshots/desktop_login.png) | ![Desktop Map](docs/screenshots/desktop_demo_map.png) |

| Community Hub (Events / Resources / Hobbies) | Report Center (Honest Scope) |
| :---: | :---: |
| ![Desktop Hub](docs/screenshots/desktop_demo_hub.png) | ![Desktop Report](docs/screenshots/desktop_demo_report.png) |

| Manual Emissions Estimator | Mobile Map (390×844) |
| :---: | :---: |
| ![Desktop Emissions](docs/screenshots/desktop_demo_emissions.png) | ![Mobile Map](docs/screenshots/mobile_demo_map.png) |

---

## Problem Statement

Neighborhood coordination is typically split across disconnected chat threads, maps, and informal alert groups. HemiSphere brings **community map markers, local events & resource sharing, 1-to-1 messaging, incident logging, and vehicle CO₂ estimation** into one cross-platform Flutter application backed by Firebase Auth and Cloud Firestore.

---

## Architecture

```mermaid
flowchart LR
    subgraph Client["Flutter Client (Web & Native Android)"]
        UI["Screens & Theme\n(Yellow / Black / White)"]
        DEMO["DemoModeProvider\n(Fictional Local Data Only)"]
        ML["Conditional Export: ml_service.dart"]
        CALC["EmissionsCalculator\n(Pure Dart Deterministic)"]
        FS["FirestoreService"]
    end

    subgraph Native["Native Android Only"]
        TFL["tflite_flutter ^0.12.1\n(On-Device TFLite)"]
        SMS["Device SMS Composer\n(url_launcher sms:)"]
    end

    subgraph Cloud["External Free-Tier Services"]
        AUTH["Firebase Auth"]
        DB["Cloud Firestore\n(Hardened Rules + Indexes)"]
        OSM["OpenStreetMap Tiles\n& Nominatim Geocoding"]
        VERCEL["Vercel Static Hosting\n(build/web)"]
    end

    UI --> DEMO
    UI --> FS
    UI --> ML
    UI --> CALC
    ML -->|"dart.library.io"| TFL
    UI -->|"Android / iOS only"| SMS
    FS --> AUTH
    FS --> DB
    UI --> OSM
    VERCEL --> Client
```

---

## Native Android vs. Deployed Web Feature Matrix

| Feature | Native Android | Deployed Web | Notes |
| --- | :---: | :---: | --- |
| Authentication (Email / Password) | Yes | Yes | Firebase Auth |
| Google Sign-In | Yes | Disabled | Web uses Email/Password; `GoogleSignIn` initialized lazily on mobile only |
| Explore Demo Mode | Yes | Yes | Fictional local data; zero production reads/writes |
| OpenStreetMap + Nominatim Search | Yes | Yes | Attribution displayed on map (`© OpenStreetMap contributors`) |
| Community Hub (Events, Resources, Hobbies) | Yes | Yes | Backed by Cloud Firestore |
| 1-to-1 Inbox & Chat | Yes | Yes | Participant-only rules; atomic message + chat metadata batch writes |
| Community Incident Reporting | Yes | Yes | Requires GPS or manual map pin; awaits atomic Firestore write |
| On-Device Image Classification (TFLite) | Yes (real `tflite_flutter`) | Unsupported | Web clearly shows unsupported state and provides manual category selection |
| Manual Emissions Estimator | On-device TFLite MLP + deterministic fallback | Deterministic factor formula | Dynamic reference year; editable distance or time × speed |
| Optional Groq LLM Vehicle Lookup | Disabled | Disabled | Disabled to prevent exposing private API keys in client bundles |
| SOS SMS Draft Composer | Opens device SMS app | Copy draft fallback | Drafts a one-time GPS snapshot; cannot guarantee delivery or live tracking |

---

## Model Artifacts & Verification Status

All four `.tflite` artifacts live in `assets/models/` and were inspected directly from their FlatBuffer binary schemas:

| Artifact | Size | SHA-256 (prefix) | Input Tensor | Output Tensor | Graph Summary |
| --- | ---: | --- | --- | --- | --- |
| `safety_model.tflite` | 12.88 MB | `A0AA2955...4B8F01` | `[1, 224, 224, 3]` `FLOAT32` | `[1, 3]` `FLOAT32` | 122 ops (`CONV_2D`, `DEPTHWISE_CONV_2D`, `HARD_SWISH`, `SOFTMAX`) |
| `garbage_classification_model.tflite` | 12.88 MB | `16B8A81C...7A837` | `[1, 224, 224, 3]` `FLOAT32` | `[1, 2]` `FLOAT32` | 122 ops (`CONV_2D`, `DEPTHWISE_CONV_2D`, `HARD_SWISH`, `SOFTMAX`) |
| `emissions_model.tflite` | 11.36 KB | `EA5A4719...52C6B` | `[1, 3]` `FLOAT32` | `[1, 1]` `FLOAT32` | 3-op `FULLY_CONNECTED` MLP (`RELU`, `RELU`, `NONE`) |
| `emissions_model_2.tflite` | 11.36 KB | `BB22FADD...15501` | `[1, 3]` `FLOAT32` | `[1, 1]` `FLOAT32` | 3-op `FULLY_CONNECTED` MLP (`RELU`, `RELU`, `NONE`) |

**Transparency & Known ML Limitations:**
- Original training datasets, training notebooks, and held-out validation metrics are **not committed** in this repository. Therefore, **no accuracy percentages are claimed**.
- Direct weight evaluation of `emissions_model_2.tflite` flagged an **unphysical EV output** (`0.0L, age 5, EV code 0` → `289.29 g/km`, higher than a `3.0L` diesel at `263.14 g/km`). The app therefore flags secondary model outputs as uncalibrated for EVs and **excludes** them from primary totals.
- The age adjustment (`+1%/year` prior to current year, capped at `+40%`) is an explicitly disclosed **heuristic multiplier**, not a third independently trained ML model.
- `tflite_flutter 0.12.1` is marked discontinued on pub.dev (replaced by `flutter_litert`); future migration is recommended for long-term Android maintenance.
- Web builds bypass `tflite_flutter` completely via conditional export (`lib/services/ml_service.dart`). The former global `dependency_overrides` stub has been removed so native Android builds compile against the genuine `tflite_flutter` package.

---

## Security Architecture & Privacy Boundaries

- **No private server secrets in Git or client bundles:** `.env` is untracked and ignored; `flutter_dotenv` and direct client-side Groq API calls were removed. Public Firebase client identifiers in `lib/firebase_options.dart` are public by design and must be restricted via Google Cloud Console API key restrictions.
- **Public / private profile separation:**
  - `users/{userId}` — strictly owner-only (`email`, `phone`, `emergencyContact`, `homeLatitude`, `homeLongitude`, `homeNeighborhoodId`).
  - `public_profiles/{userId}` — authenticated-only read, strict allowlist (`userId`, `displayName`, `photoUrl`, `bio`, `followers`, `following`), zero PII allowed.
- **Private emissions & participant-only chats:** `user_emissions` scoped strictly to `userId == request.auth.uid`; `chats` and `messages` scoped strictly to `participants` with immutable messages and atomic `WriteBatch` send updates.
- **Community integrity controls:** `firestore.rules` enforces field allowlists, string length limits, valid latitude/longitude bounds (`[-90, 90]`, `[-180, 180]`), numeric emission bounds, immutable `createdBy`, and blocks impersonating official alerts (`System Alert`, `Police`, `Hospital`, `Ambulance`, `BMC`, `Municipal`, `Ward Officer`).
- **Composite indexes defined:** `firestore.indexes.json` declares all 6 compound indexes required by app queries.

---

## Important Safety & Emergency Limitations

- **Community reports do NOT notify external authorities.** Submitting a hazard or waste report creates a Firestore `map_markers` document and a community `feed` post attributed to your account. It does **not** contact police, hospitals, ambulances, or municipal agencies (such as BMC).
- **SOS prepares an SMS draft only.** On mobile devices, it opens the native SMS composer with a one-time GPS link. Hemisphere **cannot** guarantee message transmission, emergency response, or continuous live-location tracking. On web and desktop, SMS composition is unsupported and replaced with a copy-to-clipboard draft option.
- **For real emergencies, contact local emergency services directly.**

---

## OpenStreetMap Attribution

Interactive maps and geocoding use **OpenStreetMap** tile servers (`https://tile.openstreetmap.org/{z}/{x}/{y}.png`) and **Nominatim** search/reverse geocoding (`https://nominatim.openstreetmap.org`). Map data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright).

---

## Setup, Testing & Deployment

### Prerequisites
- Flutter SDK `3.41+` (Dart `>=3.11.1 <4.0.0`)
- Node.js & Firebase CLI (for Firestore rules emulator tests)
- Android SDK + compatible JDK (for native Android builds)

### Common Commands

```bash
# Install dependencies (native resolves real tflite_flutter from pub.dev)
flutter pub get

# Static analysis & unit/widget tests
flutter analyze
flutter test

# Firestore security rules emulator tests (88 rules checks + 2 backfill checks)
firebase emulators:exec --only firestore --project hemisphere-rules-local-test "node scripts/test_firestore_rules.js"

# Web build (no .env required)
flutter build web

# Native Android debug build
flutter build apk --debug

# Deploy Firestore rules & composite indexes (requires explicit project approval)
firebase deploy --only firestore:rules,firestore:indexes --project neighbourhood-hub-bbb75
```

---

## Emissions Estimation Formula & Assumptions

On web (and as the transparent native fallback), `EmissionsCalculator` computes **illustrative heuristic tailpipe CO₂ estimates** (not certified regulatory or lifecycle figures):

| Fuel Type | Illustrative Base Factor (`g CO₂/km`, 2.0 L ref.) | Reference Context |
| --- | ---: | --- |
| Petrol / Gasoline | `165` | UK DESNZ medium petrol ~`174 g CO₂e/km`; U.S. EPA existing fleet avg ~`255 g/km` (incl. light trucks) |
| Diesel | `155` | UK DESNZ medium diesel ~`172 g CO₂e/km` |
| Hybrid | `105` | UK DESNZ medium hybrid ~`117 g CO₂e/km` |
| Ethanol / E85 | `140` | Illustrative heuristic (varies widely by blend & feedstock) |
| Electric (BEV) | `0` | Direct **tailpipe** CO₂ only; excludes upstream grid & lifecycle emissions (cf. UK DESNZ BEV ~`30 g CO₂e/km` lifecycle/grid basis) |

- **Engine scaling (illustrative heuristic):** `engineScale = 0.65 + (clamp(engineSizeL, 0.1, 8.0) / 2.0) * 0.35` (`1.00` at `2.0 L`).
- **Age adjustment (illustrative heuristic, NOT an ML model):** `1.0 + clamp((currentYear - vehicleYear) * 0.01, 0.0, 0.40)` for combustion vehicles (`1.0` for BEVs).
- **Sources:** [U.S. EPA — Greenhouse Gas Emissions from a Typical Passenger Vehicle](https://www.epa.gov/greenvehicles/greenhouse-gas-emissions-typical-passenger-vehicle) · [UK DESNZ — Government Conversion Factors for Company Reporting](https://www.gov.uk/government/collections/government-conversion-factors-for-company-reporting).

---

## Verification & Known Audit Findings

Full root causes, commands, test counts, and unresolved limitations are documented in [ENGINEERING_AUDIT_REPORT.md](ENGINEERING_AUDIT_REPORT.md).

## License

MIT © [Krish Mistry](https://github.com/KrishMistry18)
