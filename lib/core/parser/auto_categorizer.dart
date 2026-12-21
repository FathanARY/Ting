import '../models/domain_enums.dart';
import '../models/raw_input.dart';

/// Pure-Dart rule-based auto-categorizer per docs/PRD.md Section 5.3.
///
/// Evaluation strategy:
/// 1. Optional filtering by [transactionType] using [categoryTypesById] so
///    expense rules never miscategorize income transactions (and vice versa).
/// 2. Rules ordered by `priority` descending (tie-breaker: longer pattern first).
/// 3. Two-pass matching: evaluates [merchant] first, and only falls back to
///    [rawText] if no rule matched [merchant].
/// 4. Non-regex keywords match on alphanumeric word boundaries so short tokens
///    like `kai`, `tol`, `xl`, or `fore` never match inside unrelated words
///    (`pakai`, `terkait`, `ditolak`, `tolong`, `before`).
class AutoCategorizer {
  const AutoCategorizer();

  static final RegExp _alphaNumChar = RegExp(r'[A-Za-z0-9]');

  /// Matches [merchant] and optional [rawText] against [rules].
  /// Returns the highest-priority [CategoryMatchResult], or `null` if none matched.
  CategoryMatchResult? match({
    required String merchant,
    String rawText = '',
    required List<CategoryRuleSpec> rules,
    TransactionType? transactionType,
    Map<String, String>? categoryTypesById,
  }) {
    if (rules.isEmpty) return null;

    final expectedType = transactionType?.dbValue;
    final eligible = (expectedType != null && categoryTypesById != null)
        ? rules
            .where((r) => categoryTypesById[r.categoryId] == expectedType)
            .toList()
        : List<CategoryRuleSpec>.from(rules);

    if (eligible.isEmpty) return null;

    eligible.sort((a, b) {
      final byPriority = b.priority.compareTo(a.priority);
      if (byPriority != 0) return byPriority;
      return b.pattern.length.compareTo(a.pattern.length);
    });

    final cleanMerchant = merchant.trim();
    if (cleanMerchant.isNotEmpty) {
      final merchantHit = _firstMatchingRule(cleanMerchant, eligible);
      if (merchantHit != null) return merchantHit;
    }

    final cleanRaw = rawText.trim();
    if (cleanRaw.isNotEmpty) {
      return _firstMatchingRule(cleanRaw, eligible);
    }

    return null;
  }

  CategoryMatchResult? _firstMatchingRule(
    String target,
    List<CategoryRuleSpec> orderedRules,
  ) {
    for (final rule in orderedRules) {
      final pattern = rule.pattern.trim();
      if (pattern.isEmpty) continue;

      if (rule.isRegex) {
        try {
          final rx = RegExp(pattern, caseSensitive: false);
          if (rx.hasMatch(target)) {
            return CategoryMatchResult(
              categoryId: rule.categoryId,
              ruleId: rule.id,
              matchedPattern: pattern,
            );
          }
        } on FormatException {
          // Never crash ingestion due to an invalid user-entered regex.
          continue;
        }
      } else {
        if (_matchesWordBoundedKeyword(target, pattern)) {
          return CategoryMatchResult(
            categoryId: rule.categoryId,
            ruleId: rule.id,
            matchedPattern: pattern,
          );
        }
      }
    }
    return null;
  }

  static bool _matchesWordBoundedKeyword(String target, String keyword) {
    final escaped = RegExp.escape(keyword);
    final needsStartBoundary = _alphaNumChar.hasMatch(keyword[0]);
    final needsEndBoundary = _alphaNumChar.hasMatch(keyword[keyword.length - 1]);
    final prefix = needsStartBoundary ? '(?<![A-Za-z0-9])' : '';
    final suffix = needsEndBoundary ? '(?![A-Za-z0-9])' : '';
    final rx = RegExp('$prefix$escaped$suffix', caseSensitive: false);
    return rx.hasMatch(target);
  }
}
