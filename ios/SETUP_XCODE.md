# Ting! iOS Setup & SideStore Sideload Guide

All Swift source files, `ALTAppGroups` / dynamic App Groups resolution, URL schemes (`ting://`), `AppIntents`, `PDFKit` statement extraction, and `ShareExtension` code are ready in `ios/`.

---

## Option 1 — Sideload with SideStore (No Mac Required)

### 1A. Build & Auto-Publish via Codemagic (Recommended — 500 free macOS M2 min/month)
1. Sign in to [codemagic.io](https://codemagic.io) with GitHub → **Add application** → select `TingApp` → choose **Flutter App (via `codemagic.yaml`)**.
2. *(One-time setup for automatic GitHub Release upload)*:
   - Create a GitHub **Fine-Grained Personal Access Token** (`github.com/settings/tokens?type=beta`) scoped strictly to **`TingApp`** with **Repository permissions → Contents: Read and write**.
   - In Codemagic → **App settings → Environment variables**, add:
     - **Variable name:** `GITHUB_TOKEN`
     - **Variable value:** your token (check **Secure**)
     - **Group:** `github_release`
3. Click **Start new build** → select branch `main` (or tag `v*`) & workflow **`Ting! Release (Android + iOS)`**.
   - Codemagic builds both the Android APKs (`Ting-vX.Y.Z-*.apk`) and `Ting-vX.Y.Z-iOS-SideStore.ipa` in one run, automatically uploads them to the matching GitHub Release (e.g., `v1.1.0` from `CM_TAG` or `pubspec.yaml`) with `RELEASE_NOTES.md`, and updates `SHA256SUMS.txt`.
   - Future `v*` git tags also trigger Codemagic automatically!
4. Download **`Ting-vX.Y.Z-iOS-SideStore.ipa`** from [GitHub Releases](https://github.com/FathanARY/TingApp/releases/latest) (or Codemagic **Artifacts**) on your iPhone → open **SideStore** → tap **`+`** → install.

### 1B. Build via GitHub Actions
1. Push this repository to GitHub (`git push origin main`).
2. Open your GitHub repo → **Actions** tab → select **Build iOS SideStore IPA** → click **Run workflow**.
3. Once complete, download the **`Ting-iOS-SideStore-v*`** artifact ZIP and extract **`Ting-vX.Y.Z-iOS-SideStore.ipa`** on your iPhone (Files app) → open **SideStore** → tap **`+`** → install.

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
