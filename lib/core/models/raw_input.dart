import 'domain_enums.dart';

/// Standardized payload emitted by every ingestion channel (Android Notification,
/// Email Auto-Sync, Share Sheet OCR, iOS Shortcuts, or Manual/Simulator).
class RawInput {
  const RawInput({
    required this.sourceApp,
    required this.rawText,
    required this.timestamp,
    required this.captureMethod,
    this.externalRef,
  });

  /// Normalized origin (e.g. `BCA`, `blu`, `Jago`, `GoPay`, `OVO`, `DANA`, `Unknown`).
  final String sourceApp;

  /// Full unmodified text from notification, email body/subject, OCR, or shortcut.
  final String rawText;

  /// Event timestamp. Stored in UTC epoch ms and rendered in local timezone.
  final DateTime timestamp;

  /// Ingestion channel that produced this payload.
  final CaptureMethod captureMethod;

  /// Optional external deduplication reference (Gmail msg ID, Android notif key).
  final String? externalRef;
}

/// Deterministic parse output from `TransactionParser`.
class ParsedTransaction {
  const ParsedTransaction({
    required this.amount,
    required this.type,
    required this.merchant,
    required this.sourceApp,
    required this.timestamp,
    this.currency = 'IDR',
    this.confidence = 1.0,
    this.matchedTemplate,
  });

  /// Strictly integer minor units (`> 0`) for [currency]
  /// (e.g., whole Rupiah for `IDR`, cents for `USD`/`SGD`/`EUR`).
  final int amount;
  final String currency;
  final TransactionType type;
  final String merchant;
  final String sourceApp;
  final DateTime timestamp;

  /// Parser confidence (`0.0` to `1.0`).
  final double confidence;

  /// Optional identifier of the bank/e-wallet template that matched (for diagnostics).
  final String? matchedTemplate;
}

/// Result wrapper returned by `TransactionParser.parse`.
sealed class ParseOutcome {
  const ParseOutcome();
}

final class ParseSuccess extends ParseOutcome {
  const ParseSuccess(this.transaction);
  final ParsedTransaction transaction;
}

/// Payload was explicitly rejected as non-financial (OTP, promo, chat, verification).
final class ParseIgnored extends ParseOutcome {
  const ParseIgnored(this.reason);
  final String reason;
}

/// Payload looked financial (or ambiguous) but could not yield a reliable integer IDR amount.
final class ParseFailed extends ParseOutcome {
  const ParseFailed(this.reason);
  final String reason;
}

/// Pure-Dart representation of an auto-categorization rule evaluated by `AutoCategorizer`.
class CategoryRuleSpec {
  const CategoryRuleSpec({
    required this.id,
    required this.categoryId,
    required this.pattern,
    required this.isRegex,
    required this.priority,
  });

  final String id;
  final String categoryId;
  final String pattern;
  final bool isRegex;
  final int priority;
}

/// Match result returned by `AutoCategorizer.match`.
class CategoryMatchResult {
  const CategoryMatchResult({
    required this.categoryId,
    required this.ruleId,
    required this.matchedPattern,
  });

  final String categoryId;
  final String ruleId;
  final String matchedPattern;
}

/// Lightweight candidate snapshot used by `Deduplicator` so deduplication stays pure Dart.
class DedupCandidate {
  const DedupCandidate({
    required this.id,
    required this.amount,
    required this.type,
    required this.merchant,
    required this.sourceApp,
    required this.timestampMs,
    this.currency = 'IDR',
    this.settledAmount,
    this.settledCurrency,
    this.rawHash,
  });

  final String id;
  final int amount;
  final String currency;
  final int? settledAmount;
  final String? settledCurrency;
  final TransactionType type;
  final String merchant;
  final String sourceApp;
  final int timestampMs;
  final String? rawHash;
}
