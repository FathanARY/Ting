<div align="center">

<img src="assets/branding/ting_icon.png" alt="Ting! App Icon" width="128" height="128" />

# Ting!

**Local-first multi-currency automatic expense & subscription tracker.**

Capture bank notifications, transaction emails, QRIS receipts, foreign receipts, and bank e-Statements automatically — 100% on-device with zero cloud servers, zero telemetry, and zero subscriptions.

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
2. Open **Ting! → Settings → Notifications** and grant **Notification Access** so bank and e-wallet notifications are captured automatically in real time — even if the app is closed or after a reboot.
3. *(Optional)* Connect **Email Sync** (Gmail read-only OAuth or IMAP), enter **Your Name** in Settings for incoming/self-transfer detection, or tap the currency prefix (`Rp` / `$`) on the Dashboard Hero to switch your **Base Currency** anytime.

### iOS (iOS 16.0+ — SideStore Sideload or Local Xcode)

iOS releases are built on macOS M2 via **Codemagic** and published as an unsigned **`Ting-v*-iOS-SideStore.ipa`** (complete with **Email Auto-Sync**, **Apple Shortcuts / Back Tap OCR (`AppIntents`)**, **Share Sheet OCR**, and **Bulk e-Statement Import**).

1. Download **`Ting-v*-iOS-SideStore.ipa`** from [GitHub Releases](https://github.com/FathanARY/TingApp/releases/latest) onto your iPhone.
2. Open **SideStore** (or AltStore) → tap **`+`** → select `Ting-v*-iOS-SideStore.ipa`. SideStore automatically re-signs the app and rewrites `ALTAppGroups` using **1 App ID** (no Mac required).
3. *(Optional)* Follow **[ios/SETUP_XCODE.md](ios/SETUP_XCODE.md)** to set up the 30-second **Back Tap OCR Shortcut**, configure automated Codemagic → GitHub Release builds, or build locally in Xcode.

---

## Features

### Multi-Currency Ledger & Instant Base Currency Switching
- **24 Curated Currencies:** Track spending across `IDR`, `USD`, `SGD`, `MYR`, `EUR`, `GBP`, `JPY`, `AUD`, `THB`, `KRW`, `CNY`, `HKD`, `TWD`, `PHP`, `VND`, `CAD`, `CHF`, `NZD`, `INR`, `AED`, `SAR`, `TRY`, `BRL`, and `MXN` with natural per-currency formatting.
- **Instant Base Currency Switcher:** Switch your Base Currency from **Settings → Currency & Rates** or by tapping the muted currency symbol (`Rp`, `$`, `S$`, `¥`) directly on the Dashboard Hero total — all KPIs, charts, budgets, and subscription totals recalculate dynamically without rounding drift.
- **Hybrid Offline-First Exchange Rates:** Works 100% offline out of the box with bundled baseline rates and protected per-currency manual rate overrides. Optionally tap **Refresh** or enable **Auto-refresh daily (opt-in, OFF by default)** to pull public market rates with zero user data sent.
- **Exact Billed Amount Overrides:** Foreign rows show original currency on line 1 (`-$20.00`) and converted equivalent underneath (`≈ -Rp 324.000`). Set an exact bank/card **Actual Billed Amount** manually — or let cross-currency deduplication populate it automatically.

### Multi-Channel Auto-Capture
- **Real-Time Android Notification Capture (0-click):** Native Kotlin `NotificationListenerService` with a user-configurable bank/e-wallet allowlist, foreign currency & English/Indonesian financial signal filtering, and a crash-safe local SQLite queue (`ting_native_queue.db`) across app kills and device reboots.
- **Email Auto-Sync (Android & iOS):** Incremental background and foreground sync via **Gmail REST API (`gmail.readonly`)** or **IMAP** (Gmail, iCloud, Outlook, Yahoo, Custom) using a tightened transactional sender allowlist.
- **Share Sheet & Back Tap On-Device OCR:** Share any QRIS/transfer/foreign receipt screenshot or PDF directly to **Ting!** (or double-tap the back of your iPhone via Apple Shortcuts) for instant on-device text recognition powered by Google ML Kit.
- **Bulk Bank e-Statement Import:** Import `.pdf` (including password-protected bank e-Statements via native `pdfbox-android` / `PDFKit` with automatic ML Kit OCR fallback for scanned PDFs), `.csv`, and `.xlsx` statements with interactive preview, currency detection/override, column override, same-day deduplication, and self-transfer/RDN flagging.
- **Manual Quick Entry:** Fast bottom-sheet entry from the floating center `+` button with an inline currency picker, adaptive numeric keypad (`000` for zero-decimal currencies; `.` for 2-decimal currencies), live category auto-suggestions, and 1-tap receipt scanning.

### Deterministic Local Financial Engine
- **Zero Floating-Point Money (Integer Minor Units):** Parses Indonesian and international formats (`Rp 50.000`, `IDR 150,000.00`, `$20.00`, `S$15.50`, `€9,99`, `¥1,500`, `RM 45.00`) strictly into `int` minor units (`0` decimals for `IDR`/`JPY`/`KRW`/`VND`; `2` decimals in cents for decimal currencies) — zero floating-point rounding drift.
- **Two-Tier & Cross-Currency Deduplication:**
  - **Tier 1 (Exact Hash):** SHA-256 replay protection on source, normalized payload, and minute-truncated timestamp.
  - **Tier 2 (Cross-Channel & Cross-Currency Merge):** Automatically merges overlapping captures within `±5 minutes` — both exact same-currency matches and `±5%` FX-converted cross-currency matches (e.g., a `$20.00 USD` OpenAI receipt email + a `Rp 328.450 IDR` bank notification merge into one record preserving the original `$20.00` and exact `Rp 328.450` settled charge).
- **Owner-Aware Transfer & RDN Rules:** Configure your full name and bank aliases locally so Ting! automatically classifies incoming transfers addressed to you as `Income`, skips self-transfers between your own accounts, and ignores internal RDN fund withdrawals.
- **Smart Auto-Categorizer & Custom Parsers:** Priority-ordered, word-boundary, transaction-type-aware keyword/regex rules (with 1-tap category override & *"Always categorize"* rule creation), plus a **Custom Parsers** builder (Guided mode or named-group Regex with optional default currency) for any unsupported bank or e-wallet.

### Insights, Budgets, Subscriptions & Data Ownership
- **OLED Dark-First Dashboard:** Clean monochromatic UI with full Light mode parity, horizontal 3-month swipe slider, Today/Week/Month totals, auto-converted Monthly Budget health states (`<80%` safe, `80–99%` warning, `≥100%` exceeded), dynamic-scale Daily Spending Trend, and Category Breakdown charts (`fl_chart`).
- **Multi-Currency Subscriptions & Reminders:** Assign each recurring bill its own billing currency, view normalized monthly fixed cost converted into your Base Currency, auto-match incoming charges across currencies (`±10%`), and receive localized daily H-3 & due-date reminders (plus instant local alerts on auto-captured transactions).
- **Auditable `raw_logs` Debugger:** Inspect every `Parsed`, `Failed`, `Duplicate`, and `Ignored` capture with 1-tap **Re-parse**, **Convert to Transaction**, or **Create Parser**.
- **Lossless Local Backup v2 & Multi-Currency Excel Export:** Save/restore full SQLite snapshots (Replace or Merge mode, backwards-compatible with v1 backups, excluding sensitive credentials) and export formatted Excel (`.xlsx`) reports with `Amount`, `Currency`, and `Amount (<Base>)` columns.

---

## Supported Banks & E-Wallets

Built-in notification catalogs, email sender presets, and deterministic parser templates cover major Indonesian and international financial services out of the box:

| Category | Built-In Support |
| --- | --- |
| **Indonesian Banks** | BCA (`myBCA` / `BCA mobile`), Bank Mandiri (`Livin'`), BRI (`BRImo`), BNI (`wondr` / `BNI`) |
| **Digital Banks** | `blu by BCA Digital`, `Bank Jago`, `SeaBank`, `Jenius` |
| **E-Wallets & Payments** | `GoPay`, `OVO`, `DANA`, `ShopeePay`, QRIS receipts |
| **Global Subscriptions & Receipts** | `Netflix`, `Spotify`, `Apple`, `Google Play`, `OpenAI`, `Anthropic`, `Tokopedia`, `Shopee`, `Grab`, `Gojek` (IDR, USD, SGD, MYR, EUR, GBP, JPY, etc.) |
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
                   │  2. TransactionParser (multi-currency)   │
                   │  3. Deduplicator (hash + ±5 min / ±5% FX)│
                   │  4. AutoCategorizer (word-boundary rules)│
                   └──────────────────────┬───────────────────┘
                                          ▼
                   ┌──────────────────────────────────────────┐
                   │       LOCAL SQLITE DB (Drift v2)         │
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
│   ├── app/                  # Material 3 OLED Dark/Light theme, floating dock shell, shared pickers
│   ├── core/
│   │   ├── database/         # Drift SQLite v2 tables, DAOs, seeds, migrations
│   │   ├── models/           # CurrencyRegistry, FxRateTable, RawInput, ParsedTransaction, enums
│   │   ├── parser/           # Pure Dart: multi-currency parser, cross-currency dedup, categorizer, statement & owner rules
│   │   ├── services/         # IngestionPipeline, FxRateService, reminders, alerts, backup v2 & XLSX exporter
│   │   └── utils/            # MoneyFormatter & IDR compatibility wrapper
│   └── features/             # dashboard, transactions, subscriptions, categories, raw_logs, ingestion, settings
├── android/                  # Thin Kotlin NotificationListenerService, native queue DB, PDFBox bridge
├── ios/                      # Thin Swift AppIntents, ShareExtension, App Groups queue, PDFKit bridge
├── test/                     # 140+ unit & widget tests (Indonesian & multi-currency fixtures)
├── docs/                     # Product Requirements (PRD.md) & Design System (DESIGN.md)
├── RELEASE_NOTES.md          # Curated release description published automatically to GitHub Releases
├── codemagic.yaml            # Automated Android APK & iOS SideStore IPA Codemagic pipelines
└── .github/workflows/        # Automated version bump & GitHub Release workflows
```

---

## Privacy & Security

Ting! is engineered around strict **privacy by construction**:

- **100% On-Device Storage & Processing:** All parsing, OCR, categorization, and SQLite storage happen locally on your device. There is no proprietary backend server, no cloud sync, no user account, no analytics, and no LLM/AI API call.
- **Opt-In Download-Only FX Rates:** Exchange rate refreshes are **disabled by default**. When you explicitly tap **Refresh** or enable **Auto-refresh daily**, Ting! downloads only public market rate JSON with zero personal or financial data sent.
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
| **Local Database** | `drift` (SQLite, schema v2) |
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

- **[docs/PRD.md](docs/PRD.md)** — Product requirements, ingestion contracts, multi-currency data schema, and architecture.
- **[docs/DESIGN.md](docs/DESIGN.md)** — Visual design tokens, typography, multi-currency formatting rules, and component specs.
- **[RELEASE_NOTES.md](RELEASE_NOTES.md)** — Curated highlights & install guide published as the GitHub Release description.
- **[AGENTS.md](AGENTS.md)** — Engineering invariants, scope guardrails, release doc policy, and commit conventions.
- **[ios/SETUP_XCODE.md](ios/SETUP_XCODE.md)** — iOS SideStore & Xcode sideloading guide.

Contributions, bank/e-wallet parser templates, and bug fixes are welcome! When opening a pull request:
1. Keep `lib/core/parser/` pure Dart (zero Flutter UI, DB, or platform imports).
2. Add anonymized positive fixtures (Indonesian and multi-currency bank/receipt formats) and negative fixtures (OTP/promo/FX-news texts) to `test/` for any parser, deduplicator, or categorizer changes.
3. Ensure `flutter analyze` and `flutter test` pass cleanly.
4. Follow [Conventional Commits](https://www.conventionalcommits.org/) (`feat(parser): ...`, `fix(android): ...`).

---

## License

Released under the **[MIT License](LICENSE)** — Copyright © 2026 [Fathan Ariiq Rasbi Yalis (FathanARY)](https://github.com/FathanARY).
