import AuthenticationServices
import Flutter
import PDFKit
import PhotosUI
import UIKit
import UniformTypeIdentifiers
import os

/// Thin iOS MethodChannel bridge servicing:
///  - `com.ting.app/ios_shortcuts`: App Groups queue drain/ack, Shortcuts readiness, deep link ping
///  - `com.ting.app/platform`: ASWebAuthenticationSession OAuth, external URL launch, Photo/Camera pick,
///    PDF page-1 rasterizer, native Share/Save export, and Document Picker restore
@MainActor
final class TingPlatformBridge: NSObject {
    static let shared = TingPlatformBridge()

    static let iosShortcutsChannelName = "com.ting.app/ios_shortcuts"
    static let platformChannelName = "com.ting.app/platform"

    private let logger = Logger(subsystem: "com.ting.app", category: "PlatformBridge")
    private var shortcutsChannel: FlutterMethodChannel?
    private var platformChannel: FlutterMethodChannel?

    private var pendingImageResult: FlutterResult?
    private var pendingBackupResult: FlutterResult?
    private var pendingStatementResult: FlutterResult?
    private var activeAuthSession: ASWebAuthenticationSession?
    private var activeAuthSessionId: UUID?
    private var pendingAuthResult: FlutterResult?

    private override init() {
        super.init()
    }

    func register(with messenger: FlutterBinaryMessenger) {
        let sChannel = FlutterMethodChannel(
            name: Self.iosShortcutsChannelName,
            binaryMessenger: messenger
        )
        sChannel.setMethodCallHandler { [weak self] call, result in
            Task { @MainActor in
                self?.handleShortcutsCall(call, result: result)
            }
        }
        shortcutsChannel = sChannel

        let pChannel = FlutterMethodChannel(
            name: Self.platformChannelName,
            binaryMessenger: messenger
        )
        pChannel.setMethodCallHandler { [weak self] call, result in
            Task { @MainActor in
                self?.handlePlatformCall(call, result: result)
            }
        }
        platformChannel = pChannel
    }

    func notifyQueueUpdated() {
        shortcutsChannel?.invokeMethod("onIosInputQueued", arguments: nil)
    }

    /// Handles `ting://ingest?source=...&text=...` and `ting://share-ingest` URLs by
    /// persisting payloads into the App Group queue first (zero-loss invariant) then pinging Flutter.
    @discardableResult
    func handleIncomingURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "ting" else { return false }
        let host = (url.host ?? "").lowercased()

        switch host {
        case "ingest":
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let queryItems = components?.queryItems ?? []
            let source = queryItems.first(where: { $0.name == "source" })?.value ?? "Unknown"
            let text = queryItems.first(where: { $0.name == "text" })?.value ?? ""
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                TingAppGroupQueue.shared.enqueue(
                    sourceApp: source,
                    captureMethod: "ios_shortcut",
                    rawText: text
                )
            }
            notifyQueueUpdated()
            return true

        case "share-ingest":
            notifyQueueUpdated()
            return true

        default:
            return false
        }
    }

    // MARK: - Shortcuts Channel

    private func handleShortcutsCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "getShortcutsStatus":
            let available: Bool
            if #available(iOS 16.0, *) {
                available = true
            } else {
                available = false
            }
            result([
                "appIntentsAvailable": available,
                "appGroupAvailable": TingAppGroupQueue.shared.isAppGroupAvailable,
                "pendingCount": TingAppGroupQueue.shared.pendingInputs().count,
            ])

        case "drainPendingIosInputs":
            let items = TingAppGroupQueue.shared.pendingInputs().map { $0.toChannelMap() }
            result(items)

        case "acknowledgeIosInputs":
            let args = call.arguments as? [String: Any]
            let ids = args?["ids"] as? [String] ?? []
            let removed = TingAppGroupQueue.shared.acknowledge(ids: ids)
            result(removed)

        case "openShortcutsApp":
            let args = call.arguments as? [String: Any]
            let customURL = (args?["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let targetString = customURL.isEmpty ? "shortcuts://create-shortcut" : customURL
            guard let url = URL(string: targetString) else {
                result(false)
                return
            }
            UIApplication.shared.open(url, options: [:]) { opened in
                result(opened)
            }

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Shared Platform Channel

    private func handlePlatformCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any]

        switch call.method {
        case "startWebAuthSession":
            guard
                let raw = args?["url"] as? String,
                let url = URL(string: raw),
                let rawScheme = args?["callbackScheme"] as? String
            else {
                result(
                    FlutterError(
                        code: "INVALID_ARGS",
                        message: "Missing OAuth URL or callback scheme",
                        details: nil
                    )
                )
                return
            }
            let callbackScheme = rawScheme.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !callbackScheme.isEmpty else {
                result(
                    FlutterError(
                        code: "INVALID_ARGS",
                        message: "Callback scheme must not be empty",
                        details: nil
                    )
                )
                return
            }
            startWebAuthSession(url: url, callbackScheme: callbackScheme, result: result)

        case "openExternalUrl":
            guard let raw = args?["url"] as? String, let url = URL(string: raw) else {
                result(false)
                return
            }
            UIApplication.shared.open(url, options: [:]) { opened in
                result(opened)
            }

        case "pickReceiptImage":
            presentPhotoPicker(result: result)

        case "captureReceiptPhoto":
            presentCamera(result: result)

        case "rasterizePdfFirstPage":
            let pdfPath = args?["path"] as? String ?? ""
            result(rasterizePdfFirstPage(pdfPath: pdfPath))

        case "saveExportFile", "shareExportFile":
            guard
                let typedData = args?["bytes"] as? FlutterStandardTypedData,
                let fileName = args?["fileName"] as? String
            else {
                result(false)
                return
            }
            presentShareSheet(data: typedData.data, fileName: fileName, result: result)

        case "pickBackupFile":
            presentBackupDocumentPicker(result: result)

        case "pickStatementFile":
            presentStatementDocumentPicker(result: result)

        case "extractPdfText":
            let pdfPath = args?["path"] as? String ?? ""
            let password = args?["password"] as? String
            Task.detached(priority: .userInitiated) {
                let payload = Self.extractPdfText(pdfPath: pdfPath, password: password)
                await MainActor.run {
                    result(payload)
                }
            }

        case "rasterizePdfPage":
            let pdfPath = args?["path"] as? String ?? ""
            let pageIndex = args?["pageIndex"] as? Int ?? 0
            let password = args?["password"] as? String
            result(rasterizePdfPage(pdfPath: pdfPath, pageIndex: pageIndex, password: password))

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let root = scenes.first(where: { $0.activationState == .foregroundActive })?.keyWindow?.rootViewController
            ?? scenes.first?.keyWindow?.rootViewController
        var top = root
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }

    private func receiptsCacheDir() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("receipts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func exportsCacheDir() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("exports", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func statementsCacheDir() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("statements", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func presentPhotoPicker(result: @escaping FlutterResult) {
        guard pendingImageResult == nil, let presenter = topViewController() else {
            result(nil)
            return
        }
        pendingImageResult = result
        var config = PHPickerConfiguration()
        config.selectionLimit = 1
        config.filter = .images
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        presenter.present(picker, animated: true)
    }

    private func presentCamera(result: @escaping FlutterResult) {
        guard
            pendingImageResult == nil,
            UIImagePickerController.isSourceTypeAvailable(.camera),
            let presenter = topViewController()
        else {
            result(nil)
            return
        }
        pendingImageResult = result
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = self
        presenter.present(picker, animated: true)
    }

    private func rasterizePdfFirstPage(pdfPath: String) -> String? {
        return rasterizePdfPage(pdfPath: pdfPath, pageIndex: 0, password: nil)
    }

    private func rasterizePdfPage(pdfPath: String, pageIndex: Int, password: String?) -> String? {
        guard !pdfPath.isEmpty, pageIndex >= 0 else { return nil }
        let pdfURL = URL(fileURLWithPath: pdfPath)
        guard let document = PDFDocument(url: pdfURL) else { return nil }
        if document.isLocked {
            guard let password, !password.isEmpty, document.unlock(withPassword: password) else {
                return nil
            }
        }
        guard let page = document.page(at: pageIndex) else { return nil }
        let bounds = page.bounds(for: .mediaBox)
        let scale: CGFloat = 2.0
        let targetSize = CGSize(
            width: min(max(bounds.width * scale, 600), 2200),
            height: min(max(bounds.height * scale, 600), 3200)
        )
        let image = page.thumbnail(of: targetSize, for: .mediaBox)
        guard let pngData = image.pngData() else { return nil }
        let outURL = receiptsCacheDir().appendingPathComponent("pdf_p\(pageIndex)_\(UUID().uuidString).png")
        do {
            try pngData.write(to: outURL, options: .atomic)
            return outURL.path
        } catch {
            logger.error("Failed to save rasterized PDF page")
            return nil
        }
    }

    nonisolated private static func extractPdfText(pdfPath: String, password: String?) -> [String: Any] {
        guard !pdfPath.isEmpty else {
            return ["status": "error", "pages": [String](), "pageCount": 0]
        }
        let pdfURL = URL(fileURLWithPath: pdfPath)
        guard let document = PDFDocument(url: pdfURL) else {
            return ["status": "error", "pages": [String](), "pageCount": 0]
        }
        if document.isLocked {
            guard let password, !password.isEmpty else {
                return ["status": "password_required", "pages": [String](), "pageCount": 0]
            }
            if !document.unlock(withPassword: password) {
                return ["status": "wrong_password", "pages": [String](), "pageCount": 0]
            }
        }
        let totalPages = document.pageCount
        let limit = min(totalPages, 50)
        var pages: [String] = []
        pages.reserveCapacity(limit)
        var totalChars = 0
        for index in 0..<limit {
            let text = document.page(at: index)?.string ?? ""
            pages.append(text)
            totalChars += text.trimmingCharacters(in: .whitespacesAndNewlines).count
        }
        let status = (totalChars < 30 && totalPages > 0) ? "empty_scanned" : "ok"
        return [
            "status": status,
            "pages": pages,
            "pageCount": totalPages,
        ]
    }

    private func presentShareSheet(
        data: Data,
        fileName: String,
        result: @escaping FlutterResult
    ) {
        guard let presenter = topViewController() else {
            result(false)
            return
        }
        let outURL = exportsCacheDir().appendingPathComponent(fileName)
        do {
            try data.write(to: outURL, options: .atomic)
        } catch {
            result(false)
            return
        }
        let activity = UIActivityViewController(activityItems: [outURL], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: presenter.view.bounds.midX,
                y: presenter.view.bounds.midY,
                width: 1,
                height: 1
            )
        }
        activity.completionWithItemsHandler = { _, completed, _, _ in
            result(completed)
        }
        presenter.present(activity, animated: true)
    }

    private func presentBackupDocumentPicker(result: @escaping FlutterResult) {
        guard pendingBackupResult == nil, pendingStatementResult == nil, let presenter = topViewController() else {
            result(nil)
            return
        }
        pendingBackupResult = result
        let types: [UTType] = [.json, .plainText, .data]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = self
        presenter.present(picker, animated: true)
    }

    private func presentStatementDocumentPicker(result: @escaping FlutterResult) {
        guard pendingBackupResult == nil, pendingStatementResult == nil, let presenter = topViewController() else {
            result(nil)
            return
        }
        pendingStatementResult = result
        var types: [UTType] = [.pdf, .commaSeparatedText, .plainText]
        if let xlsxType = UTType(filenameExtension: "xlsx") {
            types.append(xlsxType)
        }
        types.append(.spreadsheet)
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = self
        presenter.present(picker, animated: true)
    }

    private func startWebAuthSession(
        url: URL,
        callbackScheme: String,
        result: @escaping FlutterResult
    ) {
        if let existing = activeAuthSession {
            existing.cancel()
            activeAuthSession = nil
            activeAuthSessionId = nil
        }
        if let previousResult = pendingAuthResult {
            pendingAuthResult = nil
            previousResult(
                FlutterError(
                    code: "CANCELLED",
                    message: "Replaced by a new sign-in session",
                    details: nil
                )
            )
        }

        let sessionId = UUID()
        activeAuthSessionId = sessionId
        pendingAuthResult = result

        let session = ASWebAuthenticationSession(
            url: url,
            callbackURLScheme: callbackScheme
        ) { [weak self] callbackURL, error in
            Task { @MainActor in
                guard let self, self.activeAuthSessionId == sessionId else { return }
                self.activeAuthSessionId = nil
                self.activeAuthSession = nil
                guard let pending = self.pendingAuthResult else { return }
                self.pendingAuthResult = nil

                if let callbackURL {
                    pending(callbackURL.absoluteString)
                    return
                }

                if let authError = error as? ASWebAuthenticationSessionError,
                   authError.code == .canceledLogin
                {
                    pending(
                        FlutterError(
                            code: "CANCELLED",
                            message: "Google sign-in cancelled",
                            details: nil
                        )
                    )
                    return
                }

                pending(
                    FlutterError(
                        code: "AUTH_FAILED",
                        message: error?.localizedDescription ?? "Unable to complete Google sign-in",
                        details: nil
                    )
                )
            }
        }
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        activeAuthSession = session

        if !session.start() {
            activeAuthSessionId = nil
            activeAuthSession = nil
            let pending = pendingAuthResult
            pendingAuthResult = nil
            pending?(
                FlutterError(
                    code: "START_FAILED",
                    message: "Unable to open Google sign-in sheet",
                    details: nil
                )
            )
        }
    }
}

// MARK: - ASWebAuthenticationPresentationContextProviding

extension TingPlatformBridge: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let keyWindow = scenes.first(where: { $0.activationState == .foregroundActive })?.keyWindow
            ?? scenes.first?.keyWindow
        {
            return keyWindow
        }
        if let anyWindow = scenes.first?.windows.first {
            return anyWindow
        }
        return ASPresentationAnchor()
    }
}

// MARK: - PHPickerViewControllerDelegate

extension TingPlatformBridge: PHPickerViewControllerDelegate {
    nonisolated func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        Task { @MainActor in
            picker.dismiss(animated: true)
            guard let provider = results.first?.itemProvider,
                  provider.canLoadObject(ofClass: UIImage.self)
            else {
                let res = self.pendingImageResult
                self.pendingImageResult = nil
                res?(nil)
                return
            }

            provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
                Task { @MainActor in
                    guard let self else { return }
                    let res = self.pendingImageResult
                    self.pendingImageResult = nil
                    guard let image = object as? UIImage,
                          let data = image.jpegData(compressionQuality: 0.92)
                    else {
                        res?(nil)
                        return
                    }
                    let outURL = self.receiptsCacheDir()
                        .appendingPathComponent("picked_\(UUID().uuidString).jpg")
                    try? data.write(to: outURL, options: .atomic)
                    res?(outURL.path)
                }
            }
        }
    }
}

// MARK: - UIImagePickerControllerDelegate

extension TingPlatformBridge: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    nonisolated func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        Task { @MainActor in
            picker.dismiss(animated: true)
            let res = self.pendingImageResult
            self.pendingImageResult = nil
            res?(nil)
        }
    }

    nonisolated func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        let image = info[.originalImage] as? UIImage
        Task { @MainActor in
            picker.dismiss(animated: true)
            let res = self.pendingImageResult
            self.pendingImageResult = nil
            guard let image, let data = image.jpegData(compressionQuality: 0.92) else {
                res?(nil)
                return
            }
            let outURL = self.receiptsCacheDir()
                .appendingPathComponent("cam_\(UUID().uuidString).jpg")
            try? data.write(to: outURL, options: .atomic)
            res?(outURL.path)
        }
    }
}

// MARK: - UIDocumentPickerDelegate

extension TingPlatformBridge: UIDocumentPickerDelegate {
    nonisolated func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Task { @MainActor in
            if let res = self.pendingBackupResult {
                self.pendingBackupResult = nil
                res(nil)
            }
            if let res = self.pendingStatementResult {
                self.pendingStatementResult = nil
                res(nil)
            }
        }
    }

    nonisolated func documentPicker(
        _ controller: UIDocumentPickerViewController,
        didPickDocumentsAt urls: [URL]
    ) {
        let url = urls.first
        Task { @MainActor in
            if let res = self.pendingStatementResult {
                self.pendingStatementResult = nil
                guard let url else {
                    res(nil)
                    return
                }
                let fileName = url.lastPathComponent
                let ext = url.pathExtension.lowercased().isEmpty ? "csv" : url.pathExtension.lowercased()
                let destURL = self.statementsCacheDir()
                    .appendingPathComponent("stmt_\(UUID().uuidString).\(ext)")
                do {
                    if FileManager.default.fileExists(atPath: destURL.path) {
                        try FileManager.default.removeItem(at: destURL)
                    }
                    try FileManager.default.copyItem(at: url, to: destURL)
                    res([
                        "path": destURL.path,
                        "fileName": fileName,
                        "extension": ext,
                    ])
                } catch {
                    res(nil)
                }
                return
            }

            let res = self.pendingBackupResult
            self.pendingBackupResult = nil
            guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else {
                res?(nil)
                return
            }
            res?(text)
        }
    }
}
