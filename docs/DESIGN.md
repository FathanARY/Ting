---
name: "Ting! — OLED Monochromatic Calm"
version: "1.0.0"
platform: "mobile"
defaultMode: "dark"
colors:
  dark:
    background: "#0B0D0F"
    surface: "#14171A"
    surfaceElevated: "#1C2024"
    borderSubtle: "#23282E"
    borderStrong: "#323942"
    primary: "#F4F6F8"
    onPrimary: "#0B0D0F"
    textPrimary: "#F4F6F8"
    textSecondary: "#9CA3AF"
    textMuted: "#7D8590"
    semanticSafe: "#34D399"
    semanticWarning: "#FBBF24"
    semanticDanger: "#F87171"
    semanticInfo: "#94A3B8"
  light:
    background: "#F7F8FA"
    surface: "#FFFFFF"
    surfaceElevated: "#EEF0F4"
    borderSubtle: "#E5E7EB"
    borderStrong: "#D1D5DB"
    primary: "#111315"
    onPrimary: "#FFFFFF"
    textPrimary: "#111315"
    textSecondary: "#525866"
    textMuted: "#6E7685"
    semanticSafe: "#059669"
    semanticWarning: "#D97706"
    semanticDanger: "#DC2626"
    semanticInfo: "#64748B"
  categories:
    foodDrink: "#FB923C"
    transport: "#38BDF8"
    billsUtilities: "#FACC15"
    subscriptions: "#A78BFA"
    shopping: "#F472B6"
    transferOther: "#94A3B8"
    income: "#34D399"
typography:
  uiFontFamily: "Plus Jakarta Sans"
  monoFontFamily: "JetBrains Mono"
  numericFeatures: "tabular-nums"
  scale:
    heroAmount: { size: "36px", weight: 700, lineHeight: "42px", letterSpacing: "-0.03em" }
    screenTitle: { size: "22px", weight: 700, lineHeight: "28px", letterSpacing: "-0.02em" }
    sectionTitle: { size: "15px", weight: 600, lineHeight: "20px", letterSpacing: "-0.01em" }
    body: { size: "14px", weight: 500, lineHeight: "20px", letterSpacing: "0em" }
    amountRow: { size: "15px", weight: 600, lineHeight: "20px", letterSpacing: "-0.01em" }
    caption: { size: "12px", weight: 500, lineHeight: "16px", letterSpacing: "0.01em" }
    monoLog: { size: "12px", weight: 400, lineHeight: "18px", letterSpacing: "0em" }
spacing:
  base: "4px"
  screenHorizontal: "20px"
  sectionGap: "20px"
  cardPadding: "16px"
  rowPaddingY: "12px"
  listGap: "8px"
shapes:
  cardRadius: "20px"
  sheetRadius: "28px"
  squircleRadius: "12px"
  inputRadius: "14px"
  buttonRadius: "999px"
  dockRadius: "999px"
---

## Overview

**Ting!** is a local-first, cross-platform mobile expense and subscription tracker built in Flutter (Material 3), defaulting to Indonesian Rupiah (`IDR`) with multi-currency ledger support and instant Base Currency switching.

### Design Direction
- **Aesthetic Anchor:** Dime-inspired monochromatic calm paired with DaySpend's effortless timeframe clarity and Today's Budget's unmistakable budget health signaling.
- **Default Theme:** **Dark-First (OLED)** using layered matte charcoal surfaces (`#0B0D0F` canvas, `#14171A` cards) that stay gentle on the eyes day and night. Full **Light Mode** token parity is defined for Flutter system-theme support.
- **Visual Restraint:** The chrome stays strictly monochromatic so color only speaks when it carries meaning—category squircles, spending charts, active auto-capture status, and budget warning/over-budget states.
- **Signature Craft:** Large centered tabular IDR hero totals, generous vertical breathing room, crisp `1px` hairline dividers, soft pastel vector squircles, and a floating bottom dock with an integrated center `+` quick-capture button.

---

## Colors

### Primary OLED Dark Palette (Default Preview Mode)

| Role | Token | Hex / Value | Usage |
| --- | --- | --- | --- |
| Canvas Background | `dark.background` | `#0B0D0F` | Root scaffold, screen canvas (stays calm even when over budget) |
| Card Surface | `dark.surface` | `#14171A` | Primary cards, grouped transaction containers, chart cards |
| Elevated Surface | `dark.surfaceElevated` | `#1C2024` | Floating dock, bottom sheets, inactive pills, input fields |
| Hairline Border | `dark.borderSubtle` | `#23282E` | `1px` card outlines, row dividers, dock outline |
| Strong Border | `dark.borderStrong` | `#323942` | Focused inputs, pressed states |
| Primary CTA / Active | `dark.primary` | `#F4F6F8` | Center `+` button, primary action buttons, active timeframe pill |
| Text on Primary | `dark.onPrimary` | `#0B0D0F` | Icons and labels inside high-contrast primary buttons/pills |
| Primary Text | `dark.textPrimary` | `#F4F6F8` | Hero amounts, merchant names, headings, expense amounts |
| Secondary Text | `dark.textSecondary` | `#9CA3AF` | Subtitles, card labels, inactive tab icons |
| Muted Text | `dark.textMuted` | `#7D8590` | `Rp` prefix, timestamps, `BCA · 14:20` metadata, placeholders (WCAG AA compliant on `#14171A`) |

### Paired Light Mode Palette (Flutter Dual-Theme Parity)

| Role | Token | Hex |
| --- | --- | --- |
| Canvas Background | `light.background` | `#F7F8FA` |
| Card Surface | `light.surface` | `#FFFFFF` |
| Elevated Surface | `light.surfaceElevated` | `#EEF0F4` |
| Hairline Border | `light.borderSubtle` | `#E5E7EB` |
| Primary CTA / Active | `light.primary` | `#111315` |
| Text on Primary | `light.onPrimary` | `#FFFFFF` |
| Primary Text | `light.textPrimary` | `#111315` |
| Secondary Text | `light.textSecondary` | `#525866` |
| Muted Text | `light.textMuted` | `#6E7685` |

### Semantic Status & Budget Health Tokens

| State | Dark Accent | Dark Tinted Surface | Dark Tinted Border | Light Accent | Usage |
| --- | --- | --- | --- | --- | --- |
| **Safe / Income / Live** | `#34D399` | `rgba(52, 211, 153, 0.10)` | `rgba(52, 211, 153, 0.26)` | `#059669` | Income (`+Rp`), budget `<80%`, active Android/Email sync dot |
| **Warning (80–99%)** | `#FBBF24` | `rgba(251, 191, 36, 0.10)` | `rgba(251, 191, 36, 0.28)` | `#D97706` | Budget card tint & bar at `≥80%`, subscription due in `≤3d` |
| **Danger (≥100% / Error)** | `#F87171` | `rgba(248, 113, 113, 0.12)` | `rgba(248, 113, 113, 0.32)` | `#DC2626` | Budget card tint & bar at `≥100%`, overdue sub, failed `raw_logs` alert |

### Category Accent Tokens (Pastel Squircle System)
Each category icon uses a **14% opacity tinted background** of its accent hex paired with the **100% accent hex** vector icon:
- **Food & Drink:** `#FB923C`
- **Transport:** `#38BDF8`
- **Bills & Utilities:** `#FACC15`
- **Subscriptions:** `#A78BFA`
- **Shopping:** `#F472B6`
- **Transfer & Others:** `#94A3B8`
- **Income:** `#34D399`

---

## Typography

- **Primary UI & Numeric Font:** `Plus Jakarta Sans` — clean geometric humanism that stays friendly like Dime while remaining crisp for long Indonesian Rupiah digit strings.
- **Technical / Debug Font:** `JetBrains Mono` — used strictly for `raw_logs` raw payloads, parser error reasons, and deduplication hashes.
- **Mandatory Numeric Alignment:** Enable OpenType `tabular-nums` (`FontFeature.tabularFigures()`) on every currency amount, date, percentage, and countdown.

### Type Scale

| Style | Font | Size / Line Height | Weight | Tracking | Usage |
| --- | --- | --- | --- | --- | --- |
| `Hero Amount` | Plus Jakarta Sans | `36px / 42px` | `700` | `-0.03em` | Centered Dashboard Total Spent & Subscription Monthly Fixed Cost |
| `Hero Prefix` | Plus Jakarta Sans | `20px / 24px` | `600` | `-0.01em` | Muted `Rp` currency prefix aligned to baseline/midline of hero numeral |
| `Screen Title` | Plus Jakarta Sans | `22px / 28px` | `700` | `-0.02em` | Top header title on Inbox, Subscriptions, Settings, Raw Logs |
| `Section Title` | Plus Jakarta Sans | `15px / 20px` | `600` | `-0.01em` | Card headers, date group dividers (`Today`, `Yesterday`) |
| `Row Amount` | Plus Jakarta Sans | `15px / 20px` | `600` | `-0.01em` | Right-aligned transaction & subscription amounts |
| `Body` | Plus Jakarta Sans | `14px / 20px` | `500` | `0em` | Merchant names, settings rows, rule keywords |
| `Caption / Meta` | Plus Jakarta Sans | `12px / 16px` | `500` | `+0.01em` | `BCA · 14:20`, pill switcher labels, chart ticks, status pills |
| `Mono Log` | JetBrains Mono | `12px / 18px` | `400` | `0em` | Raw notification/email/OCR payload inspection |

### Multi-Currency Formatting Rules
- **Natural per-currency formatting:**
  - Zero-decimal currencies (`IDR`, `JPY`, `KRW`, `VND`): integer-only display, never render `.00`/`,00` (`Rp 1.250.000`, `¥1,500`, `₩15,000`, `₫250.000`).
  - Decimal currencies (`USD`, `SGD`, `MYR`, `EUR`, `GBP`, `AUD`, etc.): preserve 2 fractional digits (`$1,250.50`, `$20.00`, `S$15.50`, `€1.250,50`, `RM 45.00`) on rows so vertical columns align cleanly under `tabular-nums`.
- **Prefix de-emphasis & quick switch:** Render the currency prefix (`Rp`, `$`, `S$`, `€`, `¥`) one step smaller and in `textMuted` (`#7D8590`) on Hero totals; on the Dashboard Hero, tapping the prefix opens the Base Currency picker bottom sheet without adding header chrome.
- **Sign & Color:** Expenses display `-Rp 45.000` / `-$20.00` in `textPrimary` (calm, non-punitive); Income displays `+Rp 2.500.000` / `+$120.00` in `semanticSafe` (`#34D399`).
- **Dual-line foreign row:** When a transaction or subscription's currency differs from the active Base Currency, display the original currency on line 1 (`-$20.00`) and the converted equivalent in `12px textMuted` on line 2 (`≈ -Rp 325.000`, or `-Rp 328.450` without `≈` when an exact bank-settled override is stored).
- **Compact notation:** Use `rb` / `jt` (`450 rb`, `1,2 jt`) for `IDR` and `K` / `M` (`1.5K`, `1.2M`) for other currencies **only** on constrained `fl_chart` axis labels; never abbreviate hero totals or transaction rows.

---

## Layout

- **Base Grid:** `4px` micro-unit, `8px` primary spacing rhythm.
- **Target Viewport:** Mobile-first (`390 × 844` baseline, responsive across `360px–430px` portrait Android & iOS screens).
- **Screen Margins:** `20px` horizontal padding (`padding-inline: 20px`) across all top-level screens.
- **Vertical Rhythm:** `20px` between major cards/sections; `16px` internal card padding; `12px` vertical padding inside transaction/list rows.
- **Safe Bottom Clearance:** Reserve `104px` bottom scroll padding (`bottom: 104px`) on all tabbed screens so the last list item clears the floating bottom dock comfortably.
- **Single-Column Discipline:** Mobile screens stay strictly single-column except for compact 2-column KPI mini-cards (`Income` | `Net`) and 3-column icon/category grids inside bottom sheets.

---

## Elevation & Depth

OLED Dark minimalism relies on **tonal surface stepping + `1px` crisp hairlines** rather than glowing drop shadows:
- **Level 0 (Canvas):** `#0B0D0F` — flat root background.
- **Level 1 (Cards & Grouped Lists):** `#14171A` with `1px solid #23282E` hairline border, zero drop shadow.
- **Level 2 (Interactive Chips / Inputs / Dock):** `#1C2024` with `1px solid #23282E` border. Floating dock uses subtle backdrop blur (`blur(16px)` over `rgba(20, 23, 26, 0.88)`) and a gentle dark anchor shadow (`0 10px 30px rgba(0, 0, 0, 0.45)`) to separate cleanly from scrolling rows.
- **Level 3 (Modal Bottom Sheets):** `#14171A` sheet with top `1px solid #23282E`, drag handle pill (`36 × 4px`, `#323942`), over `rgba(0, 0, 0, 0.65)` scrim.
- **Budget Alert Tint:** Only the **Monthly Budget Card** shifts its surface and `1px` border to translucent Amber (`≥80%`) or translucent Coral (`≥100%`). The page background remains `#0B0D0F`.

---

## Shapes

| Element | Radius | Notes |
| --- | --- | --- |
| Primary Cards & Chart Containers | `20px` | Soft, modern iOS/Material 3 balance |
| Modal Bottom Sheets (top corners) | `28px` | Generous tactile sheet curvature |
| Category Icon Squircles (`40 × 40px`) | `12px` | Smooth rounded square (`squircle` proportion) |
| Form Inputs & Search Bar | `14px` | Clean height (`48px` touch target) |
| Primary Buttons, Segmented Switchers, Filter Chips, Floating Dock | `999px` (Full Pill) | Crisp tactile pills matching Dime & DaySpend |
| Progress Bar Track & Fill | `999px` | `8px` height slim pill bar |

---

## Components

### 1. Floating Bottom Dock + Integrated Center `+` (Dime Signature)
- **Geometry:** Centered floating pill (`height: 64px`, `margin-inline: 24px`, `bottom: 20px` above safe area), `surfaceElevated` translucent fill, `1px solid borderSubtle`.
- **Slots (5 balanced positions):**
  1. `Dashboard` (home/pie rounded icon)
  2. `Transactions` (receipt/list rounded icon)
  3. **Center `+` Quick Capture Button:** `46 × 46px` solid circle in `primary` (`#F4F6F8` dark / `#111315` light) with `onPrimary` plus icon.
  4. `Subscriptions` (repeat/calendar rounded icon)
  5. `Settings` (sliders/gear rounded icon)
- **Active Tab State:** Icon shifts to `textPrimary` with a tiny `4px` indicator dot directly beneath it (icon-only clean dock, accessible tooltips/semantics in code).
- **Center `+` Action:** Opens the **Quick Entry Bottom Sheet** (inline Currency selector chip + Adaptive numeric keypad with `000` for 0-decimal currencies and `.` for 2-decimal currencies + Expense/Income pill + Merchant + Category + Source) with a prominent top pill button **"Scan / Import Receipt (OCR)"** for 1-tap receipt capture.

### 2. Dashboard Hero Header (F1 — Dime + DaySpend Synthesis)
- **Top Utility Bar (Horizontal Swipeable 3-Month Slider):**
  - Clean, arrow-free horizontal scrollable strip centered at the top showing **3 visible months at a time** (defaulting to the 3 most recent months, e.g., `Oct   Nov   Dec 2026`).
  - **Visual hierarchy:** Selected month renders bright (`15px`, `700`, `textPrimary` `#F4F6F8`); adjacent inactive months render muted (`14px`, `500`, `textMuted` `#7D8590`). No `<`/`>` chevron buttons and no pill borders.
  - **Interaction & Scroll Physics (Flutter implementation contract):** Horizontal snap-scroll / swipe gesture (`ListView` / `PageView` with `viewportFraction` showing 3 slots) + direct tap on any visible month to select it. Clamps cleanly at the current/latest month on the right (no scrolling into future months); applies a subtle soft horizontal edge fade on the left whenever older months exist to afford swiping without visual chrome.
  - **Zero Healthy-State Clutter:** Keep the header free of permanent `"Auto"` status badges when capture is healthy; surface a subtle coral exception indicator only when unreviewed failed logs exist or capture permission requires attention.
- **Centered Total Spent Hero:**
  - Muted eyebrow label: `Total Spent`
  - Large centered tabular figure: tappable currency prefix (`Rp` / `$`, `20px`, `textMuted`, subtle tap target to quick-switch Base Currency) + `4.285.000` (`36px`, `700`, `textPrimary`)
  - Compact pill switcher directly underneath (`Today` | `Week` | `Month` — active segment filled `primary` with `onPrimary` text, inactive `textSecondary`).
- **Monthly Budget Card:**
  - Header row: `Monthly Budget` (left) + `71% used` (right, semantic color).
  - Slim `8px` pill progress bar.
  - Sub-row: `Rp 1.715.000 left of Rp 6.000.000` (left) + subtle daily pace hint `~Rp 142.000/day` (right).
  - State shifts: `<80%` = default `#14171A` surface + mint bar; `80–99%` = translucent Amber card tint + Amber border & bar; `≥100%` = translucent Coral card tint + Coral border & bar (`Over by Rp 320.000`).
- **Compact Cashflow Pair (2-column row):** Side-by-side cards (`Income` with `+Rp` in mint, `Net` with `+/-Rp`).
- **Charts (`fl_chart`):**
  - **Daily Spending Trend:** Smooth rounded bar/area chart inside a `#14171A` card; muted horizontal gridlines (`#1F2429`), subtle compact Y-axis (`500 rb`, `1 jt`), active/today bar highlighted in `#F4F6F8`, others in `#2B3138`.
  - **Category Breakdown:** Thin-ring donut chart (`strokeWidth: 16px`, rounded caps, dark gap between segments) paired with a top-4 category legend showing color dot, name, share %, and tabular IDR amount.
- **Upcoming Subscriptions Card:** Compact list of the next 3 renewals within 14 days + right-aligned monthly fixed-cost summary (`Rp 348.000/mo`).

### 3. Transaction Row & 1-Tap Category Override (F2)
- **Grouping:** Clean date section headers (`Today`, `Yesterday`, `16 Dec`) with muted daily total on the right (`-Rp 185.000`). Rows inside a day sit in a unified `#14171A` rounded card (`20px`) separated by inset `1px` `#23282E` dividers.
- **Row Anatomy (2 lines max, `64px` min height):**
  - **Left (Tappable 1-Tap Category Target):** `40 × 40px` squircle (`radius: 12px`) filled with 14% category accent + `20px` **Material Symbols Rounded / Lucide** icon in 100% accent color. Tapping directly opens the **Quick Category Sheet** with an inline toggle chip: *"Always categorize `Fore Coffee` as `Food & Drink`"*.
  - **Center:**
    - Line 1: Merchant name (`14px`, `600`, `textPrimary`, single-line ellipsis).
    - Line 2: Subtle metadata (`12px`, `textMuted`): `BCA · 14:20` followed by a quiet `12px` monochrome capture-method micro-icon (`bolt` = Android Notif, `mail` = Email, `scan_line` = OCR, `sparkles` = iOS Shortcut, `file_spreadsheet` = Statement Import; omitted for Manual).
  - **Right:** Tabular amount (`15px`, `600`, `-Rp 45.000` / `-$20.00` in `textPrimary`, `+Rp 500.000` in `semanticSafe`). When `currency != baseCurrency`, stack a quiet `12px textMuted` converted line underneath (`≈ -Rp 325.000`, or exact `-Rp 328.450` when settled).

### 4. Subscriptions Screen (F3)
- **Hero Summary:** Centered **Monthly Fixed Cost** (`Rp 348.000 / mo`, normalized across weekly/monthly/yearly cycles) + active subscription count subtitle.
- **Renewal Cards:** Sorted by soonest `next_billing_date`. Left category/service squircle, service name + cycle (`Monthly · 22 Dec`), right amount + compact semantic countdown pill (`Due in 3d` in Amber, `Due today` / `Overdue` in Coral, `In 18d` in neutral elevated pill). Quick swipe or detail action for **"Mark Paid"**.

### 5. Categories & Auto-Categorization Rules (F4)
- Clean segmented switch (`Categories` | `Keyword Rules`).
- Category list displays squircle preview, icon, rule count, and tap-to-edit sheet.
- Keyword Rules rows show pattern chip (`"fore"`, `"starbucks"`, `"gofood"`) → arrow → target category squircle + priority badge, plus a compact top **"Test Sample Text"** live-preview input box.

### 6. Raw Logs Debugger (F5)
- Horizontal pill filter bar (`Failed`, `All`, `Parsed`, `Duplicate`, `Ignored`), defaulting to `Failed` when opened from a failure banner.
- Each log card shows source (`BCA`), capture micro-icon, timestamp, status pill, and a dark inset `JetBrains Mono` code block (`#0B0D0F` inside `#14171A` card) displaying the raw captured payload and `error_reason`.
- Inline bottom action row on failed logs: `Re-parse` (primary subtle pill), `Convert` (opens pre-filled Manual Entry), `Create Parser` (opens Custom Parsers builder pre-filled with sample text), `Ignore` (muted text action).

### 7. Settings & Ingestion Setup (F6)
- Grouped iOS/Dime-style `#14171A` settings sections (`1px` hairline dividers):
  - **Capture Channels:** Android Notification Access status (green dot `Active` / amber `Setup required`) + App Whitelist; Email Auto-Sync status + `"Sync Now"` button; iOS Shortcuts 1-click template & Back Tap checklist.
  - **Account Owner & First-Launch Prompt:** Optional one-time bottom sheet on first launch (`#14171A` elevated sheet, `1px solid #23282E`, drag handle pill, full-name text field, primary `Save` pill button + muted `Skip for now`) plus a **Your Name** row in Settings to edit Primary Name and optional Aliases chips.
  - **Currency & Exchange Rates:** Base Currency search picker (clean monochromatic ISO code badges like `IDR`, `USD`, `SGD` — no emoji flags), active exchange rates list with per-currency manual override and reset-to-market action, **"Refresh Rates Now"** button, and opt-in **"Auto-refresh daily"** toggle (default OFF).
  - **Budget & Reminders:** Monthly budget cap (in active Base Currency, auto-converted on Base Currency switch), daily reminder time.
  - **Data & Diagnostics:** Categories & Rules, Custom Parsers (Guided + Regex builder with currency selector and live tester), Raw Logs Debugger (with failed count badge), Backup & Export (Save/Restore full local backup v2 backwards-compatible with v1, Export to Excel `.xlsx` with original + Base Currency columns, and Bulk Import Bank Statement PDF/CSV/XLSX), Theme selector (`Dark`, `Light`, `System`).
  - **App Icon & Adaptive Splash:** Deep matte obsidian (`#090D10`) emblem featuring a crisp geometric white sliced **"T"** monogram accented by a semantic mint dot (`#34D399`) at top-right; adaptive matte Dark (`#0B0D0F`) / Light (`#F7F8FA`) launch splash displaying the centered Ting! emblem.

---

## Do's and Don'ts

### Do
- **Do** keep the `#0B0D0F` screen canvas calm and monochromatic; reserve vivid color strictly for category squircles, chart segments, and semantic states.
- **Do** enforce `tabular-nums` and natural per-currency formatting (`Rp 1.250.000` integer-only for zero-decimal currencies; `$20.00` with 2 decimals on rows for decimal currencies) on all financial amounts.
- **Do** limit transaction rows to 2 clean lines with quiet capture micro-icons rather than noisy multi-badge rows.
- **Do** treat the category squircle on every transaction row as a direct 1-tap override affordance.
- **Do** preserve `≥4.5:1` contrast (WCAG AA) for all labels and metadata in both OLED Dark and Light modes.

### Don't
- **Don't** turn the full screen background red on over-budget; confine warning/danger tints to the Monthly Budget card and progress bar.
- **Don't** add heavy neon glows, gradients on buttons, or drop shadows on flat OLED dark cards.
- **Don't** put colorful pill badges (`AUTO`, `EMAIL`, `OCR`) on every transaction row—use subtle monochrome micro-icons next to `Source · Time`.
- **Don't** invent features outside `docs/PRD.md` (no cloud sync banners, login/signup screens, credit score promos, or bank account linking paywalls).
- **Don't** mix Emoji and Vector icons in category squircles; stick exclusively to clean rounded vector icons (Material Symbols Rounded / Lucide).
