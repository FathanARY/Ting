import '../models/raw_input.dart';

/// Pure-Dart rule-based auto-categorizer per docs/PRD.md Section 5.3.
/// Evaluates rules ordered by `priority` descending (tie-breaker: longer pattern first).
class AutoCategorizer {
  const AutoCategorizer();

  /// Matches [merchant] and optional [rawText] against [rules].
  /// Returns the highest-priority [CategoryMatchResult], or `null` if none matched.
  CategoryMatchResult? match({
    required String merchant,
    String rawText = '',
    required List<CategoryRuleSpec> rules,
  }) {
    if (rules.isEmpty) return null;

    final sorted = List<CategoryRuleSpec>.from(rules)
      ..sort((a, b) {
        final byPriority = b.priority.compareTo(a.priority);
        if (byPriority != 0) return byPriority;
        return b.pattern.length.compareTo(a.pattern.length);
      });

    final merchantLower = merchant.toLowerCase();
    final combinedLower = '$merchant $rawText'.toLowerCase();

    // Pass 1: prioritize direct merchant hits before rawText fallback hits
    // within the same priority band? PRD says sorted by priority descending
    // against merchant + rawText. Evaluating merchant+rawText strictly by priority
    // keeps rule precedence 100% predictable and explainable in the UI tester.
    for (final rule in sorted) {
      final pattern = rule.pattern.trim();
      if (pattern.isEmpty) continue;

      if (rule.isRegex) {
        try {
          final rx = RegExp(pattern, caseSensitive: false);
          if (rx.hasMatch(merchant) || rx.hasMatch('$merchant $rawText')) {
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
        final needle = pattern.toLowerCase();
        if (merchantLower.contains(needle) || combinedLower.contains(needle)) {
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
}
