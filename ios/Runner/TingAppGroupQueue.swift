import Foundation
import os

/// Shared value model stored inside the App Groups container (`group.com.ting.app`)
/// for crash-safe handoff from `ShareExtension`, `AppIntents`, and `ting://` deep links
/// into Flutter's `IngestionPipeline` (PRD Sections 4.3, 4.4 & 7).
struct PendingIOSInput: Codable, Sendable, Equatable {
    let id: String
    let sourceApp: String
    let captureMethod: String // "ios_shortcut" | "ocr_share"
    let rawText: String?
    let imagePath: String?
    let createdAtMs: Int64

    func toChannelMap() -> [String: Any] {
        var map: [String: Any] = [
            "id": id,
            "sourceApp": sourceApp,
            "captureMethod": captureMethod,
            "createdAtMs": createdAtMs,
        ]
        if let rawText {
            map["rawText"] = rawText
        }
        if let imagePath {
            map["imagePath"] = imagePath
        }
        return map
    }
}

/// Coordinates crash-safe, cross-process FIFO reads and writes on `pending_ios_inputs.json`
/// inside the resolved App Group container (`ALTAppGroups` for SideStore/AltStore resigning,
/// `TingAppGroupIdentifier`, or default `group.com.ting.app`). Performs zero transaction parsing.
final class TingAppGroupQueue: Sendable {
    static let defaultAppGroupId = "group.com.ting.app"
    static let shared = TingAppGroupQueue()

    private let logger = Logger(subsystem: "com.ting.app", category: "AppGroupQueue")
    private let queueFileName = "pending_ios_inputs.json"
    private let sharedMediaFolder = "SharedMedia"

    private init() {}

    /// Dynamically resolves the active App Group ID so SideStore / AltStore Free Apple ID
    /// re-signing (which rewrites `ALTAppGroups` and bundle IDs) works out of the box.
    static func resolvedAppGroupIds() -> [String] {
        var candidates: [String] = []
        if let altGroups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            for id in altGroups {
                let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, !candidates.contains(trimmed) {
                    candidates.append(trimmed)
                }
            }
        }
        if let configured = Bundle.main.object(forInfoDictionaryKey: "TingAppGroupIdentifier") as? String {
            let trimmed = configured.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !candidates.contains(trimmed) {
                candidates.append(trimmed)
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
        if !candidates.contains(defaultAppGroupId) {
            candidates.append(defaultAppGroupId)
        }
        return candidates
    }

    var isAppGroupAvailable: Bool {
        containerURL() != nil
    }

    func containerURL() -> URL? {
        for groupId in Self.resolvedAppGroupIds() {
            if let url = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: groupId
            ) {
                return url
            }
        }
        return nil
    }

    private func storageRootURL() -> URL {
        if let groupURL = containerURL() {
            return groupURL
        }
        // Fallback to local app support directory if App Groups isn't signed yet during local simulator dev.
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    private func queueFileURL() -> URL {
        storageRootURL().appendingPathComponent(queueFileName, isDirectory: false)
    }

    func sharedMediaDirectoryURL() -> URL {
        let dir = storageRootURL().appendingPathComponent(sharedMediaFolder, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Copies a shared image or PDF into the shared App Group container so the host Flutter
    /// process can read it cleanly after the Share Extension or Shortcut finishes.
    func copyMediaToSharedContainer(from sourceURL: URL, preferredExtension: String) -> String? {
        let ext = preferredExtension.isEmpty ? "jpg" : preferredExtension
        let destination = sharedMediaDirectoryURL()
            .appendingPathComponent("ios_\(UUID().uuidString).\(ext)", isDirectory: false)
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: sourceURL, to: destination)
            return destination.path
        } catch {
            logger.error("Failed to copy media into App Group container")
            return nil
        }
    }

    func writeMediaDataToSharedContainer(_ data: Data, fileExtension: String) -> String? {
        let ext = fileExtension.isEmpty ? "jpg" : fileExtension
        let destination = sharedMediaDirectoryURL()
            .appendingPathComponent("ios_\(UUID().uuidString).\(ext)", isDirectory: false)
        do {
            try data.write(to: destination, options: .atomic)
            return destination.path
        } catch {
            logger.error("Failed to write media data into App Group container")
            return nil
        }
    }

    @discardableResult
    func enqueue(
        sourceApp: String = "Unknown",
        captureMethod: String,
        rawText: String? = nil,
        imagePath: String? = nil,
        createdAt: Date = Date()
    ) -> PendingIOSInput {
        let item = PendingIOSInput(
            id: UUID().uuidString,
            sourceApp: sourceApp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Unknown"
                : sourceApp.trimmingCharacters(in: .whitespacesAndNewlines),
            captureMethod: captureMethod,
            rawText: rawText?.trimmingCharacters(in: .whitespacesAndNewlines),
            imagePath: imagePath,
            createdAtMs: Int64(createdAt.timeIntervalSince1970 * 1000.0)
        )

        var coordinatorError: NSError?
        let fileURL = queueFileURL()
        NSFileCoordinator().coordinate(
            writingItemAt: fileURL,
            options: .forMerging,
            error: &coordinatorError
        ) { coordinatedURL in
            var existing = readUnlocked(from: coordinatedURL)
            existing.append(item)
            writeUnlocked(existing, to: coordinatedURL)
        }
        return item
    }

    func pendingInputs() -> [PendingIOSInput] {
        var coordinatorError: NSError?
        var items: [PendingIOSInput] = []
        let fileURL = queueFileURL()
        NSFileCoordinator().coordinate(
            readingItemAt: fileURL,
            options: [],
            error: &coordinatorError
        ) { coordinatedURL in
            items = readUnlocked(from: coordinatedURL)
        }
        return items.sorted { $0.createdAtMs < $1.createdAtMs }
    }

    /// Removes only committed IDs and cleans up their temporary media files.
    @discardableResult
    func acknowledge(ids: [String]) -> Int {
        guard !ids.isEmpty else { return 0 }
        let idSet = Set(ids)
        var removedCount = 0
        var pathsToCleanup: [String] = []
        var coordinatorError: NSError?
        let fileURL = queueFileURL()

        NSFileCoordinator().coordinate(
            writingItemAt: fileURL,
            options: .forMerging,
            error: &coordinatorError
        ) { coordinatedURL in
            let existing = readUnlocked(from: coordinatedURL)
            var remaining: [PendingIOSInput] = []
            remaining.reserveCapacity(existing.count)
            for item in existing {
                if idSet.contains(item.id) {
                    removedCount += 1
                    if let path = item.imagePath {
                        pathsToCleanup.append(path)
                    }
                } else {
                    remaining.append(item)
                }
            }
            writeUnlocked(remaining, to: coordinatedURL)
        }

        let sharedDirPath = sharedMediaDirectoryURL().path
        for path in pathsToCleanup where path.hasPrefix(sharedDirPath) {
            try? FileManager.default.removeItem(atPath: path)
        }
        return removedCount
    }

    private func readUnlocked(from url: URL) -> [PendingIOSInput] {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            return []
        }
        return (try? JSONDecoder().decode([PendingIOSInput].self, from: data)) ?? []
    }

    private func writeUnlocked(_ items: [PendingIOSInput], to url: URL) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
