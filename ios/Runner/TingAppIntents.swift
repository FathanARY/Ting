import AppIntents
import Foundation
import UniformTypeIdentifiers

/// Thin iOS 16+ AppIntents & AppShortcutsProvider (PRD Section 4.3).
/// Every intent writes raw inputs into the shared App Groups queue (`group.com.ting.app`)
/// and hands off to Flutter's single `IngestionPipeline`. Zero parsing logic lives here.
@available(iOS 16.0, *)
struct CaptureReceiptIntent: AppIntent {
    static let title: LocalizedStringResource = "Scan Receipt Screenshot"
    static let description = IntentDescription(
        "Sends a screenshot or receipt image to Ting for on-device OCR logging."
    )
    static let openAppWhenRun: Bool = true

    @Parameter(
        title: "Receipt Image",
        supportedTypeIdentifiers: [UTType.image.identifier, UTType.pdf.identifier]
    )
    var image: IntentFile

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let ext = image.filename.split(separator: ".").last.map(String.init) ?? "jpg"
        guard let savedPath = TingAppGroupQueue.shared.writeMediaDataToSharedContainer(
            image.data,
            fileExtension: ext
        ) else {
            return .result(dialog: "Could not save receipt image for Ting.")
        }

        TingAppGroupQueue.shared.enqueue(
            sourceApp: "Unknown",
            captureMethod: "ios_shortcut",
            imagePath: savedPath
        )
        await MainActor.run {
            TingPlatformBridge.shared.notifyQueueUpdated()
        }
        return .result(dialog: "Receipt sent to Ting.")
    }
}

@available(iOS 16.0, *)
struct IngestRawTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Transaction Text"
    static let description = IntentDescription(
        "Sends raw bank or e-wallet notification/SMS text to Ting for automatic parsing."
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Source App", default: "Unknown")
    var sourceApp: String

    @Parameter(title: "Transaction Text")
    var rawText: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .result(dialog: "No transaction text provided.")
        }

        TingAppGroupQueue.shared.enqueue(
            sourceApp: sourceApp,
            captureMethod: "ios_shortcut",
            rawText: trimmed
        )
        await MainActor.run {
            TingPlatformBridge.shared.notifyQueueUpdated()
        }
        return .result(dialog: "Queued transaction text for Ting.")
    }
}

@available(iOS 16.0, *)
struct QuickLogExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Quick Log Expense"
    static let description = IntentDescription(
        "Quickly logs an expense amount (IDR) and merchant into Ting."
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Amount (IDR)")
    var amountIdr: Int

    @Parameter(title: "Merchant or Note")
    var merchant: String

    @Parameter(title: "Source Account", default: "Cash")
    var sourceApp: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard amountIdr > 0 else {
            return .result(dialog: "Amount must be greater than zero.")
        }
        let cleanMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = cleanMerchant.isEmpty ? "Expense" : cleanMerchant
        // Formatted deterministically for Ting's shared pure-Dart TransactionParser.
        let syntheticText = "\(sourceApp): Pembayaran sebesar Rp \(amountIdr) di \(label) berhasil."

        TingAppGroupQueue.shared.enqueue(
            sourceApp: sourceApp,
            captureMethod: "ios_shortcut",
            rawText: syntheticText
        )
        await MainActor.run {
            TingPlatformBridge.shared.notifyQueueUpdated()
        }
        return .result(dialog: "Queued Rp \(amountIdr) at \(label) in Ting.")
    }
}

@available(iOS 16.0, *)
struct TingAppShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        if #available(iOS 17.0, *) {
            AppShortcut(
                intent: CaptureReceiptIntent(),
                phrases: [
                    "Scan receipt in \(.applicationName)",
                    "Log screenshot with \(.applicationName)",
                ],
                shortTitle: "Ting — Log Screenshot",
                systemImageName: "doc.text.viewfinder"
            )
            AppShortcut(
                intent: IngestRawTextIntent(),
                phrases: [
                    "Log transaction text in \(.applicationName)",
                ],
                shortTitle: "Log Text",
                systemImageName: "text.bubble"
            )
            AppShortcut(
                intent: QuickLogExpenseIntent(),
                phrases: [
                    "Quick log expense in \(.applicationName)",
                ],
                shortTitle: "Quick Entry",
                systemImageName: "plus.circle"
            )
        } else {
            AppShortcut(
                intent: CaptureReceiptIntent(),
                phrases: [
                    "Scan receipt in \(.applicationName)",
                    "Log screenshot with \(.applicationName)",
                ]
            )
            AppShortcut(
                intent: IngestRawTextIntent(),
                phrases: [
                    "Log transaction text in \(.applicationName)",
                ]
            )
            AppShortcut(
                intent: QuickLogExpenseIntent(),
                phrases: [
                    "Quick log expense in \(.applicationName)",
                ]
            )
        }
    }
}
