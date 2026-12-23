# AGENTS.md — Ting! Engineering & Scope Guardrails

This file governs all AI coding agents working in this repository. Keep every change strictly aligned with `docs/PRD.md` (product & behavior) and `docs/DESIGN.md` (visual & interaction spec).

---

## 1. Source of Truth & Scope Control

- **Read `docs/PRD.md` first** before planning, scaffolding, or editing any feature; also **read `docs/DESIGN.md`** before building or modifying any UI, theme, copy, or interaction behavior.
- **No silent drift:** If a task conflicts with `docs/PRD.md` or `docs/DESIGN.md`, stop and ask the user before changing requirements, UI behavior, or architecture. If approved, update the relevant doc in its own commit first.
- **Keep Release Docs in Sync:** After finishing a feature set or version upgrade (before tagging/releasing), always check `README.md` and `RELEASE_NOTES.md` and update either or both files whenever user-facing features, install steps, supported currencies/channels, privacy notes, or release highlights changed. `RELEASE_NOTES.md` is published automatically as the GitHub Release description by Codemagic (`ios/scripts/publish_github_release.py`) and GitHub Actions (`.github/workflows/release.yml`).
- **Respect Non-Goals:** Do NOT introduce:
  - Cloud backends, Firebase/Supabase sync, multi-user auth, or telemetry/analytics. (Opt-in download-only public FX rate lookup with zero user data sent is explicitly permitted per `docs/PRD.md`.)
  - Cloud LLM/AI API calls for transaction parsing (v1.0 is strictly deterministic regex/rules).
  - Public Play Store / App Store publishing, monetization, or store-compliance boilerplate.
  - Reading non-whitelisted notifications (WhatsApp/chat/OTP/social media).
  - Remaining Post-MVP backlog items (Home Screen widgets) unless explicitly requested by the user.
- **Respect Phased Roadmap:** Follow Phase 1 → Phase 4 order from `docs/PRD.md` Section 9 unless explicitly instructed otherwise. Keep changes lean and avoid speculative abstractions.

---

## 2. Locked Tech Stack

Do not swap or add competing libraries without explicit user approval and a PRD update:

- **Framework:** Flutter (Dart, null-safe), Material 3
- **State Management:** `flutter_riverpod` (do not add BLoC, Provider, or GetX)
- **Database:** `drift` (SQLite) (do not add Hive, Isar, ObjectBox, or parallel Sqflite stores in Dart)
- **Charts:** `fl_chart`
- **Secure Storage:** `flutter_secure_storage` (mandatory for OAuth tokens & IMAP credentials)
- **OCR:** `google_mlkit_text_recognition`
- **Share Sheet:** `receive_sharing_intent`
- **Background & Reminders:** `workmanager`, `flutter_local_notifications`
- **Email:** Gmail REST API (`gmail.readonly`) + IMAP (`enough_mail`)
- **Native Bridges:** Thin Kotlin (`android/`, incl. Apache-2.0 `pdfbox-android` for PDF statement text extraction) and thin Swift (`ios/`, incl. built-in `PDFKit`) only

---

## 3. Architectural Invariants (Non-Negotiable)

1. **One Brain, Multiple Ingestion Channels:**
   - Every ingestion adapter (`android_notif_bridge`, `email_ingestor`, `share_ocr_ingestor`, `ios_shortcut_bridge`) has ONE job: produce a `RawInput` and hand it to `IngestionPipeline` in `lib/core/`.
   - Never duplicate regex parsing, deduplication, categorization, or transaction insert logic inside Kotlin, Swift, or individual feature ingestors.
2. **Thin Native Boundaries:**
   - **Android Kotlin (`android/`):** Only implements `NotificationListenerService` (whitelist check + OTP/non-financial pre-filter + write to `ting_native_queue.db`), `MethodChannel` bridge, and `<intent-filter>`. Never rely solely on live `MethodChannel` delivery; notifications must persist to the native SQLite queue first so kills/reboots lose zero events.
   - **iOS Swift (`ios/`):** Only implements `ShareExtension`, `AppIntents` / `AppShortcutsProvider`, deep-link routing (`ting://`), and App Groups queue handoff (`group.com.ting.app`).
3. **Zero Floating-Point Money:**
   - Represent all monetary amounts (transactions, settled overrides, subscriptions, budgets) strictly as `int` minor units per currency (`0` decimals for zero-decimal currencies such as `IDR`, `JPY`, `KRW`, `VND`; `2` decimals in cents for decimal currencies such as `USD`, `SGD`, `MYR`, `EUR`, `GBP`) in Dart and `INTEGER` in SQLite. Never use `double` for stored or summed money.
4. **Mandatory Deduplication:**
   - All automated ingestions must flow through `Deduplicator` (Tier-1 exact `raw_hash` check + Tier-2 `±5 min` cross-channel merge supporting exact same-currency and `±5%` FX-converted cross-currency matches). Never insert automated transactions directly into `transactions`.
5. **Mandatory Auditability (`raw_logs`):**
   - Every non-manual ingestion event must record a row in `raw_logs` with accurate status (`pending`, `parsed`, `failed`, `ignored`, `duplicate`) and `error_reason` on failure. Never swallow parse failures silently.
6. **Privacy & Security by Construction:**
   - Enforce app-package (Android) and sender (Email) allowlists before processing.
   - Drop OTP/verification notifications in memory before writing to any database or log.
   - Never log tokens, passwords, or raw private financial dumps to console in release mode or commit them to Git.

---

## 4. Canonical Directory Structure

Place new files strictly within the PRD layout:

```text
lib/
├── main.dart
├── app/                     # Theme, router, root ProviderScope wiring
├── core/
│   ├── database/            # Drift tables, DAOs, migrations
│   ├── models/              # RawInput, ParsedTransaction, shared enums
│   ├── parser/              # Pure Dart: transaction_parser, deduplicator, auto_categorizer
│   └── services/            # IngestionPipeline, notification scheduler, local backup/export
└── features/
    ├── ingestion/           # email_ingestor, share_ocr_ingestor, android_notif_bridge, ios_shortcut_bridge
    ├── dashboard/           # Summary KPIs, budget progress, fl_chart visualizations
    ├── transactions/        # Inbox, 1-tap category edit, filters, manual entry
    ├── categories/          # Categories & keyword rules CRUD
    ├── subscriptions/       # Recurring bills, normalized monthly cost, reminder worker
    ├── raw_logs/            # Failed/parsed log inspector & re-parse actions
    └── settings/            # Permissions, whitelists, Email connect, iOS setup, backup
android/                     # Thin Kotlin NotificationListenerService + queue + manifest filters
ios/                         # Thin ShareExtension + AppIntents + App Groups config
test/                        # Unit & widget tests (mirroring lib/ structure)
```

Keep `lib/core/parser/` **pure Dart** (zero Flutter UI imports, zero database or platform channel dependencies) so parser, deduplicator, and categorizer remain fast and deterministically unit-testable.

---

## 5. Verification & Testing Rules

Before committing code changes:
- **Static analysis:** Run `flutter analyze` and fix all warnings/errors.
- **Unit & widget tests:** Run `flutter test` and ensure 100% pass.
- **Parser & pipeline changes:** Any change to `transaction_parser.dart`, `deduplicator.dart`, or `auto_categorizer.dart` MUST include unit tests with:
  - Anonymized Indonesian and multi-currency bank/e-wallet/subscription fixtures (`Rp 50.000`, `IDR 150,000.00`, `$20.00`, `S$15.50`, `€9,99`, `¥1,500`, QRIS, debit/credit).
  - Negative fixtures (OTP messages, promos, chat texts, FX-rate news) proving they are rejected/ignored.
  - Cross-channel and cross-currency deduplication tests (e.g., Android Notification + Email within ±5 min, USD receipt + IDR bank charge within ±5 min / ±5%, iOS OCR + Email within ±5 min).
- **Native changes:** Verify Android changes compile (`./gradlew assembleDebug` or `:app:compileDebugKotlin`) and note Xcode verification status if editing `ios/` on a non-macOS host.

---

## 6. Git & Commit Policy (Strictly Enforced)

Every change to the codebase must follow these rules without exception:

1. **Atomic Commits Per Unit of Work:**
   - Create a **separate commit for each distinct piece of work** (e.g., DB schema, parser engine, unit tests, individual UI feature, native bridge, or doc update).
   - Never combine unrelated changes into a single commit.
2. **English Conventional Commits:**
   - Format: `<type>(<scope>): <imperative lowercase summary>`
   - Subject line: English, imperative mood (`add`, `fix`, `implement`, `refactor`, `update`, `remove`), ≤ 72 characters, no trailing period.
   - Optional body: blank line after subject, concise bullets explaining *why* (not line-by-line *what*) when non-obvious.
   - **Allowed types:** `feat`, `fix`, `docs`, `refactor`, `test`, `chore`, `build`, `perf`, `ci`.
   - **Standard scopes:** `prd`, `design`, `agents`, `app`, `db`, `parser`, `dedup`, `categorizer`, `pipeline`, `android`, `ios`, `email`, `ocr`, `shortcuts`, `dashboard`, `transactions`, `categories`, `subscriptions`, `raw-logs`, `settings`.
   - **Examples:**
     - `docs(prd): add Ting product requirements document`
     - `feat(db): define Drift tables for transactions, subscriptions, and raw logs`
     - `feat(parser): add Indonesian IDR amount normalization and BCA templates`
     - `test(dedup): cover 5-minute cross-channel merge between notif and email`
     - `fix(android): persist notification payload before draining via MethodChannel`
3. **Clean Staging & Secret Hygiene:**
   - Stage only files belonging to the current unit of work (`git add <file1> <file2>`). Inspect `git status` and `git diff --cached` before committing.
   - Never commit `.env`, OAuth client secret files (`google-services.json`, `GoogleService-Info.plist` with live secrets), signing keystores, build artifacts, or real personal bank statements.
4. **Post-Upgrade Release Documentation Check:**
   - Before running `scripts/release.ps1` or cutting a new version tag, verify whether `README.md` and `RELEASE_NOTES.md` need updates to reflect newly shipped features, fixes, or branding changes; commit those updates before bumping the version.
