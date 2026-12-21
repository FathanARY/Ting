import Flutter
import UIKit
import UserNotifications
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        // Enable foreground presentation for local notifications (transaction alerts & bill reminders).
        UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate

        // iOS strictly requires all BGTaskScheduler launch handlers to be registered
        // BEFORE application(_:didFinishLaunchingWithOptions:) returns. Under UIScene,
        // Flutter registers plugins later during scene connection, so registering here
        // prevents an immediate NSInternalInconsistencyException crash (~500ms after boot)
        // when Dart schedules periodic bill reminders or email sync.
        WorkmanagerPlugin.setPluginRegistrantCallback { registry in
            GeneratedPluginRegistrant.register(with: registry)
        }
        WorkmanagerPlugin.registerPeriodicTask(
            withIdentifier: "ting.daily_bill_reminders",
            earliestBeginInSeconds: NSNumber(value: 24 * 60 * 60)
        )
        WorkmanagerPlugin.registerPeriodicTask(
            withIdentifier: "ting.periodic_email_sync",
            earliestBeginInSeconds: NSNumber(value: 30 * 60)
        )
        WorkmanagerPlugin.registerLaunchHandlers()

        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
        GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
        Task { @MainActor in
            TingPlatformBridge.shared.register(with: engineBridge.applicationRegistrar.messenger())
        }
    }

    override func application(
        _ app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        if TingPlatformBridge.shared.handleIncomingURL(url) {
            return true
        }
        return super.application(app, open: url, options: options)
    }
}
