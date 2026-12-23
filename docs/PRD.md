# Product Requirements Document (PRD) — Ting!

| Field | Value |
| --- | --- |
| **Product Name** | Ting! |
| **Category** | Personal Finance — Auto Expense & Subscription Tracker |
| **Target Platforms** | Android (minSdk 26 / Android 8.0+) & iOS (iOS 16.0+) via Flutter |
| **Distribution** | Open-source Android APK (GitHub Releases) & iOS SideStore sideload / local builds (not targeted for Play Store / App Store) |
| **Primary Locale & Currency** | Default Indonesia (`id_ID`, `IDR` / `Rp`), with multi-currency ledger & switchable Base Currency (~24 popular currencies) |
| **Status** | Baseline v1.0 (Source of Truth) |

---

## 1. Product Overview

**Ting!** is a local-first, cross-platform mobile app that eliminates manual expense logging by automatically capturing financial transactions from Indonesian banks, digital banks, e-wallets, QRIS receipts, and recurring subscriptions.

### Core Principle: *One Brain, Multiple Ingestion Channels*
Every platform-specific capture channel has a single responsibility: convert its input into a normalized `RawInput` payload. All parsing, deduplication, auto-categorization, and persistence happen inside one shared Dart core (`lib/core/`) backed by on-device SQLite.

---

## 2. Goals & Non-Goals

### Goals
- **Zero-friction Android capture:** Real-time, 0-click transaction capture via native `NotificationListenerService` even when the Flutter app is closed or after device reboot.
- **High-automation iOS capture:** Combine Email Auto-Sync (0-click), Apple Shortcuts / `AppIntents` (1-action Back Tap / Action Button OCR & deep-link triggers), and Share Sheet OCR (2-tap) to match Android utility within iOS sandbox limits.
- **Zero duplicate records:** Merge overlapping captures (e.g., Android notification + confirmation email, or iOS Back Tap OCR + email) deterministically.
- **100% local privacy:** All parsing, OCR, categorization, and storage run on-device. No proprietary backend server.
- **Debuggable parsing:** Every raw capture is logged locally (`raw_logs`) so unrecognized bank/e-wallet formats can be inspected and re-parsed without data loss.
- **Proactive subscription tracking:** Track fixed recurring bills and trigger local H-3 and due-date reminders.

### Non-Goals (Explicitly Out of Scope for v1.0)
- Public Play Store / App Store publishing, monetization, or store policy review workflows.
- Proprietary cloud backend, multi-device sync, user accounts, or multi-user sharing.
- Bank credential scraping / open-banking aggregators.
- Cloud LLM API calls for transaction parsing (v1.0 is strictly deterministic rule/regex-based).
- Reading non-financial notifications (messaging apps, OTPs, social media).
- Home Screen quick-summary widgets (deferred to Post-MVP).

---

## 3. Architecture & Tech Stack

### Data Flow

```text
[ ANDROID INGESTION ]                         [ iOS INGESTION ]
  ├─ Kotlin NotificationListener (Real-time)    ├─ Option A: Email Auto-Sync (Gmail/IMAP)
  ├─ Option A: Email Auto-Sync (Shared Dart)    ├─ Option B: AppIntents / Shortcuts / Back Tap
  ├─ Option C: Share Sheet OCR (Shared Dart)    └─ Option C: ShareExtension + OCR (Shared Dart)
  └─ Manual Quick Entry                         └─ Manual Quick Entry
                      │                                         │
                      └───────────────────┬─────────────────────┘
                                          ▼
                            Normalized RawInput Payload
                                          │
                                          ▼
                   ┌──────────────────────────────────────────┐
                   │        SHARED DART CORE (lib/core)       │
                   │  1. RawLog Recorder (pending audit log)  │
                   │  2. TransactionParser (IDR regex/rules)  │
                   │  3. Deduplicator (hash + ±5 min window)  │
                   │  4. AutoCategorizer (keyword rules)      │
                   └──────────────────────┬───────────────────┘
                                          ▼
                   ┌──────────────────────────────────────────┐
                   │        LOCAL SQLITE DB (Drift)           │
                   │  transactions | subscriptions | raw_logs │
                   │  categories | category_rules | configs   │
                   └──────────────────────┬───────────────────┘
                                          ▼
                   ┌──────────────────────────────────────────┐
                   │      FLUTTER UI & LOCAL REMINDERS        │
                   │  Dashboard | Inbox | Subs | Logs | Setup │
                   └──────────────────────────────────────────┘
```

### Locked Tech Stack

| Layer | Choice | Notes |
| --- | --- | --- |
| **Framework** | Flutter (Dart, null-safe) | Single UI & domain codebase for Android and iOS |
| **UI & Charts** | Material 3 + `fl_chart` | Clean mobile-first layout, trend & category charts |
| **State Management** | `flutter_riverpod` | Reactive providers over Drift streams |
| **Local Database** | `drift` (SQLite) | Type-safe queries, migrations, reactive streams |
| **Secure Storage** | `flutter_secure_storage` | OAuth tokens & IMAP credentials (Keystore / Keychain) |
| **On-Device OCR** | `google_mlkit_text_recognition` | Shared Dart OCR for Android & iOS receipts |
| **Share Sheet** | `receive_sharing_intent` | Shared Dart receiver + thin Android/iOS native entry points |
| **Background Tasks** | `workmanager` | Android `WorkManager` (≥15m) & iOS `BGAppRefreshTask` |
| **Local Notifications** | `flutter_local_notifications` | Daily subscription due reminders & local auto-captured transaction alerts |
| **Email Client** | Gmail REST API (`gmail.readonly`) + IMAP (`enough_mail`) | Pure Dart in `lib/features/ingestion/` |
| **Native Android** | Kotlin (`NotificationListenerService` + SQLite queue + `MethodChannel` + `pdfbox-android` Apache-2.0 for PDF statement text extraction) | Thin capture, queue, file picker & PDF bridge only |
| **Native iOS** | Swift (`ShareExtension` + `AppIntents` + App Groups + `PDFKit`) | Thin OS boundary extensions & PDF bridge only |

### Canonical Directory Structure

```text
TingApp/
├── docs/
│   └── PRD.md
├── AGENTS.md
├── lib/
│   ├── main.dart
│   ├── app/                              # Theme, router, root providers
│   ├── core/
│   │   ├── database/                     # Drift tables, DAOs, migrations
│   │   ├── models/                       # RawInput, ParsedTransaction, enums
│   │   ├── parser/
│   │   │   ├── transaction_parser.dart   # Bank/e-wallet/IDR regex & rule engine
│   │   │   ├── deduplicator.dart         # Exact hash + cross-channel merge
│   │   │   └── auto_categorizer.dart     # Rule-based keyword matcher
│   │   └── services/                     # IngestionPipeline orchestrator, notifications, backup
│   └── features/
│       ├── ingestion/
│       │   ├── email_ingestor.dart       # Option A (Android + iOS)
│       │   ├── share_ocr_ingestor.dart   # Option C (Android + iOS)
│       │   ├── android_notif_bridge.dart # Android Kotlin queue drain & whitelist sync
│       │   └── ios_shortcut_bridge.dart  # iOS AppIntents / DeepLink / App Group drain
│       ├── dashboard/                    # Monthly summary, budget, charts
│       ├── transactions/                 # Inbox, search/filter, quick edit, manual add
│       ├── categories/                   # Categories & auto-categorizer rules CRUD
│       ├── subscriptions/                # Recurring bills & reminder scheduler
│       ├── raw_logs/                     # Debug inspector & re-parse tool
│       └── settings/                     # Whitelists, Email connect, iOS setup, backup
├── android/                              # Thin Kotlin NotificationListener + intent-filter
├── ios/                                  # Thin ShareExtension + AppIntents + App Groups
└── test/                                 # Unit & widget tests (incl. Indonesian bank fixtures)
```

---

## 4. Ingestion Channels Specification

### Standardized `RawInput` Contract
All ingestion adapters must emit a `RawInput` object into `IngestionPipeline`:

| Field | Type | Description |
| --- | --- | --- |
| `sourceApp` | `String` | Normalized origin (e.g., `BCA`, `Mandiri`, `GoPay`, `OVO`, `DANA`, `ShopeePay`, `Jago`, `Blu`, `Netflix`, `Unknown`) |
| `rawText` | `String` | Full unmodified text from notification, email body/subject, OCR output, or shortcut |
| `timestamp` | `DateTime` | Event timestamp in local timezone (`Asia/Jakarta` / device local) |
| `captureMethod` | `enum` | `androidNotif`, `email`, `ocrShare`, `iosShortcut`, `statementImport`, `manual` |
| `externalRef` | `String?` | Optional deduplication hint (e.g., Gmail message ID, notification key) |

### Platform Channel Matrix

| Channel | Android | iOS | Shared Dart Code | Friction | Primary Coverage |
| --- | --- | --- | --- | --- | --- |
| **Notification Listener** | Primary | Unsupported (OS sandbox) | Pipeline only | 0-click, real-time | All whitelisted m-banking & e-wallet alerts |
| **Option A: Email Auto-Sync** | Secondary | Primary | ~95–100% | 0-click, periodic / on-open | Bank transfers, e-commerce, cards, subscriptions |
| **Option B: Shortcuts / `AppIntents`** | N/A | Primary (QRIS/fast) | Pipeline + bridge | 1-action (Back Tap / Button) | QRIS / cashless screens without email |
| **Option C: Share Sheet + OCR** | Secondary | Secondary | ~85% | 2-tap Share | Receipt screenshots, PDFs, WhatsApp proofs |
| **Option D: Bulk Statement Import** | Secondary | Secondary | ~95% | File pick + Preview | Bank e-Statements (PDF, CSV, XLSX) incl. password PDFs |
| **Manual Quick Entry** | Fallback | Fallback | 100% | Manual input | Cash & uncaptured transactions |

### 4.1 Android Notification Listener (Kotlin)
- **Whitelist-only capture:** Reads notifications strictly from user-enabled package IDs (default catalog: BCA mobile/myBCA, Livin' by Mandiri, BRImo, BNI/wondr, Bank Jago, blu by BCA Digital, Jenius, SeaBank, GoPay/Gojek, OVO, DANA, ShopeePay/Shopee).
- **Pre-filter before queueing:** Immediately drop notifications containing OTP markers (`OTP`, `kode verifikasi`, `rahasia`, `jangan berikan`) or lacking financial signal tokens (`Rp`, `IDR`, `$`, `USD`, `SGD`, `S$`, `MYR`, `RM`, `EUR`, `€`, `GBP`, `£`, `JPY`, `¥`, `AUD`, `THB`, `KRW`, `berhasil`, `pembayaran`, `transfer`, `debit`, `kredit`, `terima`, `bayar`, `QRIS`, `sukses`, `spent`, `paid`, `charged`, `debited`, `credited`, `purchase`, `payment`).
- **Crash-safe local queue:** Kotlin writes accepted raw notifications (`packageName`, `title`, `body`, `postedAt`) directly into a native SQLite queue table. This guarantees zero loss if the Flutter UI is terminated or the device reboots.
- **Flutter handoff:** On app resume, startup, or live `MethodChannel` ping (when app is active), `android_notif_bridge.dart` drains pending rows in FIFO order, feeds them through `IngestionPipeline`, and deletes drained rows only after transaction commit.

### 4.2 Option A — Email Auto-Sync (Android & iOS, Shared Dart)
- **Supported providers:** Gmail API (OAuth2 read-only scope `gmail.readonly`) as primary; IMAP (app password) as fallback for non-Gmail accounts.
- **Sender allowlist:** Queries only messages from configured financial senders (Indonesian banks, e-wallets, Grab/Gojek, Tokopedia/Shopee, Apple/Google/Netflix/Spotify/YouTube).
- **Sync triggers:** Automatic on app foreground/open (throttled), manual "Sync Now" pull-to-refresh, and periodic background worker (`WorkManager` ≥15 min on Android; `BGAppRefreshTask` OS-scheduled on iOS).
- **Incremental cursor:** Persists last synced timestamp / Gmail `historyId` / message IDs so already-processed emails are skipped.
- **HTML stripping:** Converts HTML transaction emails to clean plain text before emitting `RawInput`.

### 4.3 Option B — Apple Shortcuts & `AppIntents` (iOS Only)
- **In-app registered intents (Swift `AppIntents` / `AppShortcutsProvider`, iOS 16+):**
  - `CaptureReceiptIntent`: accepts an image (e.g., from Shortcuts "Take Screenshot"), writes image/metadata to the shared **App Groups** container, runs on-device OCR or queues for Flutter processing, and triggers ingestion.
  - `IngestRawTextIntent`: accepts text (e.g., from SMS/Email automation) or opens deep link `ting://ingest?source=...&text=...` and writes to the App Groups queue.
  - `QuickLogExpenseIntent`: prompts for amount (supporting decimals), optional currency code (defaults to active Base Currency), & note (for "When App Closed" triggers) and writes directly to the App Groups queue.
- **1-click Shortcut template:** Settings provides a direct link to install a pre-built iCloud Shortcut ("Take Screenshot → Send to Ting").
- **One-time manual OS setup (Apple restriction):** Settings includes a concise step-by-step checklist (~30 seconds) guiding the user to bind the Shortcut to *Back Tap (Double Tap)*, *Action Button*, or Shortcuts *Personal Automation*.
- **Flutter handoff:** `ios_shortcut_bridge.dart` drains the App Groups shared queue on app launch/resume and deep-link invocation.

### 4.4 Option C — Share Sheet + On-Device OCR (Android & iOS)
- **Native entry points:**
  - Android: `<intent-filter>` for `ACTION_SEND` (`image/*`, `application/pdf`, `text/plain`) in `AndroidManifest.xml`.
  - iOS: Thin Swift `ShareExtension` writing shared image/PDF/text into the **App Groups** container and opening `ting://share-ingest`.
- **Shared processing (`share_ocr_ingestor.dart`):** Runs `google_mlkit_text_recognition` on-device on images (and rasterized first page of PDF receipts), emits `RawInput(captureMethod: ocrShare)` into `IngestionPipeline`, and opens a quick confirmation/edit sheet if parsing confidence is partial.

### 4.5 Option D — Bulk e-Statement Importer (PDF, CSV, XLSX — Android & iOS)
- **Entry point:** `Settings → Backup & Export → Import Statement`.
- **Supported formats:**
  - **CSV (`.csv`):** Pure-Dart RFC-4180 parser with `,` / `;` / `\t` auto-delimiter detection and Indonesian bank column presets.
  - **Excel (`.xlsx`):** Pure-Dart OOXML reader supporting Indonesian bank exports and Ting's own exported `.xlsx` spreadsheets.
  - **PDF (`.pdf`):** Native text extraction (`pdfbox-android` Apache-2.0 on Android; built-in `PDFKit` on iOS) with password prompt support for encrypted bank e-Statements (e.g., BCA, Mandiri) and automatic fallback to on-device ML Kit OCR for scanned PDFs.
- **Interactive Preview & Column Override:** Displays parsed candidate rows before saving, allows source bank selection, statement currency selection (auto-detected from statement headers/symbols with manual override), & CSV/XLSX column mapping override.
- **Same-Day Smart Deduplication & Self-Transfer Flagging:** Automatically flags rows matching an existing transaction's `(amount, currency, type, local calendar day)` or exact `raw_hash` as `Already recorded`, and flags rows whose counterparty matches the configured Account Owner name/aliases as `Self-transfer` (both unchecked by default, user can force-check individual rows before committing through `IngestionPipeline` / `StatementImporter` with `captureMethod = statementImport`).

### 4.6 Manual Quick Entry
- Single-screen/bottom-sheet input: Inline Currency selector (defaults to active Base Currency), Adaptive numeric keypad (`000` key for 0-decimal currencies like `IDR`/`JPY`/`KRW`/`VND`; `.` decimal key with max 2 fractional digits for 2-decimal currencies like `USD`/`SGD`/`EUR`/`MYR`), Type (`Expense` / `Income`), Merchant/Note, Category (auto-suggested live from merchant text), Source App/Wallet, Date/Time (defaults to now).

---

## 5. Core Processing Pipeline (`lib/core/parser/`)

### 5.1 Transaction Parser (`transaction_parser.dart`)
- **Pure Dart & deterministic:** Zero I/O, zero network calls, 100% unit-testable.
- **Multi-currency amount normalization:** Parses Indonesian and international currency formats (`Rp 50.000`, `Rp50.000,00`, `IDR 150,000.00`, `$20.00`, `US$19.99`, `S$15.50`, `RM 45.00`, `€9,99`, `£12.50`, `¥1,500`, `A$30.00`, `฿250.00`, `₩15,000`) into **integer minor units (`int`)** per currency (`0` decimals for `IDR`/`JPY`/`KRW`/`VND`; `2` decimals in cents for `USD`/`SGD`/`MYR`/`EUR`/`GBP`/`AUD`/etc.). Never use floating-point (`double`) for monetary values.
  - **Ambiguous symbol resolution (Smart Context):** Unqualified `$` resolves to the active Base Currency when it is a dollar currency (`USD`, `SGD`, `AUD`, `CAD`, `HKD`, `TWD`, `NZD`) or matches source hints, otherwise defaults to `USD`; unqualified `¥` defaults to `JPY` (or `CNY` when Base Currency is `CNY`); built-in Indonesian bank/e-wallet templates default to `IDR` when no foreign symbol is present; Custom Parsers support an explicit default currency with auto-detect fallback.
- **Direction detection (`expense` vs `income`) & Owner-Aware Counterparty Rules:**
  - Expense signals: `pembayaran`, `bayar`, `membayar`, `debit`, `keluar`, `transfer ke`, `mengirimkan uang`, `pembelian`, `QRIS`, `berhasil dibayar`, `transaksi sebesar`, `tagihan`.
  - Income signals: `masuk`, `kredit`, `diterima`, `transfer dari`, `top up berhasil`, `cashback`, `refund`, `gaji`.
  - **Account Owner Recipient & Self-Transfer Detection (Optional):** When the user configures their local **Owner Name** (and optional **Aliases**), the parser extracts structured Sender (`Dari`, `Pengirim`, `From`) and Recipient (`Ke`, `Penerima`, `Tujuan`, `Nama Penerima`, `To`, `Beneficiary`) fields while ignoring greeting lines (`Halo ...`, `Hai ...`, `Yth. ...`). Matching is case-insensitive, strips punctuation and common honorifics (`BPK`, `IBU`, `SDR`, `TN`, `NY`, `MR`, `MRS`, `MS`), supports exact alias matches, and matches multi-token bank truncations/initials (minimum 2 ordered tokens).
    - If **Sender** matches the owner (any channel, incoming or outgoing) → reject as `ParseIgnored` (`Self-transfer between own accounts`).
    - If **Recipient** matches the owner:
      - Explicit non-owner sender name present → record as `income` with `merchant` set to the sender name.
      - Incoming signal present → record as `income` with `merchant` set to the sender name (or `Incoming Transfer` if unavailable).
      - `androidNotif` or `email` with outgoing/expense signals and no non-owner sender name → reject as `ParseIgnored` (`Self-transfer between own accounts`).
      - `ocrShare` / `iosShortcut` or neutral receipt without outgoing self-account signal → record as `income` with `merchant` set to the sender name (or `Incoming Transfer` if unavailable).
- **Template registry & Custom Parsers:** User-defined custom parser templates (managed via `Settings → Data → Custom Parsers` or created directly from `Raw Logs → Failed` using Guided mode or Advanced named-group Regex `(?<amount>...)` / `(?<merchant>...)`) are evaluated alongside built-in Indonesian source-specific parsers (BCA, Mandiri, BRI, BNI, Jago, Blu, GoPay, OVO, DANA, ShopeePay, Subscription emails) before the generic IDR fallback parser. OTP/promo rejections remain strictly enforced.
- **Failure policy:** If amount cannot be extracted reliably, do **not** create a corrupted transaction; mark `raw_logs.status = 'failed'` with `error_reason` so the user can inspect or convert it manually.

### 5.2 Deduplication Engine (`deduplicator.dart`)
Multi-channel ingestion (especially Android Notif + Email, or iOS Back Tap OCR + Email) requires two-layer deduplication:
1. **Tier 1 — Exact Replay Hash (`raw_hash`):**
   - `SHA-256(lowercase(sourceApp) + "|" + normalizedRawText + "|" + timestampTruncatedToMinute)` (or `externalRef` match when present).
   - Exact match → reject immediately, log `raw_logs.status = 'duplicate'`.
2. **Tier 2 — Cross-Channel & Cross-Currency Fuzzy Window (`±5 minutes`):**
   - Query existing non-deleted transactions where `type == candidate.type` and `abs(existing.timestamp - candidate.timestamp) <= 5 minutes`:
     - **Same-currency match:** `existing.currency == candidate.currency`, `existing.amount == candidate.amount`, and `sourceApp` matches OR either record has `sourceApp == 'Unknown'` (typical for OCR screenshots).
     - **Cross-currency match (`±5%` FX tolerance):** `existing.currency != candidate.currency`, FX-converted amounts via active local rates agree within `±5%` (covering bank FX markup/spreads), and either `sourceApp` matches, merchant tokens overlap, or one capture is from a distinct channel (e.g., foreign receipt Email `$20.00` + bank Notification `Rp 328.450`).
   - On match → **merge** instead of inserting a duplicate:
     - Keep the existing transaction record.
     - Enrich blank/generic fields (e.g., replace `Unknown` merchant or `Unknown` source with the richer Email/Notification metadata).
     - For cross-currency merges, preserve the foreign original `(amount, currency)` as the primary amount and record the bank/base actual billed charge in `(settled_amount, settled_currency)` so Dashboard/Budget totals reflect the exact bank charge when Base Currency matches `settled_currency`.
     - Record the incoming payload in `raw_logs` with `status = 'duplicate'` and `transaction_id = existing.id`.

### 5.3 Rule-Based Auto-Categorizer (`auto_categorizer.dart`)
- Evaluates user-configurable rules sorted by `priority` (descending, longer pattern tie-breaker) in two passes: **`merchant` first**, then **`rawText`** only if no rule matched `merchant`.
- Non-regex keyword rules match on alphanumeric word boundaries (`(?<![A-Za-z0-9])...(?![A-Za-z0-9])`, case-insensitive) so short tokens like `kai`, `tol`, `xl`, or `fore` never false-match inside unrelated words (e.g., `pakai`, `terkait`, `ditolak`, `tolong`, `before`). Regex rules (`is_regex = 1`) retain full regex matching.
- When category types and transaction type are provided, rules are filtered to the matching transaction type (`expense` rules for expenses, `income` rules for income) so expense keywords in email text never miscategorize income transactions (and vice versa).
- **Pre-seeded default categories & Indonesian keywords:**
  - *Food & Drink:* `kopi`, `coffee`, `starbucks`, `fore`, `kenangan`, `gofood`, `grabfood`, `shopeefood`, `warteg`, `resto`, `cafe`, `hokben`, `mcd`, `kfc`, `indomaret`, `alfamart`
  - *Transport:* `goride`, `gocar`, `grab`, `bluebird`, `mrt`, `krl`, `kai`, `whoosh`, `pertamina`, `shell`, `parkir`, `tol`
  - *Bills & Utilities:* `pln`, `listrik`, `pdam`, `telkomsel`, `indosat`, `xl`, `by.u`, `indihome`, `biznet`, `firstmedia`, `bpjs`
  - *Subscriptions:* `netflix`, `spotify`, `youtube`, `icloud`, `apple.com/bill`, `google play`, `chatgpt`, `openai`, `claude`, `disney`, `vidio`, `canva`, `github`
  - *Shopping:* `tokopedia`, `shopee`, `lazada`, `blibli`, `uniqlo`, `zalora`
  - *Transfer & Others:* default fallback `Uncategorized`
- Manual category overrides on a transaction offer an optional 1-tap prompt: *"Always categorize `<merchant>` as `<category>`?"* to automatically add a keyword rule.

### 5.4 Subscription Matching
- When an ingested expense matches an active subscription's name/keyword and approximate amount (within ±10% tolerance, comparing across currencies via active FX rates when needed to account for FX/tax drift) near its `next_billing_date` (±5 days), Ting links the transaction to the subscription and offers/auto-advances `next_billing_date` by one billing cycle.

### 5.5 Multi-Currency & FX Conversion Engine (`lib/core/services/fx_rate_service.dart`)
- **Curated Currency Registry (~24 currencies):** `IDR`, `USD`, `SGD`, `MYR`, `EUR`, `GBP`, `JPY`, `AUD`, `THB`, `KRW`, `CNY`, `HKD`, `TWD`, `PHP`, `VND`, `CAD`, `CHF`, `NZD`, `INR`, `AED`, `SAR`, `TRY`, `BRL`, `MXN`.
- **Hybrid FX Rate Model (Offline-First + Opt-In Public API):**
  - Ships with bundled offline baseline rates (relative to USD pivot) and supports per-currency manual rate overrides stored locally.
  - Provides a manual **"Refresh Rates Now"** action and an **opt-in "Auto-refresh daily" toggle (default OFF)** that downloads public market rates from a keyless public FX JSON endpoint at most once per 24 hours with zero user data transmitted.
  - Manual rate overrides are never overwritten by automatic or manual API refreshes unless explicitly reset by the user.
- **Dynamic Conversion Semantics:** Switching Base Currency recalculates all Dashboard, Budget, Chart, and Subscription totals dynamically from canonical `(amount, currency)` values via active local rates without rounding drift. When a transaction has `(settled_amount, settled_currency)` matching the active Base Currency, that exact settled amount takes precedence over FX estimation.

---

## 6. Functional Requirements (MVP Screens & Flows)

### F1: Dashboard (Home Tab)
- Horizontal swipeable 3-month slider at the top header (displays 3 visible months at a time, defaults to the current month highlighted brighter, supports horizontal swipe/slide & tap selection to browse older months, stops at the current month with no future months, no `<`/`>` arrow buttons).
- Centered Total Spent hero aggregated into the active **Base Currency**; tapping the muted currency prefix (`Rp` / `$`) opens a fast Base Currency switcher sheet without adding header clutter.
- KPI summary cards: Total Expense, Total Income, Net Cashflow, and Monthly Budget progress bar (warning state at ≥80%, exceeded state at ≥100%), all rendered in the active Base Currency.
- **Daily Spending Trend Chart** (line/bar chart via `fl_chart`) with dynamic Y-axis scale and currency-appropriate compact labels (`rb`/`jt` for IDR, `K`/`M` for other currencies).
- **Category Breakdown Chart** (donut/pie chart + top categories ranked list).
- **Upcoming Subscriptions Card:** Next 3 renewals due within 14 days + total normalized monthly fixed subscription cost in Base Currency.
- Quick-action FAB for Manual Entry (plus quick "Scan/Import Receipt Image" action).

### F2: Transactions & Auto-Capture Inbox (Transactions Tab)
- Chronological feed grouped by date (`Today`, `Yesterday`, `DD MMM YYYY`) with daily totals converted to the active Base Currency.
- Each row shows: Category icon/color, Merchant name, Source app + Capture method micro-icon, Amount in its original currency (and when `currency != baseCurrency`, a muted 2nd line underneath showing `≈` converted Base Currency equivalent or exact `settled_amount` without `≈`).
- **1-Tap Category Override:** Tapping the category badge opens a fast bottom sheet to reassign category (with optional "Save as rule").
- Search bar + filters (Date range, Type, Category, Currency, Source app, Capture method).
- Tap row for Transaction Detail & Edit (amount, currency, optional Actual Billed Amount override when foreign, type, merchant, category, source, note, timestamp, delete, and link to original `raw_log` text).

### F3: Subscriptions (Subscriptions Tab)
- Summary header: **Total Monthly Fixed Cost** converted to Base Currency (yearly plans normalized via `amount / 12`, weekly via `amount * 4.33`) and active count.
- List sorted by soonest `next_billing_date` with countdown pill (`Due in 3d`, `Due today`, `Overdue`) and dual-line amount display when subscription currency differs from Base Currency.
- Add / Edit / Pause / Delete subscription: `name`, `amount` (minor units), `currency`, `billing_cycle` (`weekly`, `monthly`, `yearly`), `next_billing_date`, `reminder_days_before` (default `3`), `category_id`, `match_keyword`, `is_active`.
- **Daily Reminder Worker:** Runs once daily via `workmanager`, checks active subscriptions due in `reminder_days_before` days or today (`0` days), and posts local notifications via `flutter_local_notifications` formatted in each subscription's currency.
- Action button "Mark Paid" to log a manual/confirmed payment (preserving the subscription's currency) and advance `next_billing_date`.

### F4: Categories & Rules (Accessible from Settings / Transactions)
- CRUD for Categories (`name`, `icon`, `color_hex`, `type`: `expense`/`income`).
- CRUD for Auto-Categorization Rules (`keyword`, `category_id`, `is_regex`, `priority`).
- Inline test box: paste sample merchant/text to verify which rule matches.

### F5: Raw Logs Debugger (Accessible from Settings + Failed Banner)
- Filter tabs: `All`, `Failed`, `Parsed`, `Duplicate`, `Ignored`.
- Banner indicator on Inbox/Settings when unreviewed `failed` logs exist.
- Inspect full `raw_text`, `source_app`, `capture_method`, `error_reason`, and `created_at`.
- Actions on `failed` logs: **Re-parse** (re-run parser after rule/template updates), **Convert to Transaction** (pre-fill Manual Entry), or **Dismiss/Ignore**.

### F6: Settings & Ingestion Setup (Settings Tab)
- **Android Notification Capture (Android only):** Permission status toggle (deep-links to Android Notification Access settings), Whitelisted Apps checklist, "Test Sample Notification" simulator.
- **Email Auto-Sync (Android & iOS):** Connect/Disconnect Gmail (OAuth) or IMAP, Sender Allowlist editor, Sync interval/status, "Sync Now" button.
- **iOS Quick Capture Setup (iOS only):** Status of `AppIntents` registration, 1-click "Install Back Tap OCR Shortcut" button, step-by-step Back Tap / Automation checklist.
- **Account Owner Profile & First-Launch Prompt:** Optional one-time modal prompt on first app launch allowing the user to enter their full name (with `Skip for now`), plus an **Account Owner** editor in Settings to set Primary Name and optional bank/e-wallet Aliases used for recipient-income and self-transfer detection. Stored locally in `app_configs` and included in local backup/restore.
- **Currency & Exchange Rates:** Switch Base Currency (searchable ~24 popular currencies), view/edit exchange rates with manual override protection, reset manual overrides, tap **"Refresh Rates Now"**, and toggle opt-in **"Auto-refresh daily"** (default OFF) with last-synced timestamp.
- **Budget & Preferences:** Monthly budget target (stored with its currency and auto-converted when Base Currency changes), reminder notification time, and Transaction Alerts toggle (default ON — fires local OS notifications formatted in each transaction's currency, summarizing batches of >3 transactions and skipping manual entry / bulk statement imports).
- **Local Backup & Export + Statement Import:** Save/Restore full lossless local database backup v2 (Replace or Merge, including currency metadata, settled overrides, FX rates, and budget currency while remaining 100% backwards-compatible with v1 backups, excluding secure credentials); export transactions to Excel (`.xlsx` with `Amount`, `Currency`, and `Amount (<Base>)` columns plus Base Currency summary); bulk import bank e-Statements (PDF, CSV, XLSX) with currency detection/override, preview & same-day deduplication.
- **Custom Parsers (`Settings → Data`):** Guided + Advanced Regex builder with optional default currency and live sample tester for unsupported banks/e-wallets (also accessible directly via `"Create Parser"` on `Raw Logs → Failed` cards).

---

## 7. Data Model (Drift / SQLite — Schema v2)

All monetary amounts are stored as **`INTEGER` minor units** per currency (`0` decimals for `IDR`/`JPY`/`KRW`/`VND`; `2` decimals in cents for `USD`/`SGD`/`MYR`/`EUR`/`GBP`/etc.). Timestamps are stored as **UTC epoch milliseconds (`INTEGER`)** and rendered in local timezone.

### `transactions`
| Column | Type | Constraints | Notes |
| --- | --- | --- | --- |
| `id` | `TEXT` | `PRIMARY KEY` | UUID v4 |
| `amount` | `INTEGER` | `NOT NULL, CHECK(amount > 0)` | Integer minor units of `currency` |
| `currency` | `TEXT` | `NOT NULL DEFAULT 'IDR'` | ISO-4217 currency code (e.g., `IDR`, `USD`, `SGD`) |
| `settled_amount` | `INTEGER` | `NULLABLE` | Optional exact bank/card billed amount in minor units of `settled_currency` |
| `settled_currency` | `TEXT` | `NULLABLE` | ISO-4217 code for `settled_amount` |
| `type` | `TEXT` | `NOT NULL` | `expense` \| `income` |
| `merchant` | `TEXT` | `NOT NULL` | Cleaned merchant/counterparty |
| `note` | `TEXT` | `NULLABLE` | Optional user note |
| `category_id` | `TEXT` | `FK -> categories.id` | Nullable / defaults to `uncategorized` |
| `subscription_id` | `TEXT` | `NULLABLE, FK -> subscriptions.id` | Linked recurring payment |
| `source_app` | `TEXT` | `NOT NULL` | e.g., `BCA`, `GoPay`, `Cash`, `Unknown` |
| `capture_method` | `TEXT` | `NOT NULL` | `android_notif` \| `email` \| `ocr_share` \| `ios_shortcut` \| `statement_import` \| `manual` |
| `timestamp` | `INTEGER` | `NOT NULL` | Transaction UTC epoch ms |
| `raw_hash` | `TEXT` | `NULLABLE, INDEX` | SHA-256 for Tier-1 deduplication |
| `is_auto_categorized` | `INTEGER` | `NOT NULL DEFAULT 0` | Boolean flag for UI badge |
| `created_at` | `INTEGER` | `NOT NULL` | UTC epoch ms |
| `updated_at` | `INTEGER` | `NOT NULL` | UTC epoch ms |

*Indexes:* `(timestamp DESC)`, `(amount, type, timestamp)` and `(type, timestamp)` for Tier-2 deduplication, `(raw_hash)`.

### `subscriptions`
| Column | Type | Constraints | Notes |
| --- | --- | --- | --- |
| `id` | `TEXT` | `PRIMARY KEY` | UUID v4 |
| `name` | `TEXT` | `NOT NULL` | e.g., `Spotify`, `Netflix`, `iCloud+` |
| `amount` | `INTEGER` | `NOT NULL, CHECK(amount > 0)` | Integer minor units of `currency` |
| `currency` | `TEXT` | `NOT NULL DEFAULT 'IDR'` | ISO-4217 currency code |
| `billing_cycle` | `TEXT` | `NOT NULL` | `weekly` \| `monthly` \| `yearly` |
| `next_billing_date` | `INTEGER` | `NOT NULL` | UTC epoch ms (date boundary) |
| `reminder_days_before` | `INTEGER` | `NOT NULL DEFAULT 3` | Remind at H-N and H-0 |
| `match_keyword` | `TEXT` | `NULLABLE` | Keyword for auto-matching incoming bills |
| `category_id` | `TEXT` | `NULLABLE, FK -> categories.id` | Defaults to `Subscriptions` |
| `is_active` | `INTEGER` | `NOT NULL DEFAULT 1` | Boolean |
| `last_reminded_at` | `INTEGER` | `NULLABLE` | Prevents duplicate same-day alerts |
| `created_at` | `INTEGER` | `NOT NULL` | UTC epoch ms |
| `updated_at` | `INTEGER` | `NOT NULL` | UTC epoch ms |

### `raw_logs`
| Column | Type | Constraints | Notes |
| --- | --- | --- | --- |
| `id` | `TEXT` | `PRIMARY KEY` | UUID v4 |
| `source_app` | `TEXT` | `NOT NULL` | Origin app/sender |
| `capture_method` | `TEXT` | `NOT NULL` | Ingestion channel |
| `raw_text` | `TEXT` | `NOT NULL` | Unmodified captured text |
| `external_ref` | `TEXT` | `NULLABLE, INDEX` | Gmail msg ID / notification key |
| `raw_hash` | `TEXT` | `NOT NULL, INDEX` | Deduplication hash |
| `status` | `TEXT` | `NOT NULL` | `pending` \| `parsed` \| `failed` \| `ignored` \| `duplicate` |
| `error_reason` | `TEXT` | `NULLABLE` | Diagnostic message if `failed` |
| `transaction_id` | `TEXT` | `NULLABLE, FK -> transactions.id` | Linked created or merged transaction |
| `created_at` | `INTEGER` | `NOT NULL` | UTC epoch ms |

### `categories`
| Column | Type | Constraints | Notes |
| --- | --- | --- | --- |
| `id` | `TEXT` | `PRIMARY KEY` | Slug or UUID |
| `name` | `TEXT` | `NOT NULL` | Display name |
| `type` | `TEXT` | `NOT NULL` | `expense` \| `income` |
| `icon` | `TEXT` | `NOT NULL` | Material icon identifier |
| `color_hex` | `TEXT` | `NOT NULL` | Hex color string |
| `is_default` | `INTEGER` | `NOT NULL DEFAULT 0` | Protects core fallback categories |

### `category_rules`
| Column | Type | Constraints | Notes |
| --- | --- | --- | --- |
| `id` | `TEXT` | `PRIMARY KEY` | UUID v4 |
| `category_id` | `TEXT` | `NOT NULL, FK -> categories.id` | Target category |
| `pattern` | `TEXT` | `NOT NULL` | Keyword or regex pattern |
| `is_regex` | `INTEGER` | `NOT NULL DEFAULT 0` | `0` = case-insensitive substring, `1` = regex |
| `priority` | `INTEGER` | `NOT NULL DEFAULT 0` | Higher evaluated first |

### `app_configs` (Key-Value & Allowlists)
| Column | Type | Constraints | Notes |
| --- | --- | --- | --- |
| `key` | `TEXT` | `PRIMARY KEY` | e.g., `base_currency`, `monthly_budget_amount`, `monthly_budget_currency`, `monthly_budget_idr` (legacy fallback), `fx_rates_json`, `fx_manual_overrides_json`, `fx_auto_refresh_enabled`, `fx_last_sync_at`, `android_pkg_whitelist`, `email_sender_whitelist`, `email_last_sync_at`, `transaction_alerts_enabled`, `owner_name`, `owner_name_aliases`, `owner_name_prompted` |
| `value` | `TEXT` | `NOT NULL` | Scalar or JSON-encoded string |
| `updated_at` | `INTEGER` | `NOT NULL` | UTC epoch ms |

### Native Handoff Queues (Outside Drift)
- **Android (`ting_native_queue.db`):** Single table `pending_notifications(id INTEGER PK AUTOINCREMENT, package_name TEXT, title TEXT, body TEXT, posted_at INTEGER, notif_key TEXT)`.
- **iOS (App Groups container `group.com.ting.app`):** Lightweight queue file/SQLite `pending_ios_inputs` storing `(id, source_app, capture_method, raw_text, image_path, created_at)`.

---

## 8. Non-Functional Requirements

| Area | Requirement |
| --- | --- |
| **Privacy** | Zero user data leaves device. Network calls are strictly limited to user-initiated OAuth/IMAP reads from the user's own email inbox and optional opt-in download-only public FX market rate refreshes (disabled by default, zero personal/financial payload sent). No analytics, crash reporters, or third-party trackers. |
| **Security** | OAuth tokens and IMAP passwords stored exclusively in `flutter_secure_storage`. OTP/chat notifications dropped in memory before persistence. |
| **Reliability** | Android notification queue persists across app swipe-kill and OS reboot. Email sync is idempotent and resumable. |
| **Performance** | Cold start < 1.5s; single `RawInput` parse + dedup < 15ms; on-device OCR < 2s per receipt image; no polling loop for Android notifications. |
| **Testability** | ≥90% unit test coverage on `lib/core/parser/` using anonymized real-world Indonesian bank/e-wallet/subscription fixtures and negative (OTP/promo) fixtures. |

---

## 9. Phased Delivery Roadmap & Exit Criteria

### Phase 1 — Core Foundation & Ledger MVP
- Initialize Flutter project with canonical directory layout, Drift database + migrations, Riverpod setup, and Material 3 theme.
- Implement `RawInput`, `TransactionParser` (Indonesian bank/e-wallet templates + generic IDR fallback), `Deduplicator` (Tier 1 & Tier 2), `AutoCategorizer`, and `IngestionPipeline`.
- Build unit test suite covering parser, deduplicator, and categorizer with positive & negative Indonesian fixtures.
- Build core UI: Dashboard (summary, budget, charts), Transactions Inbox (1-tap category override, search/filter, manual add/edit), Categories & Rules CRUD, Raw Logs viewer + re-parse.
- **Exit Gate:** All core unit tests pass; manual & simulated `RawInput` flows update Dashboard and deduplicate accurately.

### Phase 2 — Android Native Notification Auto-Capture
- Implement Kotlin `NotificationListenerService`, OTP/promo pre-filter, package whitelist sync, and native SQLite queue (`ting_native_queue.db`).
- Implement `android_notif_bridge.dart` to drain queue into `IngestionPipeline` and expose permission/whitelist settings UI.
- **Exit Gate:** Real notification from whitelisted bank/e-wallet captured when app is killed and appears in Inbox on next open with zero duplicates.

### Phase 3 — Cross-Platform Email Auto-Sync, Share OCR & Subscriptions
- Implement `email_ingestor.dart` (Gmail OAuth + IMAP fallback, sender allowlist, incremental sync, background worker).
- Implement `share_ocr_ingestor.dart` (`receive_sharing_intent` + `google_mlkit_text_recognition`) + Android `<intent-filter>`.
- Implement Subscriptions module (CRUD, normalized monthly cost, auto-match, daily `workmanager` + `flutter_local_notifications` H-3 & H-0 reminders).
- **Exit Gate:** Email sync + Android Notification for the same transaction merge cleanly into 1 record; shared receipt image parses via OCR; subscription reminders fire on schedule.

### Phase 4 — iOS Native Extensions & Daily-Driver Polish
- Configure Xcode **App Groups**, implement thin Swift `ShareExtension` (Option C) and `AppIntents` / `AppShortcutsProvider` + `ting://ingest` deep link (Option B).
- Implement `ios_shortcut_bridge.dart` and Settings iOS Setup guide (1-click Shortcut link + Back Tap checklist).
- Implement local lossless backup/restore (Replace or Merge) and Excel (`.xlsx`) transaction export.
- **Exit Gate:** End-to-end iOS capture works across Email + Back Tap OCR Shortcut + Share Sheet with cross-channel deduplication verified.

### Post-MVP Backlog (Do Not Implement Until Approved)
- Home Screen quick-summary widget (Glance / WidgetKit).
