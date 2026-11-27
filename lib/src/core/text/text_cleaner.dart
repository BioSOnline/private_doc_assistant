/// Cleans raw extracted text before chunking.
class TextCleaner {
  const TextCleaner();

  static final RegExp _hyphenBreak = RegExp(r'(\w)-\s*\n\s*(\w)');
  static final RegExp _controlChars = RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F]');
  static final RegExp _whitespace = RegExp(r'\s+');

  /// Joins words hyphenated across line breaks ("informa-\ntion"), drops
  /// control characters and collapses all whitespace to single spaces.
  String clean(String raw) {
    var text = raw.replaceAll('\r\n', '\n').replaceAll('­', '');
    text = text.replaceAllMapped(_hyphenBreak, (m) => '${m[1]}${m[2]}');
    text = text.replaceAll(_controlChars, ' ');
    return text.replaceAll(_whitespace, ' ').trim();
  }
}
