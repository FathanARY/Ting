# Ting iOS Setup & SideStore Sideload Guide

All Swift source files, `ALTAppGroups` / dynamic App Groups resolution, URL schemes (`ting://`), `AppIntents`, `PDFKit` statement extraction, and `ShareExtension` code are ready in `ios/`.

---

## Option 1 — Sideload with SideStore (No Mac Required)

1. **Build `Ting-iOS-SideStore.ipa` via GitHub Actions:**
   - Push this repository to GitHub (`git push origin main`).
   - Open your GitHub repo → **Actions** tab → select **Build iOS SideStore IPA** → click **Run workflow**.
   - Once complete, download the **`Ting-iOS-SideStore`** artifact ZIP and extract **`Ting-iOS-SideStore.ipa`** on your iPhone (Files app).
2. **Install via SideStore:**
   - Open **SideStore** on your iPhone → tap **`+`** → pick `Ting-iOS-SideStore.ipa`.
   - SideStore automatically re-signs the bundle ID and rewrites `ALTAppGroups` for your Free Apple ID (uses only **1 App ID**).
3. **Optional Back Tap Shortcut (30 seconds):**
   - Open **Ting → Settings → Shortcuts & Back Tap** (or Apple **Shortcuts** app → **Ting — Log Screenshot**).
   - Create a 2-action Shortcut: **Take Screenshot** → **Scan Receipt Screenshot (Ting)**.
   - Bind it in **iPhone Settings → Accessibility → Touch → Back Tap → Double Tap**.

---

## Option 2 — Build Locally in Xcode (macOS, Optional `ShareExtension`)

1. **Signing & App Group on `Runner`:**
   - Run `flutter pub get && cd ios && pod install && cd ..`.
   - Open `ios/Runner.xcworkspace` → select the `Runner` target → **Signing & Capabilities**.
   - Select your personal Apple Developer Team and verify **App Groups** (`group.com.ting.app`).
2. **Attach the `ShareExtension` Target (Option C Share Sheet, uses +1 App ID):**
   - In Xcode: **File → New → Target → Share Extension**, name it `ShareExtension`, Bundle ID `com.ting.app.ShareExtension`, Deployment Target **iOS 16.0**.
   - Replace the auto-generated `ShareViewController.swift` and `Info.plist` with the existing files in `ios/ShareExtension/`.
   - Under `ShareExtension` → **Signing & Capabilities** → **+ Capability → App Groups** → enable `group.com.ting.app` (matching `ios/ShareExtension/ShareExtension.entitlements`).
3. **Build & Verify on iPhone:**
   - Run `flutter run -d <your-iphone>` (or Archive/Run via Xcode).
