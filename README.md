<div align="center">

<img src="assets/branding/ting_icon.png" alt="Ting! App Icon" width="128" height="128" />

# Ting!

**Local-first automatic expense & subscription tracker built for Indonesian Rupiah (`IDR`).**

Capture bank notifications, transaction emails, QRIS receipts, and bank e-Statements automatically — 100% on-device with zero cloud servers, zero telemetry, and zero subscriptions.

[![Latest Release](https://img.shields.io/github/v/release/FathanARY/TingApp?label=Release&color=34D399&style=flat-square)](https://github.com/FathanARY/TingApp/releases/latest)
[![Download Android APK](https://img.shields.io/badge/Android-Download_APK-3DDC84?style=flat-square&logo=android&logoColor=white)](https://github.com/FathanARY/TingApp/releases/latest)
[![iOS SideStore IPA](https://img.shields.io/badge/iOS-SideStore_IPA-000000?style=flat-square&logo=apple&logoColor=white)](https://github.com/FathanARY/TingApp/releases/latest)
[![Flutter](https://img.shields.io/badge/Flutter-3.x%20%7C%20Material%203-02569B?style=flat-square&logo=flutter&logoColor=white)](https://flutter.dev)
[![License: MIT](https://img.shields.io/github/license/FathanARY/TingApp?style=flat-square&color=blue)](LICENSE)
[![Privacy](https://img.shields.io/badge/Privacy-100%25_On--Device-14171A?style=flat-square)](#privacy--security)

[Download](#download--install) · [Features](#features) · [Supported Banks](#supported-banks--e-wallets) · [Architecture](#architecture) · [Privacy](#privacy--security) · [Build from Source](#build-from-source) · [Contributing](#documentation--contributing)

</div>

---

## Download & Install

### Android (Direct APK — Android 8.0+ / API 26+)

> **[Download the Latest Android APK from GitHub Releases →](https://github.com/FathanARY/TingApp/releases/latest)**

| Release File | Best For |
| --- | --- |
| `Ting-v*-arm64-v8a.apk` | **Recommended** — most Android phones released since 2018 (smallest download) |
| `Ting-v*-universal.apk` | Universal APK — works on every Android architecture (`arm64-v8a`, `armeabi-v7a`, `x86_64`) |
| `SHA256SUMS.txt` | Optional SHA-256 checksums to verify download integrity |

**Quick setup (takes ~1 minute):**
1. Download the `.apk` from [Releases](https://github.com/FathanARY/TingApp/releases/latest) onto your Android device and open it (allow **Install unknown apps** if prompted by Android).
2. Open **Ting! → Settings → Notification Capture** and grant **Notification Access** so bank and e-wallet notifications are captured automatically in real time — even if the app is closed or after a reboot.
3. *(Optional)* Connect **Email Auto-Sync** (Gmail read-only OAuth or IMAP) and enter your **Account Owner Name** in Settings so Ting! detects transfers sent to you as income and skips self-transfers between your own accounts.

### iOS (iOS 16.0+ — SideStore Sideload or Local Xcode)

iOS releases are built on macOS M2 via **Codemagic** and published as an unsigned **`Ting-v*-iOS-SideStore.ipa`** (complete with **Email Auto-Sync**, **Apple Shortcuts / Back Tap OCR (`AppIntents`)**, **Share Sheet OCR**, and **Bulk e-Statement Import**).

1. Download **`Ting-v*-iOS-SideStore.ipa`** from [GitHub Releases](https://github.com/FathanARY/TingApp/releases/latest) onto your iPhone.
2. Open **SideStore** (or AltStore) → tap **`+`** → select `Ting-v*-iOS-SideStore.ipa`. SideStore automatically re-signs the app and rewrites `ALTAppGroups` using **1 App ID** (no Mac required).
3. *(Optional)* Follow **[ios/SETUP_XCODE.md](ios/SETUP_XCODE.md)** to set up the 30-second **Back Tap OCR Shortcut**, configure automated Codemagic → GitHub Release builds, or build locally in Xcode.

---

## Features

### Multi-Channel Auto-Capture
- **Real-Time Android Notification Capture (0-click):** Native Kotlin `NotificationListenerService` with a user-configurable bank/e-wallet allowlist and a crash-safe local SQLite queue (`ting_native_queue.db`), guaranteeing zero missed transactions across app kills and device reboots.
- **Email Auto-Sync (Android & iOS):** Incremental background and foreground sync via **Gmail REST API (`gmail.readonly`)** or **IMAP** (Gmail, iCloud, Outlook, Yahoo, Custom) using a tightened transactional sender allowlist.
- **Share Sheet & Back Tap On-Device OCR:** Share any QRIS/transfer receipt screenshot or PDF directly to **Ting!** (or double-tap the back of your iPhone via Apple Shortcuts) for instant on-device text recognition powered by Google ML Kit.
- **Bulk Bank e-Statement Import:** Import `.pdf` (including password-protected bank e-Statements via native `pdfbox-android` / `PDFKit` with automatic ML Kit OCR fallback for scanned PDFs), `.csv`, and `.xlsx` statements with interactive preview, column override, same-day deduplication, and self-transfer flagging.
- **Manual Quick Entry:** Fast bottom-sheet entry from the floating center `+` button with live category auto-suggestions and 1-tap receipt scanning.

### Deterministic Local Financial Engine
- **Integer-Only IDR Accounting:** Parses Indonesian and international formats (`Rp 50.000`, `Rp50.000,00`, `IDR 150,000.00`) strictly into whole-Rupiah `int` values — zero floating-point rounding drift.
- **Two-Tier Deduplication:**
  - **Tier 1 (Exact Hash):** SHA-256 replay protection on source, normalized payload, and minute-truncated timestamp.
  - **Tier 2 (Cross-Channel Merge):** Automatically merges overlapping captures (e.g., Android notification + confirmation email, or OCR screenshot + email) within a `±5 minute` window and enriches missing merchant/source metadata.
- **Owner-Aware Transfer Rules:** Configure your full name and bank aliases locally so Ting! automatically classifies incoming transfers addressed to you as `Income` and ignores self-transfers between your own accounts.
- **Smart Auto-Categorizer & Custom Parsers:** Priority-ordered, word-boundary, transaction-type-aware keyword/regex rules (with 1-tap category override & *"Always categorize"* rule creation), plus a **Custom Parsers** builder (Guided mode or named-group Regex) for any bank or e-wallet not yet in the built-in registry.

### Insights, Budgets, Subscriptions & Data Ownership
- **OLED Dark-First Dashboard:** Clean monochromatic UI with full Light mode parity, horizontal 3-month swipe slider, Today/Week/Month totals, Monthly Budget health states (`<80%` safe, `80–99%` warning, `≥100%` exceeded), Daily Spending Trend, and Category Breakdown charts (`fl_chart`).
- **Recurring Subscriptions & Reminders:** Tracks weekly, monthly, and yearly bills with normalized monthly fixed cost, automatic transaction matching, and daily on-device H-3 & due-date notifications (plus instant local notifications when expenses/income are auto-captured).
- **Auditable `raw_logs` Debugger:** Inspect every `Parsed`, `Failed`, `Duplicate`, and `Ignored` capture with 1-tap **Re-parse**, **Convert to Transaction**, or **Create Parser**.
- **Lossless Local Backup & Excel Export:** Export/restore full SQLite snapshots (Replace or Merge mode, excluding sensitive credentials) and export clean formatted Excel (`.xlsx`) reports by month or all time.

---

## Supported Banks & E-Wallets

Built-in notification catalogs, email sender presets, and deterministic parser templates cover major Indonesian financial apps out of the box:

| Category | Built-In Support |
| --- | --- |
| **Banks** | BCA (`myBCA` / `BCA mobile`), Bank Mandiri (`Livin'`), BRI (`BRImo`), BNI (`wondr` / `BNI`) |
| **Digital Banks** | `blu by BCA Digital`, `Bank Jago`, `SeaBank`, `Jenius` |
| **E-Wallets & Payments** | `GoPay`, `OVO`, `DANA`, `ShopeePay`, QRIS receipts |
| **Subscriptions & E-Commerce** | `Netflix`, `Spotify`, `Apple`, `Google Play`, `OpenAI`, `Anthropic`, `Tokopedia`, `Shopee`, `Grab`, `Gojek` |
| **Everything Else** | Add any installed Android app to the whitelist, add custom email senders, or create rules in **Settings → Custom Parsers** |

---

## Architecture

**Core Principle — *One Brain, Multiple Ingestion Channels***

Every platform capture adapter has a single responsibility: turn its input into a normalized `RawInput` payload and pass it to the shared Dart `IngestionPipeline`. Zero parsing, deduplication, or categorization logic is duplicated in Kotlin or Swift.

```text
[ ANDROID INGESTION ]                         [ iOS INGESTION ]
  ├─ Kotlin NotificationListener (Real-time)    ├─ Email Auto-Sync (Gmail / IMAP)
  ├─ Email Auto-Sync (Shared Dart)              ├─ AppIntents / Shortcuts / Back Tap
  ├─ Share Sheet OCR (Shared Dart)              ├─ ShareExtension + OCR (Shared Dart)
  ├─ Bulk Statement Import (PDF/CSV/XLSX)       ├─ Bulk Statement Import (PDF/CSV/XLSX)
  └─ Manual Quick Entry                         └─ Manual Quick Entry
                      │                                         │
                      └───────────────────┬─────────────────────┘
                                          ▼
                            Normalized RawInput Payload
                                          │
                                          ▼
                   ┌──────────────────────────────────────────┐
                   │     SHARED PURE-DART CORE (lib/core)     │
                   │  1. RawLog Recorder (audit trail)        │
                   │  2. TransactionParser (IDR rules/regex)  │
                   │  3. Deduplicator (hash + ±5 min merge)   │
                   │  4. AutoCategorizer (word-boundary rules)│
                   └──────────────────────┬───────────────────┘
                                          ▼
                   ┌──────────────────────────────────────────┐
                   │         LOCAL SQLITE DB (Drift)          │
                   │  transactions | subscriptions | raw_logs │
                   │  categories | category_rules | configs   │
                   └──────────────────────┬───────────────────┘
                                          ▼
                   ┌──────────────────────────────────────────┐
                   │       FLUTTER UI & LOCAL REMINDERS       │
                   │  Dashboard | Inbox | Subs | Logs | Setup │
                   └──────────────────────────────────────────┘
```

### Repository Layout

```text
TingApp/
├── lib/
│   ├── main.dart
│   ├── app/                  # Material 3 OLED Dark/Light theme, floating dock shell
│   ├── core/
│   │   ├── database/         # Drift SQLite tables, DAOs, seeds, migrations
│   │   ├── models/           # RawInput, ParsedTransaction, shared enums
│   │   ├── parser/           # Pure Dart: parser, deduplicator, categorizer, statement & owner rules
│   │   └── services/         # IngestionPipeline, reminders, alerts, backup & XLSX exporter
│   └── features/             # dashboard, transactions, subscriptions, categories, raw_logs, ingestion, settings
├── android/                  # Thin Kotlin NotificationListenerService, native queue DB, PDFBox bridge
├── ios/                      # Thin Swift AppIntents, ShareExtension, App Groups queue, PDFKit bridge
├── test/                     # 100+ unit & widget tests (incl. anonymized Indonesian bank fixtures)
├── docs/                     # Product Requirements (PRD.md) & Design System (DESIGN.md)
└── .github/workflows/        # Automated Android APK & iOS SideStore IPA CI pipelines
```

---

## Privacy & Security

Ting! is engineered around strict **privacy by construction**:

- **100% On-Device Storage & Processing:** All parsing, OCR, categorization, and SQLite storage happen locally on your device. There is no proprietary backend server, no cloud sync, no user account, no analytics, and no LLM/AI API call.
- **Strict Allowlists:** Android notifications are read exclusively from apps you explicitly enable; Email sync queries exclusively from allowed transactional senders.
- **In-Memory OTP & Promo Rejection:** Notifications containing OTP or verification markers (`OTP`, `kode verifikasi`, `rahasia`, `jangan berikan`) or lacking financial signals are discarded in memory in Kotlin before ever touching disk or `raw_logs`.
- **Hardware-Backed Credential Storage:** OAuth tokens and IMAP app passwords are stored exclusively in Android Keystore / iOS Keychain via `flutter_secure_storage` and are never included in local JSON backups.
- **Open & Auditable:** Inspect the parser, native listeners, and full `raw_logs` audit trail directly in the repository and inside the app.

---

## Tech Stack

| Layer | Technology |
| --- | --- |
| **Framework & UI** | Flutter (Dart, null-safe), Material 3, `fl_chart`, `lucide_icons_flutter` |
| **State Management** | `flutter_riverpod` |
| **Local Database** | `drift` (SQLite) |
| **Secure Storage** | `flutter_secure_storage` |
| **On-Device OCR & Share** | `google_mlkit_text_recognition`, `receive_sharing_intent` |
| **Email Ingestion** | Gmail REST API (`gmail.readonly`) + IMAP (`enough_mail`) |
| **Background & Alerts** | `workmanager`, `flutter_local_notifications` |
| **Native Bridges** | Thin Kotlin (`NotificationListenerService`, `pdfbox-android` Apache-2.0) & Thin Swift (`AppIntents`, `ShareExtension`, `PDFKit`) |

---

## Build from Source

### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install) (`stable`, Dart SDK `^3.14.3`)
- Android SDK + Java 17 (for Android builds)
- Xcode 15+ on macOS (only required for local iOS builds; iOS IPA can also be built in CI)

### Local Setup & Verification

```bash
git clone https://github.com/FathanARY/TingApp.git
cd TingApp

flutter pub get
flutter analyze
flutter test
```

### Build Android Release APK

```bash
# Universal APK
flutter build apk --release

# Smaller per-ABI APKs (arm64-v8a, armeabi-v7a, x86_64)
flutter build apk --release --split-per-abi
```

Output APKs are written to `build/app/outputs/flutter-apk/`.

> **Release Signing (Optional):** By default, release builds fall back to Android's debug signing key if no local keystore is present. To sign with your own release keystore locally, create `android/key.properties` (git-ignored) with `storeFile`, `storePassword`, `keyAlias`, and `keyPassword`. For automated signed GitHub Releases in CI, configure the repository secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD`.

---

## Documentation & Contributing

- **[docs/PRD.md](docs/PRD.md)** — Product requirements, ingestion contracts, data schema, and architecture.
- **[docs/DESIGN.md](docs/DESIGN.md)** — Visual design tokens, typography, IDR formatting rules, and component specs.
- **[AGENTS.md](AGENTS.md)** — Engineering invariants, scope guardrails, and commit conventions.
- **[ios/SETUP_XCODE.md](ios/SETUP_XCODE.md)** — iOS SideStore & Xcode sideloading guide.

Contributions, bank/e-wallet parser templates, and bug fixes are welcome! When opening a pull request:
1. Keep `lib/core/parser/` pure Dart (zero Flutter UI, DB, or platform imports).
2. Add anonymized positive fixtures (real Indonesian IDR formats) and negative fixtures (OTP/promo texts) to `test/` for any parser, deduplicator, or categorizer changes.
3. Ensure `flutter analyze` and `flutter test` pass cleanly.
4. Follow [Conventional Commits](https://www.conventionalcommits.org/) (`feat(parser): ...`, `fix(android): ...`).

---

## License

Released under the **[MIT License](LICENSE)** — Copyright © 2026 [Fathan Ariiq Rasbi Yalis (FathanARY)](https://github.com/FathanARY).
