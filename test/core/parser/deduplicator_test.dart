import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/models/domain_enums.dart';
import 'package:ting/core/models/raw_input.dart';
import 'package:ting/core/parser/deduplicator.dart';

void main() {
  const dedup = Deduplicator();

  group('Deduplicator Tier 1 — Exact Replay Hash', () {
    test('produces identical SHA-256 within same minute regardless of whitespace', () {
      final h1 = Deduplicator.computeRawHash(
        sourceApp: 'BCA',
        rawText: 'myBCA: Pembayaran QRIS Rp 38.000 di FORE COFFEE berhasil.',
        timestamp: DateTime.utc(2026, 12, 19, 7, 20, 5),
      );
      final h2 = Deduplicator.computeRawHash(
        sourceApp: ' bca ',
        rawText: '  myBCA:  Pembayaran   QRIS Rp 38.000 di FORE COFFEE berhasil. ',
        timestamp: DateTime.utc(2026, 12, 19, 7, 20, 58),
      );
      final h3 = Deduplicator.computeRawHash(
        sourceApp: 'BCA',
        rawText: 'myBCA: Pembayaran QRIS Rp 38.000 di FORE COFFEE berhasil.',
        timestamp: DateTime.utc(2026, 12, 19, 7, 21, 0),
      );

      expect(h1, equals(h2));
      expect(h1.length, 64);
      expect(h1, isNot(equals(h3)));
    });
  });

  group('Deduplicator Tier 2 — Cross-Channel ±5 Min Window', () {
    final baseTime = DateTime.utc(2026, 12, 19, 7, 20, 0);

    test('merges Android Notification + Email within 5 minutes', () {
      final existing = DedupCandidate(
        id: 'tx-1',
        amount: 38000,
        type: TransactionType.expense,
        merchant: 'Fore Coffee',
        sourceApp: 'BCA',
        timestampMs: baseTime.millisecondsSinceEpoch,
      );

      final incomingEmail = ParsedTransaction(
        amount: 38000,
        type: TransactionType.expense,
        merchant: 'Fore Coffee Sudirman',
        sourceApp: 'BCA',
        timestamp: baseTime.add(const Duration(minutes: 2)),
      );

      final match = dedup.findTier2Match(
        incoming: incomingEmail,
        windowCandidates: [existing],
      );

      expect(match, isNotNull);
      expect(match!.existingTransactionId, 'tx-1');
      expect(match.enrichedMerchant, 'Fore Coffee Sudirman');
      expect(match.enrichedSourceApp, isNull);
    });

    test('merges iOS OCR (Unknown source) + Email within 5 minutes and enriches fields', () {
      final existingOcr = DedupCandidate(
        id: 'tx-ocr',
        amount: 249000,
        type: TransactionType.expense,
        merchant: 'QRIS',
        sourceApp: 'Unknown',
        timestampMs: baseTime.millisecondsSinceEpoch,
      );

      final incomingEmail = ParsedTransaction(
        amount: 249000,
        type: TransactionType.expense,
        merchant: 'Uniqlo Grand Indonesia',
        sourceApp: 'BCA',
        timestamp: baseTime.add(const Duration(minutes: 4, seconds: 30)),
      );

      final match = dedup.findTier2Match(
        incoming: incomingEmail,
        windowCandidates: [existingOcr],
      );

      expect(match, isNotNull);
      expect(match!.existingTransactionId, 'tx-ocr');
      expect(match.enrichedSourceApp, 'BCA');
      expect(match.enrichedMerchant, 'Uniqlo Grand Indonesia');
    });

    test('does not merge transactions more than 5 minutes apart', () {
      final existing = DedupCandidate(
        id: 'tx-1',
        amount: 38000,
        type: TransactionType.expense,
        merchant: 'Fore Coffee',
        sourceApp: 'BCA',
        timestampMs: baseTime.millisecondsSinceEpoch,
      );

      final laterTx = ParsedTransaction(
        amount: 38000,
        type: TransactionType.expense,
        merchant: 'Fore Coffee',
        sourceApp: 'BCA',
        timestamp: baseTime.add(const Duration(minutes: 6)),
      );

      final match = dedup.findTier2Match(
        incoming: laterTx,
        windowCandidates: [existing],
      );
      expect(match, isNull);
    });

    test('does not merge incompatible sources or mismatched types/amounts', () {
      final existing = DedupCandidate(
        id: 'tx-1',
        amount: 50000,
        type: TransactionType.expense,
        merchant: 'Transfer',
        sourceApp: 'BCA',
        timestampMs: baseTime.millisecondsSinceEpoch,
      );

      // Different source app (GoPay vs BCA) within 1 min
      expect(
        dedup.findTier2Match(
          incoming: ParsedTransaction(
            amount: 50000,
            type: TransactionType.expense,
            merchant: 'Transfer',
            sourceApp: 'GoPay',
            timestamp: baseTime.add(const Duration(minutes: 1)),
          ),
          windowCandidates: [existing],
        ),
        isNull,
      );

      // Opposite type (income vs expense)
      expect(
        dedup.findTier2Match(
          incoming: ParsedTransaction(
            amount: 50000,
            type: TransactionType.income,
            merchant: 'Transfer',
            sourceApp: 'BCA',
            timestamp: baseTime.add(const Duration(minutes: 1)),
          ),
          windowCandidates: [existing],
        ),
        isNull,
      );
    });
  });
}
