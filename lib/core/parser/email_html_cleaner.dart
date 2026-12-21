/// Pure-Dart HTML-to-plain-text cleaner, sender matcher, and source normalizer
/// for Email Auto-Sync (PRD Section 4.2). Zero Flutter/DB/network dependencies.
class EmailHtmlCleaner {
  const EmailHtmlCleaner._();

  static final RegExp _styleScriptHeadRegex = RegExp(
    r'<(style|script|head)\b[^>]*>[\s\S]*?</\1>',
    caseSensitive: false,
  );
  static final RegExp _commentRegex = RegExp(r'<!--[\s\S]*?-->');
  static final RegExp _blockBreakRegex = RegExp(
    r'</?(br|p|div|tr|li|h[1-6]|section|article|header|footer|table)\b[^>]*>',
    caseSensitive: false,
  );
  static final RegExp _cellBreakRegex = RegExp(
    r'</?(td|th)\b[^>]*>',
    caseSensitive: false,
  );
  static final RegExp _anyTagRegex = RegExp(r'<[^>]+>');
  static final RegExp _numericEntityRegex = RegExp(r'&#(x?[0-9a-fA-F]+);');

  /// Converts an HTML email body into compact, readable plain text suitable
  /// for deterministic parsing by `TransactionParser`.
  static String htmlToPlainText(String html) {
    if (html.trim().isEmpty) return '';

    var text = html
        .replaceAll(_styleScriptHeadRegex, ' ')
        .replaceAll(_commentRegex, ' ')
        .replaceAll(_blockBreakRegex, '\n')
        .replaceAll(_cellBreakRegex, ' ')
        .replaceAll(_anyTagRegex, ' ');

    text = decodeEntities(text);

    // Collapse redundant whitespace while preserving meaningful line breaks.
    final lines = text
        .split(RegExp(r'\r?\n'))
        .map((line) => line.replaceAll(RegExp(r'[ \t\u00A0]+'), ' ').trim())
        .where((line) => line.isNotEmpty)
        .toList();
    return lines.join('\n');
  }

  static String decodeEntities(String input) {
    var out = input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&ndash;', '-')
        .replaceAll('&mdash;', '-');

    out = out.replaceAllMapped(_numericEntityRegex, (m) {
      final raw = m.group(1) ?? '';
      final codePoint = raw.toLowerCase().startsWith('x')
          ? int.tryParse(raw.substring(1), radix: 16)
          : int.tryParse(raw);
      if (codePoint == null || codePoint <= 0 || codePoint > 0x10FFFF) {
        return ' ';
      }
      return String.fromCharCode(codePoint);
    });
    return out;
  }

  /// Combines email subject + preferred plain/stripped-HTML body into one clean string.
  static String buildRawText({
    required String subject,
    String? plainBody,
    String? htmlBody,
  }) {
    final cleanSubject = subject.trim();
    final preferredBody = (plainBody != null && plainBody.trim().isNotEmpty)
        ? plainBody.trim()
        : (htmlBody != null ? htmlToPlainText(htmlBody) : '');

    if (cleanSubject.isEmpty) return preferredBody;
    if (preferredBody.isEmpty) return cleanSubject;
    if (preferredBody.toLowerCase().startsWith(cleanSubject.toLowerCase())) {
      return preferredBody;
    }
    return '$cleanSubject\n$preferredBody';
  }

  /// Extracts a normalized lowercase email address from headers like
  /// `"Bank BCA <bca@bca.co.id>"` or `"bca@bca.co.id"`.
  static String extractEmailAddress(String rawFrom) {
    final match = RegExp(r'([A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,})')
        .firstMatch(rawFrom);
    if (match != null) {
      return match.group(1)!.toLowerCase();
    }
    return rawFrom.trim().toLowerCase();
  }

  /// Returns true when [senderHeader] matches any entry in [allowedPatterns].
  /// Supports both full emails (`bca@bca.co.id`) and domain suffixes (`bca.co.id`, `netflix.com`).
  static bool matchesSenderAllowlist(
    String senderHeader,
    Iterable<String> allowedPatterns,
  ) {
    final addr = extractEmailAddress(senderHeader);
    if (addr.isEmpty) return false;
    final atIdx = addr.indexOf('@');
    final domain = atIdx >= 0 ? addr.substring(atIdx + 1) : addr;

    for (final rawPattern in allowedPatterns) {
      final pattern = rawPattern.trim().toLowerCase();
      if (pattern.isEmpty) continue;
      if (pattern.contains('@')) {
        if (addr == pattern) return true;
      } else {
        if (domain == pattern || domain.endsWith('.$pattern')) {
          return true;
        }
      }
    }
    return false;
  }

  /// Maps a financial sender email/domain to Ting's normalized `sourceApp` label.
  static String inferSourceFromSender(String senderHeader) {
    final addr = extractEmailAddress(senderHeader);
    if (addr.contains('bcadigital') || addr.contains('blu@')) return 'blu';
    if (addr.contains('bca.co.id') || addr.contains('klikbca')) return 'BCA';
    if (addr.contains('bankmandiri')) return 'Mandiri';
    if (addr.contains('bri.co.id')) return 'BRI';
    if (addr.contains('bni.co.id')) return 'BNI';
    if (addr.contains('jago.com')) return 'Bank Jago';
    if (addr.contains('seabank')) return 'SeaBank';
    if (addr.contains('jenius') || addr.contains('btpn')) return 'Jenius';
    if (addr.contains('gojek') || addr.contains('gopay')) return 'GoPay';
    if (addr.contains('grab.com')) return 'Grab';
    if (addr.contains('ovo.id')) return 'OVO';
    if (addr.contains('dana.id')) return 'DANA';
    if (addr.contains('shopee')) return 'ShopeePay';
    if (addr.contains('tokopedia')) return 'Tokopedia';
    if (addr.contains('netflix')) return 'Netflix';
    if (addr.contains('spotify')) return 'Spotify';
    if (addr.contains('apple.com')) return 'Apple';
    if (addr.contains('googleplay')) return 'Google Play';
    if (addr.contains('youtube') || addr.contains('google.com')) return 'Google';
    if (addr.contains('openai.com')) return 'OpenAI';
    if (addr.contains('anthropic.com')) return 'Anthropic';
    return 'Unknown';
  }
}
