# Ting! iOS Setup & SideStore Sideload Guide

All Swift source files, `ALTAppGroups` / dynamic App Groups resolution, URL schemes (`ting://`), `AppIntents`, `PDFKit` statement extraction, and `ShareExtension` code are ready in `ios/`.

---

## Option 1 — Sideload with SideStore (No Mac Required)

### 1A. Build via Codemagic (Recommended — 500 free macOS M2 min/month)
1. Push this repository to GitHub (`git push origin main`).
2. Sign in to [codemagic.io](https://codemagic.io) with GitHub → **Add application** → select `TingApp` → choose **Flutter App (via `codemagic.yaml`)**.
3. Click **Start new build** → select branch `main` & workflow **`Ting! iOS SideStore IPA`**.
4. Once finished, download **`Ting-iOS-SideStore.ipa`** from the **Artifacts** tab (directly on your iPhone in Safari or via PC) → open **SideStore** → tap **`+`** → install.

### 1B. Build via GitHub Actions
1. Push this repository to GitHub (`git push origin main`).
2. Open your GitHub repo → **Actions** tab → select **Build iOS SideStore IPA** → click **Run workflow**.
3. Once complete, download the **`Ting-iOS-SideStore`** artifact ZIP and extract **`Ting-iOS-SideStore.ipa`** on your iPhone (Files app) → open **SideStore** → tap **`+`** → install.

### Optional Back Tap Shortcut (30 seconds on iPhone)
- Open **Ting! → Settings → Shortcuts & Back Tap** (or Apple **Shortcuts** app → **Ting! — Log Screenshot**).
- Create a 2-action Shortcut: **Take Screenshot** → **Scan Receipt Screenshot (Ting!)**.
- Bind it in **iPhone Settings → Accessibility → Touch → Back Tap → Double Tap**.

---

## Option 2 — Build Locally in Xcode (macOS, Optional `ShareExtension`)

1. **Signing & App Group on `Runner`:**
   - Run `flutter pub get` (all iOS plugins resolve automatically via Swift Package Manager — no CocoaPods needed).
   - Open `ios/Runner.xcodeproj` → select the `Runner` target → **Signing & Capabilities**.
   - Select your personal Apple Developer Team and verify **App Groups** (`group.com.ting.app`).
2. **Attach the `ShareExtension` Target (Option C Share Sheet, uses +1 App ID):**
   - In Xcode: **File → New → Target → Share Extension**, name it `ShareExtension`, Bundle ID `com.ting.app.ShareExtension`, Deployment Target **iOS 16.0**.
   - Replace the auto-generated `ShareViewController.swift` and `Info.plist` with the existing files in `ios/ShareExtension/`.
   - Under `ShareExtension` → **Signing & Capabilities** → **+ Capability → App Groups** → enable `group.com.ting.app` (matching `ios/ShareExtension/ShareExtension.entitlements`).
3. **Build & Verify on iPhone:**
   - Run `flutter run -d <your-iphone>` (or Archive/Run via Xcode).
