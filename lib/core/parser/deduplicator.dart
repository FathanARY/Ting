import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/raw_input.dart';

/// Pure-Dart two-tier deduplication engine per docs/PRD.md Section 5.2.
///
/// - **Tier 1 (Exact Replay Hash):** `SHA-256(lowercase(sourceApp) + "|" + normalizedRawText + "|" + timestampTruncatedToMinuteUtc)`
/// - **Tier 2 (Cross-Channel Fuzzy Window):** `±5 minutes` window matching exact `amount` and `type`
///   with compatible source apps (or generic/unknown OCR sources), producing a non-destructive enrichment patch.
class Deduplicator {
  const Deduplicator();

  static const Duration crossChannelWindow = Duration(minutes: 5);

  static const Set<String> _genericSources = {
    'unknown',
    'qris',
    'receipt scan',
    'ocr',
  };

  static const Set<String> _genericMerchants = {
    'unknown',
    'qris',
    'qris payment',
    'transfer',
    'payment',
    'pembayaran',
    'bca',
    'blu',
    'bank jago',
    'seabank',
    'jenius',
    'gopay',
    'ovo',
    'dana',
    'shopeepay',
    'mandiri',
    'bri',
    'bni',
    'receipt scan',
  };

  /// Computes deterministic Tier-1 `raw_hash` (hex SHA-256).
  static String computeRawHash({
    required String sourceApp,
    required String rawText,
    required DateTime timestamp,
  }) {
    final utc = timestamp.toUtc();
    final truncatedMinute = DateTime.utc(
      utc.year,
      utc.month,
      utc.day,
      utc.hour,
      utc.minute,
    ).millisecondsSinceEpoch;
    final normalizedSource = sourceApp.trim().toLowerCase();
    final normalizedText =
        rawText.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final material = '$normalizedSource|$normalizedText|$truncatedMinute';
    return sha256.convert(utf8.encode(material)).toString();
  }

  /// Evaluates existing transactions inside the `±5 min` window against [incoming].
  /// Returns a [Tier2MatchResult] if a cross-channel duplicate is found, else `null`.
  Tier2MatchResult? findTier2Match({
    required ParsedTransaction incoming,
    required List<DedupCandidate> windowCandidates,
  }) {
    final incomingMs = incoming.timestamp.toUtc().millisecondsSinceEpoch;
    final maxDeltaMs = crossChannelWindow.inMilliseconds;

    DedupCandidate? bestMatch;
    int? bestDelta;

    for (final existing in windowCandidates) {
      if (existing.amount != incoming.amount) continue;
      if (existing.type != incoming.type) continue;

      final delta = (existing.timestampMs - incomingMs).abs();
      if (delta > maxDeltaMs) continue;

      if (!_areSourcesCompatible(existing.sourceApp, incoming.sourceApp)) {
        continue;
      }

      if (bestDelta == null || delta < bestDelta) {
        bestDelta = delta;
        bestMatch = existing;
      }
    }

    if (bestMatch == null) return null;

    final enrichedSource = _pickBetterSource(
      existing: bestMatch.sourceApp,
      incoming: incoming.sourceApp,
    );
    final enrichedMerchant = _pickBetterMerchant(
      existing: bestMatch.merchant,
      incoming: incoming.merchant,
    );

    return Tier2MatchResult(
      existingTransactionId: bestMatch.id,
      enrichedSourceApp:
          enrichedSource != bestMatch.sourceApp ? enrichedSource : null,
      enrichedMerchant:
          enrichedMerchant != bestMatch.merchant ? enrichedMerchant : null,
    );
  }

  bool _areSourcesCompatible(String a, String b) {
    final normA = a.trim().toLowerCase();
    final normB = b.trim().toLowerCase();
    if (normA == normB) return true;
    if (_genericSources.contains(normA) || _genericSources.contains(normB)) {
      return true;
    }
    return false;
  }

  String _pickBetterSource({
    required String existing,
    required String incoming,
  }) {
    final existingGeneric = _genericSources.contains(existing.trim().toLowerCase());
    final incomingGeneric = _genericSources.contains(incoming.trim().toLowerCase());
    if (existingGeneric && !incomingGeneric && incoming.trim().isNotEmpty) {
      return incoming.trim();
    }
    return existing;
  }

  String _pickBetterMerchant({
    required String existing,
    required String incoming,
  }) {
    final normExisting = existing.trim().toLowerCase();
    final normIncoming = incoming.trim().toLowerCase();
    if (normIncoming.isEmpty) return existing;

    final existingGeneric =
        normExisting.isEmpty || _genericMerchants.contains(normExisting);
    final incomingGeneric = _genericMerchants.contains(normIncoming);

    if (existingGeneric && !incomingGeneric) {
      return incoming.trim();
    }
    // If both are non-generic, keep existing unless incoming is clearly more descriptive
    // and starts with the existing prefix (e.g. "Fore Coffee" -> "Fore Coffee Sudirman").
    if (!existingGeneric &&
        !incomingGeneric &&
        normIncoming.startsWith(normExisting) &&
        incoming.trim().length > existing.trim().length) {
      return incoming.trim();
    }
    return existing;
  }
}

/// Output of a Tier-2 cross-channel merge decision.
class Tier2MatchResult {
  const Tier2MatchResult({
    required this.existingTransactionId,
    this.enrichedSourceApp,
    this.enrichedMerchant,
  });

  final String existingTransactionId;
  final String? enrichedSourceApp;
  final String? enrichedMerchant;

  bool get hasEnrichment =>
      enrichedSourceApp != null || enrichedMerchant != null;
}
