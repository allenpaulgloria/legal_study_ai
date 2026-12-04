# Legal Study AI · PH

A Flutter Android application for Philippine Jurisprudence and Law School study, combining offline SQLite **FTS5/FTS4 + local vector hybrid search** with **Google Gemini 3.5 Flash-Lite** (BYOK, configurable model) for strictly grounded Case Digests, ALAC Bar Q&A issue spotting, and interactive Socratic recitations.

## Features

- **Offline Hybrid Jurisprudence Search (`HybridSearchService`)**
  - SQLite **FTS5** (`porter unicode61`) with BM25 column weighting and snippet highlighting for exact G.R. numbers, statutes, constitutional provisions, and Latin maxims.
  - Local sparse TF + Philippine legal concept vector cosine similarity for offline conceptual queries.
  - Subject, decision year range, and citator Good-Law status filters (`Good Law`, `Modified`, `Abandoned`, `Cited with Caution`).
- **Jurisprudence Sync & Landmark Archive (`ScDataService`)**
  - Configurable public repository endpoint supporting HTML (LawPhil / SC E-Library), RSS/Atom feeds, and JSON legal APIs.
  - Built-in offline archive of landmark Philippine Supreme Court decisions (*Oposa v. Factoran*, *Tan-Andal v. Andal*, *Republic v. Molina*, *Chi Ming Tsoi v. CA*, *People v. Genosa*, *Valenzuela v. People*, *People v. Marti*, *Tijam v. Sibonghanoy*, *Belgica v. Ochoa*, *Marcos v. Manglapus*, *Heirs of Malabanan v. Republic*, *Estrada v. Escritor*).
- **Case Reader, Grounded AI Digest & ALAC Issue Spotter (`CaseDetailScreen`)**
  - Highlighted G.R. numbers, statutes, constitutional articles, and Latin maxims.
  - Strictly grounded **Case Digest** generation (**Facts**, **Issues**, **Ruling / Ratio Decidendi**, **Doctrines Established**) cached back into SQLite FTS5.
  - **ALAC Issue Spotter** (**Answer**, **Legal Basis**, **Application**, **Conclusion**) pairing the active case with top FTS5-retrieved local authorities.
- **Interactive Socratic Recitation Simulator (`SocraticQuizScreen`)**
  - Practice per-case or per-subject recitations against a strict Philippine law professor powered by `gemini-3.5-flash-lite` (or `gemini-3.6-flash`).
- **BYOK Settings (`SettingsScreen`)**
  - Local configuration for Google AI Studio API key, selectable Gemini model (`gemini-3.5-flash-lite` / `gemini-3.6-flash` / custom), custom public jurisprudence endpoint URL, Material 3 light/dark theme mode, and offline SQLite cache management.

## Getting Started

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

Output APK path: `build/app/outputs/flutter-apk/app-debug.apk`
