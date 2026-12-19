# Ting iOS Xcode Setup Checklist (macOS)

All Swift source files, entitlements, URL schemes (`ting://`), `AppIntents`, and `ShareExtension` code are ready in `ios/`. When opening `ios/Runner.xcworkspace` on macOS for personal sideloading, complete these 3 quick steps:

1. **Signing & App Group on `Runner`:**
   - Open `ios/Runner.xcworkspace` → select the `Runner` target → **Signing & Capabilities**.
   - Select your personal Apple Developer Team.
   - Verify **App Groups** includes `group.com.ting.app` (already defined in `ios/Runner/Runner.entitlements`).

2. **Attach the `ShareExtension` Target (Option C Share Sheet):**
   - In Xcode: **File → New → Target → Share Extension**, name it `ShareExtension`, Bundle ID `com.ting.app.ShareExtension`, Deployment Target **iOS 16.0**.
   - Replace the auto-generated `ShareViewController.swift` and `Info.plist` with the existing files in `ios/ShareExtension/`.
   - Under `ShareExtension` → **Signing & Capabilities** → **+ Capability → App Groups** → enable `group.com.ting.app` (matching `ios/ShareExtension/ShareExtension.entitlements`).

3. **Build & Verify on iPhone:**
   - Run `flutter run -d <your-iphone>` (or Archive/Run via Xcode).
   - Verify `Ting — Log Screenshot`, `Log Text`, and `Quick Entry` appear immediately inside the iOS **Shortcuts** app (and bind `Ting — Log Screenshot` to **Settings → Accessibility → Touch → Back Tap → Double Tap**).
