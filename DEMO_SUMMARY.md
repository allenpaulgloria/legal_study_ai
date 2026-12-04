# Legal Study AI · PH — Mobile Programming Competency Demonstration

> **Repository:** `https://github.com/allenpaulgloria/legal_study_ai`  
> **Platform:** Android (`minSdk 24` / Android 7.0+) · **Framework:** Flutter 3.47 (Dart 3.13)

---

## 1. Application Overview

**Legal Study AI · PH** is an offline-first Android study companion built for Philippine law students and Bar examinees who need instant access to Supreme Court jurisprudence, exact G.R. citation lookup, and grounded AI study tools without hallucinated case citations. The application pairs a local **SQLite Full-Text Search (FTS5 / Android-native FTS4) + conceptual vector hybrid search engine** with **Google Gemini 3.5 Flash-Lite** (Bring-Your-Own-Key, configurable model selector) for grounded Case Digests, ALAC Bar Q&A issue spotting, and interactive Socratic recitations. Built with **Flutter (Material 3)**, **Dart**, **Riverpod 3 (`flutter_riverpod`)**, **SQLite (`sqflite`)**, **`shared_preferences`**, **`http` / `html`**, and **`google_generative_ai`**, it runs reliably offline on Android devices (`minSdk = 24`) and syncs cleanly with configurable public jurisprudence sources.

---

## 2. Project Architecture & Folder Structure

The codebase enforces **Separation of Concerns** across presentation, reactive state management, domain models, and infrastructure services:

```text
legal_study_ai/
├── lib/
│   ├── main.dart                         # App entry point, ProviderScope DI root & responsive nav shell
│   ├── theme/
│   │   └── app_theme.dart                # Centralized Material 3 light/dark themes & citator status tokens
│   ├── models/
│   │   └── legal_case.dart               # Immutable domain models & SQLite map serialization (toDbMap/fromDbMap)
│   ├── providers/
│   │   └── app_providers.dart            # Riverpod Providers, Notifier & AsyncNotifier state controllers
│   ├── services/
│   │   ├── hybrid_search_service.dart    # Local SQLite persistence, FTS5/FTS4 auto-negotiation & vector scoring
│   │   ├── sc_data_service.dart          # Async HTTP client, JSON/RSS/HTML parsers & offline landmark archive
│   │   ├── gemini_legal_service.dart     # Gemini 3.5 Flash-Lite grounded RAG digests, ALAC & Socratic sessions
│   │   └── settings_service.dart         # SharedPreferences persistence for BYOK key, endpoint & theme mode
│   └── screens/
│       ├── home_search_screen.dart       # Debounced hybrid search, metadata filters, sync sheet & result cards
│       ├── case_detail_screen.dart       # 3-tab study workspace: Citation Reader, AI Digest & ALAC Spotter
│       ├── socratic_quiz_screen.dart     # Stateful multi-turn law professor recitation chat simulator
│       └── settings_screen.dart          # BYOK API key form, endpoint presets, theme switcher & cache controls
├── test/
│   ├── hybrid_search_service_test.dart   # SQLite FTS5, Android FTS4, fallback & vector ranking unit tests
│   ├── sc_data_service_test.dart         # HTML, JSON, RSS parser & mocked HTTP fallback unit tests
│   └── widget_test.dart                  # End-to-end Riverpod + Material 3 navigation shell smoke test
├── android/
│   └── app/
│       ├── build.gradle.kts              # Android build config (minSdk = 24, Java/Kotlin 17)
│       └── src/main/AndroidManifest.xml  # INTERNET & ACCESS_NETWORK_STATE permissions + launcher config
└── assets/
    └── favicon.png                       # Custom judicial scales & open law book app icon source
```

---

## 3. Core Mobile Engineering Competencies

| Mobile Competency | How It Is Demonstrated in This App | Key Files & Symbols |
| :--- | :--- | :--- |
| **UI Layout & Navigation** | Responsive Material 3 shell adapts from `NavigationBar` (mobile) to `NavigationRail` (`>= 760dp` tablets) using `IndexedStack` to preserve tab scroll state. Supports modal bottom sheets (`Sync`, `Filters`), 3-tab `DefaultTabController` reader (`Full Text` / `AI Digest` / `ALAC Spotter`), and dynamic light/dark themes. | `lib/main.dart` (`AppShell`), `lib/theme/app_theme.dart` (`AppTheme`), `lib/screens/home_search_screen.dart`, `lib/screens/case_detail_screen.dart` |
| **State Management & Screen Lifecycle** | Unidirectional reactive state via Riverpod 3 (`AsyncNotifierProvider`, `NotifierProvider`) decoupled from widgets. Proper widget & service lifecycle cleanup: `Timer` and `TextEditingController` / `ScrollController` disposed in `State.dispose()`, plus `ref.onDispose()` closing SQLite handles cleanly. | `lib/providers/app_providers.dart` (`CaseLibraryNotifier`, `SettingsNotifier`), `lib/screens/home_search_screen.dart` (`dispose`), `lib/screens/socratic_quiz_screen.dart` (`dispose`) |
| **Data Persistence & Networking** | **Local DB:** SQLite (`sqflite`) with versioned migrations (`v2`), triggers, automatic `FTS5 → FTS4 → Hybrid Local` Android capability negotiation, and stored TF/concept vectors for offline cosine similarity. **Key-Value:** `SharedPreferences` for BYOK settings & active model ID. **Networking:** Async `http.Client` with 12s timeout + JSON/RSS/HTML parsing + Gemini 3.5 Flash-Lite SDK. | `lib/services/hybrid_search_service.dart` (`_setupFtsIndex`, `searchCases`), `lib/services/settings_service.dart`, `lib/services/sc_data_service.dart` (`syncDecisions`, `parsePayload`), `lib/services/gemini_legal_service.dart` |
| **Input Validation & Error Handling** | FTS query sanitizer strips unsafe operator characters; BYOK guard throws typed `GeminiConfigurationException` / `GeminiServiceException`; empty hypothetical prompts are blocked pre-flight; destructive cache clear requires an `AlertDialog` confirmation; startup/search errors surface a clean retry UI instead of an infinite spinner. | `lib/services/hybrid_search_service.dart` (`buildFtsQuery`), `lib/services/gemini_legal_service.dart` (`_requireApiKey`), `lib/providers/app_providers.dart` (`_initializeLibrary`), `lib/screens/settings_screen.dart` (`_confirmClearCache`) |

---

## 4. Live Demo Walkthrough Checklist (3-Minute Flow)

1. **App Launch & Offline Hybrid Search (~35s)**
   - **On Screen:** Open the app — all 12 landmark Philippine Supreme Court decisions load immediately offline from SQLite. Tap a quick search chip (`G.R. No. 101083`, `estoppel by laches`, or `pork barrel`) and open the **Filter** button to demonstrate subject, year-range, and citator (`Modified`) filtering.
   - **Code Highlight:** `lib/services/hybrid_search_service.dart` → `_setupFtsIndex()` (Android FTS4 auto-fallback) and `searchCases()` (exact G.R. boost + FTS + local vector cosine similarity).

2. **Decision Reader & Citation Highlighting (~35s)**
   - **On Screen:** Tap **Republic v. Molina** (`Modified` citator alert banner) or **Oposa v. Factoran** to show automatic inline highlighting of `G.R. No.`, constitutional articles, statutes, and Latin maxims, plus live font-size controls.
   - **Code Highlight:** `lib/screens/case_detail_screen.dart` → `_buildHighlightedDecisionSpan()`.

3. **Grounded AI Case Digest & ALAC Issue Spotter (~40s)**
   - **On Screen:** Switch to the **AI Digest** tab and tap **Generate Case Digest** (or show the cached offline digest saved back into SQLite). Switch to **ALAC Spotter**, tap **Load Sample Hypothetical**, and run **Analyze in ALAC Format** to show local RAG authorities cited alongside structured Answer / Legal Basis / Application / Conclusion output.
   - **Code Highlight:** `lib/services/gemini_legal_service.dart` → `generateCaseDigest()` and `analyzeAlacIssueSpotter()`.

4. **Interactive Socratic Recitation Simulator (~35s)**
   - **On Screen:** Tap **Recite** from the case AppBar (or open the **Socratic** tab), tap **Call Me to Recite**, submit an answer, and show **Hint** / **Pass & Reveal Ruling** controls.
   - **Code Highlight:** `lib/screens/socratic_quiz_screen.dart` → `_startRecitation()` and `SocraticRecitationSession`.

5. **BYOK Settings, Remote Sync & Automated Tests (~35s)**
   - **On Screen:** Open **Settings & BYOK** to show masked Gemini API key entry, runtime model switcher (`gemini-3.5-flash-lite` / `gemini-3.6-flash`), configurable LawPhil / SC E-Library endpoint presets, Light/Dark theme toggle, and SQLite cache stats. Briefly show `flutter test` passing all 13 tests.
   - **Code Highlight:** `lib/providers/app_providers.dart` (`SettingsNotifier`) and `test/hybrid_search_service_test.dart`.

---

## 5. Build & Deployment Readiness

- **Version Control:** Clean Git history on `main` (`https://github.com/allenpaulgloria/legal_study_ai`) with build artifacts (`build/`, `.dart_tool/`, local caches) properly excluded via `.gitignore`.
- **Secrets & Environment Handling:** Zero hardcoded API keys in source control. Users enter their own Google AI Studio key at runtime via the **BYOK Settings** screen (`SharedPreferences` local device storage).
- **Automated Quality Checks:**
  - `flutter analyze` — **0 errors, 0 warnings, 0 lints**.
  - `flutter test` — **13/13 unit & widget tests passing** (SQLite FTS5, Android FTS4, fallback search, HTML/JSON/RSS parsers, mocked HTTP sync, and Material 3 navigation shell).
- **Android Packaging:** Configured for `minSdk = 24`, Android `INTERNET` & `ACCESS_NETWORK_STATE` permissions, and custom launcher icons (`mipmap-mdpi` through `mipmap-xxxhdpi`), compiled end-to-end via `flutter build apk --debug` (`build/app/outputs/flutter-apk/app-debug.apk`).
