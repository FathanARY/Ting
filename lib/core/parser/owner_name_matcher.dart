import 'dart:convert';

/// Locally configured device/account owner identity used for recipient-income
/// and self-transfer detection (PRD Section 5.1).
///
/// Pure Dart: zero Flutter UI, Drift, or platform imports.
class OwnerProfile {
  const OwnerProfile({
    this.primaryName = '',
    this.aliases = const [],
  });

  static const OwnerProfile empty = OwnerProfile();

  final String primaryName;
  final List<String> aliases;

  bool get isEmpty => allNames.isEmpty;
  bool get isConfigured => allNames.isNotEmpty;

  /// All trimmed, non-empty configured names (primary name first, then aliases).
  List<String> get allNames {
    final seen = <String>{};
    final out = <String>[];
    void add(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return;
      final key = trimmed.toLowerCase();
      if (seen.add(key)) {
        out.add(trimmed);
      }
    }

    add(primaryName);
    for (final alias in aliases) {
      add(alias);
    }
    return out;
  }

  static String encodeAliases(List<String> aliases) {
    final seen = <String>{};
    final cleaned = <String>[];
    for (final raw in aliases) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      if (seen.add(trimmed.toLowerCase())) {
        cleaned.add(trimmed);
      }
    }
    return jsonEncode(cleaned);
  }

  static List<String> decodeAliases(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<String>()
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
    } catch (_) {
      return raw
          .split(RegExp(r'[,\n]+'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return const [];
  }
}

/// Pure-Dart deterministic matcher comparing bank/e-wallet counterparty strings
/// against the user's [OwnerProfile].
///
/// Handles Indonesian bank name formatting quirks:
/// - Case-insensitive matching & punctuation stripping
/// - Stripping leading honorifics (`BPK`, `IBU`, `SDR`, `TN`, `NY`, `MR`, `MS`)
/// - Exact normalized matches against Primary Name or any explicit Alias
/// - Multi-token bank truncations & initials (e.g. `FATHAN ARIIQ`,
///   `FATHAN ARIIQ R`, `FATHAN A R YALIS`, `FATHAN YALIS` against
///   `Fathan Ariiq Rasbi Yalis`) while rejecting unrelated names (`FATHAN WIJAYA`)
///   and business merchants (`TOKO YUDA PUTRA`).
class OwnerNameMatcher {
  const OwnerNameMatcher();

  static const Set<String> _leadingHonorifics = {
    'bpk',
    'bapak',
    'ibu',
    'sdr',
    'sdri',
    'tn',
    'tuan',
    'ny',
    'nyonya',
    'nn',
    'mr',
    'mrs',
    'ms',
    'miss',
    'dr',
    'drs',
    'ir',
    'h',
    'hj',
  };

  /// Leading business/merchant markers that indicate a store or company rather
  /// than a personal account transfer.
  static const Set<String> _businessPrefixes = {
    'toko',
    'warung',
    'warteg',
    'kedai',
    'cafe',
    'kafe',
    'resto',
    'restoran',
    'restaurant',
    'apotek',
    'klinik',
    'rumah',
    'pt',
    'cv',
    'ud',
    'tb',
    'rm',
    'depot',
    'laundry',
    'bengkel',
    'studio',
    'salon',
    'hotel',
    'mart',
    'minimarket',
    'supermarket',
    'koperasi',
    'yayasan',
    'qris',
    'merchant',
  };

  /// Trailing bank/channel labels sometimes appended onto recipient lines
  /// (e.g. `FATHAN ARIIQ - BCA`, `FATHAN ARIIQ (Bank Jago)`).
  static final RegExp _trailingChannelSuffixRegex = RegExp(
    r'\s*(?:[-–—|/]|(?:\())\s*(?:bank\s+jago|jago|bca\s+digital|blu|bca|mandiri|livin|'
    r'bri|brimo|bni|wondr|seabank|jenius|gopay|gojek|ovo|dana|shopeepay|bsi|cimb|permata|danamon|ocbc)\)?\s*$',
    caseSensitive: false,
  );

  static final RegExp _digitsOnlyRegex = RegExp(r'^[0-9]+$');

  /// Returns true if [counterparty] (an already-extracted sender/recipient
  /// name) matches the user's [profile].
  bool matchesCounterparty(String? counterparty, OwnerProfile profile) {
    if (counterparty == null || profile.isEmpty) return false;
    final trimmed = counterparty.trim();
    if (trimmed.isEmpty) return false;

    final cleaned = _stripTrailingChannelNoise(trimmed);
    final rawTokens = _rawWordTokens(cleaned);
    if (rawTokens.isEmpty) return false;

    final candTokens = _normalizePersonTokens(cleaned);
    if (candTokens.isEmpty) return false;

    final hasBusinessPrefix = _businessPrefixes.contains(rawTokens.first);

    for (final ownerName in profile.allNames) {
      final ownerRaw = _rawWordTokens(ownerName);
      if (ownerRaw.isEmpty) continue;

      // 1. Exact raw-token match (allows explicit alias even if single-word or prefixed).
      if (_listEquals(rawTokens, ownerRaw)) {
        return true;
      }

      final ownerTokens = _normalizePersonTokens(ownerName);
      if (ownerTokens.isEmpty) continue;

      // 2. Exact honorific-stripped match (covers 1-word explicit aliases cleanly).
      if (!hasBusinessPrefix && _listEquals(candTokens, ownerTokens)) {
        return true;
      }

      // 3. Multi-token bank truncation / initial matching.
      if (!hasBusinessPrefix &&
          ownerTokens.length >= 2 &&
          candTokens.length >= 2 &&
          _matchesFlexibleTokens(candTokens, ownerTokens)) {
        return true;
      }
    }

    return false;
  }

  /// Returns true if a bank statement description line (e.g.
  /// `TRSF E-BANKING DB 19/12 FATHAN ARIIQ RASBI YALIS` or
  /// `BI-FAST FATHAN ARIIQ R`) refers to the configured [profile] as its
  /// counterparty.
  bool containsOwnerInStatement(String? description, OwnerProfile profile) {
    if (description == null || profile.isEmpty) return false;
    if (matchesCounterparty(description, profile)) return true;

    final rawTokens = _rawWordTokens(description);
    if (rawTokens.isEmpty) return false;

    for (final ownerName in profile.allNames) {
      final ownerTokens = _normalizePersonTokens(ownerName);
      if (ownerTokens.isEmpty) continue;

      if (ownerTokens.length == 1) {
        // Single-word explicit alias: require exact standalone token, not preceded
        // by a business marker like `TOKO`.
        final target = ownerTokens.first;
        for (var i = 0; i < rawTokens.length; i++) {
          if (rawTokens[i] == target) {
            if (i > 0 && _businessPrefixes.contains(rawTokens[i - 1])) {
              continue;
            }
            return true;
          }
        }
        continue;
      }

      // Multi-word owner name: scan contiguous windows of length 2..ownerTokens.length
      // inside the statement description so bank prefixes (`TRSF E-BANKING DB`)
      // don't hide the embedded counterparty name.
      final maxWindow = ownerTokens.length;
      for (var start = 0; start < rawTokens.length; start++) {
        if (start > 0 && _businessPrefixes.contains(rawTokens[start - 1])) {
          continue;
        }
        if (_businessPrefixes.contains(rawTokens[start])) {
          continue;
        }
        for (var len = maxWindow; len >= 2; len--) {
          if (start + len > rawTokens.length) continue;
          final window = rawTokens.sublist(start, start + len);
          final cleanedWindow = _stripLeadingHonorifics(window);
          if (cleanedWindow.length < 2) continue;
          if (_matchesFlexibleTokens(cleanedWindow, ownerTokens)) {
            return true;
          }
        }
      }
    }

    return false;
  }

  /// Aligns every token in [candTokens] strictly in order against [ownerTokens].
  ///
  /// Every candidate token must match a distinct subsequent owner token either:
  /// - exactly (`fathan` == `fathan`),
  /// - as a single-letter initial (`r` -> `rasbi`), or
  /// - as a truncated prefix of length >= 2 (`ras` -> `rasbi`, ONLY allowed for
  ///   the final candidate token to support fixed-width bank name truncation).
  ///
  /// To prevent weak accidental matches:
  /// - Candidate must contain at least 2 tokens.
  /// - First candidate token must match the first owner token (either exact full
  ///   word, or exact if >= 3 chars; wait: if candidate starts at index 0 as a full
  ///   word >= 3 chars, or if at least 2 full-word exact matches exist anywhere in order).
  static bool _matchesFlexibleTokens(
    List<String> candTokens,
    List<String> ownerTokens,
  ) {
    if (candTokens.length < 2 || candTokens.length > ownerTokens.length) {
      return false;
    }

    // DP / backtracking alignment preferring exact matches.
    var matchedFullWords = 0;
    var firstOwnerMatchedFull = false;

    bool backtrack(int ci, int oi, int fullCount, bool firstFull) {
      if (ci == candTokens.length) {
        matchedFullWords = fullCount;
        firstOwnerMatchedFull = firstFull;
        return fullCount >= 2 || (firstFull && candTokens.length >= 2);
      }
      if (oi >= ownerTokens.length) return false;
      final remainingCand = candTokens.length - ci;
      final remainingOwner = ownerTokens.length - oi;
      if (remainingCand > remainingOwner) return false;

      final cand = candTokens[ci];
      final isLastCand = ci == candTokens.length - 1;

      for (var j = oi; j <= ownerTokens.length - remainingCand; j++) {
        final owner = ownerTokens[j];
        final isExact = cand == owner;
        final isInitial = cand.length == 1 && owner.startsWith(cand);
        final isTrailingTruncation =
            isLastCand && cand.length >= 2 && owner.startsWith(cand);

        if (!isExact && !isInitial && !isTrailingTruncation) {
          continue;
        }

        final nextFull = fullCount + ((isExact && cand.length >= 2) ? 1 : 0);
        final nextFirstFull =
            firstFull || (j == 0 && isExact && cand.length >= 3);
        if (backtrack(ci + 1, j + 1, nextFull, nextFirstFull)) {
          return true;
        }
      }
      return false;
    }

    final ok = backtrack(0, 0, 0, false);
    return ok && (matchedFullWords >= 2 || firstOwnerMatchedFull);
  }

  static String _stripTrailingChannelNoise(String input) {
    var out = input.trim();
    // Strip trailing bank suffix like " - BCA" or " (Bank Jago)" repeatedly if needed.
    for (var i = 0; i < 2; i++) {
      final next = out.replaceFirst(_trailingChannelSuffixRegex, '').trim();
      if (next == out) break;
      out = next;
    }
    return out;
  }

  static List<String> _rawWordTokens(String input) {
    final cleaned = input
        .toLowerCase()
        .replaceAll(RegExp(r"[^a-z0-9\s]"), ' ')
        .trim();
    if (cleaned.isEmpty) return const [];
    return cleaned
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty && !_digitsOnlyRegex.hasMatch(t))
        .toList();
  }

  static List<String> _normalizePersonTokens(String input) {
    return _stripLeadingHonorifics(_rawWordTokens(input));
  }

  static List<String> _stripLeadingHonorifics(List<String> tokens) {
    var start = 0;
    while (start < tokens.length - 1 &&
        _leadingHonorifics.contains(tokens[start])) {
      start++;
    }
    return start == 0 ? tokens : tokens.sublist(start);
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
