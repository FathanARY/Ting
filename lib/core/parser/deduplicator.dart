import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/currency.dart';
import '../models/raw_input.dart';

/// Pure-Dart two-tier deduplication engine per docs/PRD.md Section 5.2.
///
/// - **Tier 1 (Exact Replay Hash):** `SHA-256(lowercase(sourceApp) + "|" + normalizedRawText + "|" + timestampTruncatedToMinuteUtc)`
/// - **Tier 2 (Cross-Channel & Cross-Currency Fuzzy Window):** `±5 minutes` window matching:
///   - Same currency: exact `amount` and `type` with compatible source apps.
///   - Cross currency: FX-converted amounts agreeing within `±5%` (covering bank FX markup)
///     with compatible sources, overlapping merchant tokens, or generic counterpart; merges
///     preserving foreign original `(amount, currency)` and recording actual bank charge in
///     `(settledAmount, settledCurrency)`.
class Deduplicator {
  const Deduplicator();

  static const Duration crossChannelWindow = Duration(minutes: 5);

  /// ±5% tolerance for cross-currency FX spread/markup between merchant receipt and bank charge.
  static const int crossCurrencyTolerancePercent = 5;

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
    'debit internasional',
    'international transaction',
    'foreign transaction',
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
  /// Returns a [Tier2MatchResult] if a same-currency or cross-currency duplicate
  /// is found, else `null`.
  Tier2MatchResult? findTier2Match({
    required ParsedTransaction incoming,
    required List<DedupCandidate> windowCandidates,
    FxRateTable fxRates = FxRateTable.bundled,
    String baseCurrency = CurrencyRegistry.defaultCode,
  }) {
    final incomingMs = incoming.timestamp.toUtc().millisecondsSinceEpoch;
    final maxDeltaMs = crossChannelWindow.inMilliseconds;
    final incomingCurr = CurrencyRegistry.normalizeCode(incoming.currency);
    final normBase = CurrencyRegistry.normalizeCode(baseCurrency);

    DedupCandidate? bestSameCurrency;
    int? bestSameDelta;

    DedupCandidate? bestCrossCurrency;
    int? bestCrossDelta;

    for (final existing in windowCandidates) {
      if (existing.type != incoming.type) continue;

      final delta = (existing.timestampMs - incomingMs).abs();
      if (delta > maxDeltaMs) continue;

      final existingCurr = CurrencyRegistry.normalizeCode(existing.currency);

      if (existingCurr == incomingCurr) {
        if (existing.amount != incoming.amount) continue;
        if (!_areSourcesCompatible(existing.sourceApp, incoming.sourceApp)) {
          continue;
        }
        if (bestSameDelta == null || delta < bestSameDelta) {
          bestSameDelta = delta;
          bestSameCurrency = existing;
        }
      } else {
        // Cross-currency fuzzy match (±5% via active FX rate table).
        final expectedInExisting = fxRates.convertMinor(
          amountMinor: incoming.amount,
          fromCurrency: incomingCurr,
          toCurrency: existingCurr,
        );
        if (expectedInExisting <= 0 || existing.amount <= 0) continue;

        final diff = (expectedInExisting - existing.amount).abs();
        if (diff * 100 > existing.amount * crossCurrencyTolerancePercent) {
          continue;
        }

        // Guard against false-merging unrelated merchants purchased minutes apart.
        final correlated = _areSourcesCompatible(
              existing.sourceApp,
              incoming.sourceApp,
            ) ||
            _hasMerchantOverlap(existing.merchant, incoming.merchant) ||
            _isGenericMerchant(existing.merchant) ||
            _isGenericMerchant(incoming.merchant);
        if (!correlated) continue;

        if (bestCrossDelta == null || delta < bestCrossDelta) {
          bestCrossDelta = delta;
          bestCrossCurrency = existing;
        }
      }
    }

    if (bestSameCurrency != null) {
      final enrichedSource = _pickBetterSource(
        existing: bestSameCurrency.sourceApp,
        incoming: incoming.sourceApp,
      );
      final enrichedMerchant = _pickBetterMerchant(
        existing: bestSameCurrency.merchant,
        incoming: incoming.merchant,
      );
      return Tier2MatchResult(
        existingTransactionId: bestSameCurrency.id,
        enrichedSourceApp:
            enrichedSource != bestSameCurrency.sourceApp ? enrichedSource : null,
        enrichedMerchant:
            enrichedMerchant != bestSameCurrency.merchant ? enrichedMerchant : null,
      );
    }

    if (bestCrossCurrency != null) {
      final existingCurr =
          CurrencyRegistry.normalizeCode(bestCrossCurrency.currency);
      final enrichedSource = _pickBankOrBetterSource(
        existing: bestCrossCurrency.sourceApp,
        incoming: incoming.sourceApp,
        existingIsBase: existingCurr == normBase,
        incomingIsBase: incomingCurr == normBase,
      );
      final enrichedMerchant = _pickBetterMerchant(
        existing: bestCrossCurrency.merchant,
        incoming: incoming.merchant,
      );

      // Canonical cross-currency merge rule:
      // Preserve the foreign original as `(amount, currency)` and record the
      // actual bank/base charge in `(settledAmount, settledCurrency)`.
      if (existingCurr == normBase && incomingCurr != normBase) {
        // Existing was the bank's Base-currency charge (e.g. IDR 328.450),
        // incoming is the foreign receipt (e.g. USD $20.00).
        return Tier2MatchResult(
          existingTransactionId: bestCrossCurrency.id,
          enrichedSourceApp:
              enrichedSource != bestCrossCurrency.sourceApp ? enrichedSource : null,
          enrichedMerchant:
              enrichedMerchant != bestCrossCurrency.merchant ? enrichedMerchant : null,
          enrichedAmount: incoming.amount,
          enrichedCurrency: incomingCurr,
          enrichedSettledAmount: bestCrossCurrency.amount,
          enrichedSettledCurrency: existingCurr,
          isCrossCurrencyMerge: true,
        );
      } else {
        // Existing was foreign (e.g. USD $20.00), incoming is bank charge (e.g. IDR 328.450),
        // or two foreign currencies -> keep existing primary and store incoming as settled.
        return Tier2MatchResult(
          existingTransactionId: bestCrossCurrency.id,
          enrichedSourceApp:
              enrichedSource != bestCrossCurrency.sourceApp ? enrichedSource : null,
          enrichedMerchant:
              enrichedMerchant != bestCrossCurrency.merchant ? enrichedMerchant : null,
          enrichedSettledAmount: incoming.amount,
          enrichedSettledCurrency: incomingCurr,
          isCrossCurrencyMerge: true,
        );
      }
    }

    return null;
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

  bool _isGenericMerchant(String merchant) {
    final norm = merchant.trim().toLowerCase();
    return norm.isEmpty || _genericMerchants.contains(norm);
  }

  bool _hasMerchantOverlap(String a, String b) {
    final tokensA = _significantTokens(a);
    final tokensB = _significantTokens(b);
    if (tokensA.isEmpty || tokensB.isEmpty) return false;
    for (final ta in tokensA) {
      for (final tb in tokensB) {
        if (ta == tb) return true;
        if (ta.length >= 4 && tb.length >= 4 && (ta.contains(tb) || tb.contains(ta))) {
          return true;
        }
      }
    }
    return false;
  }

  Set<String> _significantTokens(String raw) {
    const stop = {'pt', 'cv', 'inc', 'llc', 'ltd', 'com', 'plus', 'pro', 'pay', 'bill', 'the'};
    final cleaned = raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    if (cleaned.isEmpty) return const {};
    return cleaned
        .split(RegExp(r'\s+'))
        .where((t) => t.length >= 3 && !stop.contains(t))
        .toSet();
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

  String _pickBankOrBetterSource({
    required String existing,
    required String incoming,
    required bool existingIsBase,
    required bool incomingIsBase,
  }) {
    final better = _pickBetterSource(existing: existing, incoming: incoming);
    if (better != existing) return better;
    // If incoming is the bank's actual settlement charge in Base Currency and
    // existing came from a generic merchant email, prefer the bank as sourceApp.
    if (incomingIsBase &&
        !existingIsBase &&
        !_genericSources.contains(incoming.trim().toLowerCase()) &&
        incoming.trim().isNotEmpty) {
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

/// Output of a Tier-2 cross-channel (or cross-currency) merge decision.
class Tier2MatchResult {
  const Tier2MatchResult({
    required this.existingTransactionId,
    this.enrichedSourceApp,
    this.enrichedMerchant,
    this.enrichedAmount,
    this.enrichedCurrency,
    this.enrichedSettledAmount,
    this.enrichedSettledCurrency,
    this.isCrossCurrencyMerge = false,
  });

  final String existingTransactionId;
  final String? enrichedSourceApp;
  final String? enrichedMerchant;
  final int? enrichedAmount;
  final String? enrichedCurrency;
  final int? enrichedSettledAmount;
  final String? enrichedSettledCurrency;
  final bool isCrossCurrencyMerge;

  bool get hasEnrichment =>
      enrichedSourceApp != null ||
      enrichedMerchant != null ||
      enrichedAmount != null ||
      enrichedCurrency != null ||
      enrichedSettledAmount != null ||
      enrichedSettledCurrency != null;
}
