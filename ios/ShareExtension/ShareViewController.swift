import UIKit
import UniformTypeIdentifiers
import os

/// Thin iOS Share Extension (PRD Section 4.4 & AGENTS.md Section 3).
/// Accepts a shared receipt image, PDF, or text, copies it into App Group `group.com.ting.app`,
/// appends a `PendingIOSInput` queue record, and opens `ting://share-ingest`.
/// Zero OCR, regex parsing, deduplication, or categorization happens inside the extension.
@MainActor
final class ShareViewController: UIViewController {
    private let logger = Logger(subsystem: "com.ting.app", category: "ShareExtension")

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Task {
            await processSharedAttachments()
            openHostAppAndComplete()
        }
    }

    private func processSharedAttachments() async {
        guard let extensionItems = extensionContext?.inputItems as? [NSExtensionItem] else {
            return
        }

        for item in extensionItems {
            let attachments = item.attachments ?? []
            for provider in attachments {
                if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                    if let savedPath = await saveImageAttachment(from: provider) {
                        enqueue(rawText: nil, imagePath: savedPath)
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) {
                    if let savedPath = await saveFileAttachment(
                        from: provider,
                        typeIdentifier: UTType.pdf.identifier,
                        fallbackExtension: "pdf"
                    ) {
                        enqueue(rawText: nil, imagePath: savedPath)
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    if let text = await loadTextAttachment(from: provider) {
                        enqueue(rawText: text, imagePath: nil)
                    }
                }
            }
        }
    }

    private func saveImageAttachment(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { item, _ in
                if let url = item as? URL {
                    let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension
                    let saved = Self.copyIntoGroupContainer(from: url, fileExtension: ext)
                    continuation.resume(returning: saved)
                } else if let image = item as? UIImage, let data = image.jpegData(compressionQuality: 0.92) {
                    let saved = Self.writeIntoGroupContainer(data: data, fileExtension: "jpg")
                    continuation.resume(returning: saved)
                } else if let data = item as? Data {
                    let saved = Self.writeIntoGroupContainer(data: data, fileExtension: "jpg")
                    continuation.resume(returning: saved)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func saveFileAttachment(
        from provider: NSItemProvider,
        typeIdentifier: String,
        fallbackExtension: String
    ) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, _ in
                if let url = item as? URL {
                    let ext = url.pathExtension.isEmpty ? fallbackExtension : url.pathExtension
                    let saved = Self.copyIntoGroupContainer(from: url, fileExtension: ext)
                    continuation.resume(returning: saved)
                } else if let data = item as? Data {
                    let saved = Self.writeIntoGroupContainer(data: data, fileExtension: fallbackExtension)
                    continuation.resume(returning: saved)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func loadTextAttachment(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                let text = (item as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                continuation.resume(returning: (text?.isEmpty == false) ? text : nil)
            }
        }
    }

    private func enqueue(rawText: String?, imagePath: String?) {
        guard let groupURL = Self.resolvedGroupContainerURL() else {
            logger.error("App Group container is unavailable")
            return
        }

        let queueURL = groupURL.appendingPathComponent("pending_ios_inputs.json", isDirectory: false)
        struct Record: Codable {
            let id: String
            let sourceApp: String
            let captureMethod: String
            let rawText: String?
            let imagePath: String?
            let createdAtMs: Int64
        }

        let record = Record(
            id: UUID().uuidString,
            sourceApp: "Unknown",
            captureMethod: "ocr_share",
            rawText: rawText,
            imagePath: imagePath,
            createdAtMs: Int64(Date().timeIntervalSince1970 * 1000.0)
        )

        var coordError: NSError?
        NSFileCoordinator().coordinate(
            writingItemAt: queueURL,
            options: .forMerging,
            error: &coordError
        ) { url in
            var list = (try? Data(contentsOf: url))
                .flatMap { try? JSONDecoder().decode([Record].self, from: $0) } ?? []
            list.append(record)
            if let encoded = try? JSONEncoder().encode(list) {
                try? encoded.write(to: url, options: .atomic)
            }
        }
    }

    nonisolated private static func resolvedGroupContainerURL() -> URL? {
        var candidates: [String] = []
        if let altGroups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            for id in altGroups {
                let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, !candidates.contains(trimmed) {
                    candidates.append(trimmed)
                }
            }
        }
        if let bundleId = Bundle.main.bundleIdentifier, !bundleId.isEmpty {
            let hostBundleId = bundleId.hasSuffix(".ShareExtension")
                ? String(bundleId.dropLast(".ShareExtension".count))
                : bundleId
            let derived = "group.\(hostBundleId)"
            if !candidates.contains(derived) {
                candidates.append(derived)
            }
        }
        if !candidates.contains("group.com.ting.app") {
            candidates.append("group.com.ting.app")
        }
        for groupId in candidates {
            if let url = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: groupId
            ) {
                return url
            }
        }
        return nil
    }

    nonisolated private static func sharedMediaDir() -> URL? {
        guard let groupURL = resolvedGroupContainerURL() else {
            return nil
        }
        let dir = groupURL.appendingPathComponent("SharedMedia", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    nonisolated private static func copyIntoGroupContainer(from sourceURL: URL, fileExtension: String) -> String? {
        guard let dir = sharedMediaDir() else { return nil }
        let dest = dir.appendingPathComponent("share_\(UUID().uuidString).\(fileExtension)")
        do {
            try FileManager.default.copyItem(at: sourceURL, to: dest)
            return dest.path
        } catch {
            return nil
        }
    }

    nonisolated private static func writeIntoGroupContainer(data: Data, fileExtension: String) -> String? {
        guard let dir = sharedMediaDir() else { return nil }
        let dest = dir.appendingPathComponent("share_\(UUID().uuidString).\(fileExtension)")
        do {
            try data.write(to: dest, options: .atomic)
            return dest.path
        } catch {
            return nil
        }
    }

    private func openHostAppAndComplete() {
        if let url = URL(string: "ting://share-ingest") {
            var responder: UIResponder? = self
            let selector = sel_registerName("openURL:")
            while let current = responder {
                if current.responds(to: selector) {
                    _ = current.perform(selector, with: url)
                    break
                }
                responder = current.next
            }
        }
        extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }
}
