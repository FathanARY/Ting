import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/parser/owner_name_matcher.dart';

void main() {
  const matcher = OwnerNameMatcher();

  group('OwnerProfile serialization', () {
    test('encodes, decodes, trims, and deduplicates aliases', () {
      const profile = OwnerProfile(
        primaryName: '  Raka Pratama Putra Wijaya ',
        aliases: ['Raka Pratama', 'raka pratama', 'Raka P W', ''],
      );
      expect(profile.isConfigured, isTrue);
      expect(profile.allNames, [
        'Raka Pratama Putra Wijaya',
        'Raka Pratama',
        'Raka P W',
      ]);

      final encoded = OwnerProfile.encodeAliases(profile.aliases);
      final decoded = OwnerProfile.decodeAliases(encoded);
      expect(decoded, ['Raka Pratama', 'Raka P W']);
    });

    test('falls back cleanly when aliases raw text is comma-separated', () {
      expect(
        OwnerProfile.decodeAliases('Raka Pratama, Raka P W'),
        ['Raka Pratama', 'Raka P W'],
      );
      expect(OwnerProfile.decodeAliases(''), isEmpty);
      expect(OwnerProfile.empty.isEmpty, isTrue);
    });
  });

  group('OwnerNameMatcher.matchesCounterparty', () {
    const profile = OwnerProfile(
      primaryName: 'Raka Pratama Putra Wijaya',
      aliases: ['Raka P'],
    );

    test('matches exact, case-insensitive, honorific-prefixed, and channel-suffixed names', () {
      expect(matcher.matchesCounterparty('RAKA PRATAMA PUTRA WIJAYA', profile), isTrue);
      expect(matcher.matchesCounterparty('Bpk. Raka Pratama Putra Wijaya', profile), isTrue);
      expect(matcher.matchesCounterparty('Sdr Raka Pratama Putra Wijaya - BCA', profile), isTrue);
      expect(matcher.matchesCounterparty('RAKA PRATAMA (Bank Jago)', profile), isTrue);
      expect(matcher.matchesCounterparty('Raka P', profile), isTrue);
    });

    test('matches multi-token Indonesian bank truncations and initials', () {
      expect(matcher.matchesCounterparty('RAKA PRATAMA', profile), isTrue);
      expect(matcher.matchesCounterparty('RAKA PRATAMA PUTRA', profile), isTrue);
      expect(matcher.matchesCounterparty('RAKA PRATAMA P', profile), isTrue);
      expect(matcher.matchesCounterparty('RAKA PRATAMA PUT', profile), isTrue);
      expect(matcher.matchesCounterparty('RAKA P P WIJAYA', profile), isTrue);
      expect(matcher.matchesCounterparty('RAKA WIJAYA', profile), isTrue);
      expect(matcher.matchesCounterparty('PRATAMA PUTRA WIJAYA', profile), isTrue);
    });

    test('rejects unrelated people, single unmatched tokens, initials-only, and business merchants', () {
      expect(matcher.matchesCounterparty('RAKA SANTOSO', profile), isFalse);
      expect(matcher.matchesCounterparty('BUDI WIJAYA', profile), isFalse);
      expect(matcher.matchesCounterparty('R P', profile), isFalse);
      expect(matcher.matchesCounterparty('R P P W', profile), isFalse);
      expect(matcher.matchesCounterparty('RAKA', profile), isFalse);
      expect(matcher.matchesCounterparty('Toko Raka Pratama', profile), isFalse);
      expect(matcher.matchesCounterparty('PT Raka Pratama Putra', profile), isFalse);
      expect(matcher.matchesCounterparty('Warung Putra Wijaya', profile), isFalse);
      expect(matcher.matchesCounterparty('toko yuda putra, JTNNGR', profile), isFalse);
      expect(matcher.matchesCounterparty('108223723991', profile), isFalse);
    });

    test('matches single-word explicit alias when user adds it intentionally', () {
      const withShortAlias = OwnerProfile(
        primaryName: 'Raka Pratama Putra Wijaya',
        aliases: ['Raka'],
      );
      expect(matcher.matchesCounterparty('RAKA', withShortAlias), isTrue);
      expect(matcher.matchesCounterparty('Bpk Raka', withShortAlias), isTrue);
      expect(matcher.matchesCounterparty('Toko Raka', withShortAlias), isFalse);
    });
  });

  group('OwnerNameMatcher.containsOwnerInStatement', () {
    const profile = OwnerProfile(primaryName: 'Raka Pratama Putra Wijaya');

    test('detects embedded owner name inside bank e-Statement descriptions', () {
      expect(
        matcher.containsOwnerInStatement(
          'TRSF E-BANKING DB 21/12 RAKA PRATAMA PUTRA WIJAYA',
          profile,
        ),
        isTrue,
      );
      expect(
        matcher.containsOwnerInStatement(
          'BI-FAST TRANSFER CR RAKA PRATAMA P',
          profile,
        ),
        isTrue,
      );
      expect(
        matcher.containsOwnerInStatement(
          'Transfer ke RAKA P P WIJAYA',
          profile,
        ),
        isTrue,
      );
    });

    test('does not flag merchants or other people in statement descriptions', () {
      expect(
        matcher.containsOwnerInStatement(
          'QRIS TOKO YUDA PUTRA JTNNGR',
          profile,
        ),
        isFalse,
      );
      expect(
        matcher.containsOwnerInStatement(
          'QRIS TOKO RAKA PRATAMA',
          profile,
        ),
        isFalse,
      );
      expect(
        matcher.containsOwnerInStatement(
          'TRSF E-BANKING DB 21/12 RAKA SANTOSO',
          profile,
        ),
        isFalse,
      );
      expect(
        matcher.containsOwnerInStatement(
          'TRSF E-BANKING CR 21/12 BUDI SANTOSO',
          profile,
        ),
        isFalse,
      );
    });
  });
}
