## Ting! {version}

Multi-currency update & refreshed minimalist branding for **Ting!** — a 100% on-device, local-first automatic expense and subscription tracker.

### What's New
- **Multi-Currency Ledger & Switchable Base Currency:** Track transactions and subscriptions in 24 curated currencies (`IDR`, `USD`, `SGD`, `MYR`, `EUR`, `GBP`, `JPY`, `AUD`, `THB`, `KRW`, `CNY`, and more) with strict integer minor-unit precision (zero floating-point drift).
- **Instant Base Currency Switcher:** Switch your Base Currency anytime from **Settings → Currency & Rates** or by tapping the muted currency symbol (`Rp` / `$`) directly on the Dashboard Hero total — KPIs, charts, budgets, and subscription totals update dynamically.
- **Hybrid Offline-First Exchange Rates:** Ships with bundled offline baseline rates and protected per-currency manual overrides, plus an on-demand **Refresh** button and opt-in **Auto-refresh daily (OFF by default)** using keyless public FX endpoints with zero user data sent.
- **Multi-Currency Auto-Capture & Cross-Currency Smart Deduplication:**
  - Parses foreign currency formats (`$20.00`, `S$15.50`, `€9,99`, `¥1,500`, `RM 45.00`, `20.00 USD`) across Notifications, Emails, OCR, Custom Parsers, and Bank e-Statements (with Smart Context resolution for `$` and `¥`).
  - Tier-2 `±5 min` deduplication now merges cross-currency captures within `±5%` (e.g., a `$20.00 USD` receipt email + `Rp 328.450 IDR` bank notification merge into 1 record preserving the original `$20.00` and exact `Rp 328.450` settled charge).
  - Cross-currency subscription auto-matching (`±10%`), expanded Android notification pre-filter tokens, and decimal + currency support in iOS `QuickLogExpenseIntent`.
- **Adaptive Quick Entry & Foreign Row UX:** Adaptive keypad switches automatically between `000` (zero-decimal currencies) and `.` (2-decimal currencies); foreign transactions show original currency + converted equivalent (`≈` or exact billed amount) and support manual **Actual Billed Amount** overrides in Transaction Detail.
- **Multi-Currency Excel Export & Backup v2:** `.xlsx` exports now include `Amount`, `Currency`, and `Amount (<Base>)` columns + Base Currency summary; local JSON backups upgrade to schema v2 while staying 100% backwards-compatible with v1 backups.
- **New Geometric "T" App Icon & Splash:** Updated OLED matte obsidian app icon with geometric white "T" monogram and mint accent dot across Android adaptive icons, status notifications, splash screens, and iOS `AppIcon` / `LaunchImage`.

---

### Downloads

#### Android (Android 8.0+ / API 26+)

| File | Recommended For |
| --- | --- |
| **`Ting-{version}-arm64-v8a.apk`** | **Recommended** — most Android phones (2018+, smallest download) |
| **`Ting-{version}-universal.apk`** | All Android architectures (`arm64-v8a`, `armeabi-v7a`, `x86_64`) |
| `Ting-{version}-armeabi-v7a.apk` | Older 32-bit ARM Android devices |
| `Ting-{version}-x86_64.apk` | x86_64 Android tablets & emulators |

#### iOS (iOS 16.0+ — SideStore / AltStore Sideload)

| File | Notes |
| --- | --- |
| **`Ting-{version}-iOS-SideStore.ipa`** | Unsigned SideStore IPA (auto re-signed on iPhone, uses **1 App ID**, includes ML Kit OCR bundle) |

> Integrity checksums for all Android APKs and the iOS IPA are included in **`SHA256SUMS.txt`**.

---

### Quick Install

**Android:**
1. Download `Ting-{version}-arm64-v8a.apk` (or `universal`) on your phone.
2. Open the APK file and allow **Install unknown apps** if prompted.
3. Open **Ting! → Settings → Notifications** and grant **Notification Access** for real-time 0-click capture.

**iOS (No Mac Required):**
1. Download `Ting-{version}-iOS-SideStore.ipa` on your iPhone.
2. Open **SideStore** (or AltStore) → tap **`+`** → select `Ting-{version}-iOS-SideStore.ipa`. SideStore automatically re-signs the app and rewrites `ALTAppGroups`.
3. *(Optional)* Connect **Email Sync** in **Settings** and bind the **Back Tap OCR Shortcut** (see [ios/SETUP_XCODE.md](https://github.com/FathanARY/TingApp/blob/main/ios/SETUP_XCODE.md)).
