/// Lexical tokenisation shared by the in-memory BM25 index, the FTS5 query
/// builder and the grounding check.
library;

final RegExp _tokenPattern = RegExp(r'[\p{L}\p{N}]+', unicode: true);

/// A compact English stop-word list. Kept short on purpose: aggressive
/// stop-wording hurts queries like "what is E14".
const Set<String> englishStopwords = {
  'a', 'an', 'and', 'are', 'as', 'at', 'be', 'but', 'by', 'can', 'could',
  'did', 'do', 'does', 'for', 'from', 'had', 'has', 'have', 'how', 'i',
  'if', 'in', 'into', 'is', 'it', 'its', 'me', 'my', 'of', 'on', 'or',
  'our', 'should', 'so', 'than', 'that', 'the', 'their', 'them', 'then',
  'there', 'these', 'they', 'this', 'to', 'was', 'we', 'were', 'what',
  'when', 'where', 'which', 'who', 'why', 'will', 'with', 'would', 'you',
  'your',
};

/// Lower-cases [text] and splits it into letter/digit runs.
List<String> tokenize(String text) =>
    _tokenPattern.allMatches(text.toLowerCase()).map((m) => m[0]!).toList();

/// [tokenize] without stop words.
List<String> contentTokens(String text) =>
    tokenize(text).where((t) => !englishStopwords.contains(t)).toList();

/// Builds a safe FTS5 MATCH expression from free text.
///
/// Every content token is wrapped in double quotes (so user input can never
/// be parsed as FTS5 operators such as AND, NEAR, `-` or `column:`) and the
/// tokens are OR-ed, letting bm25() rank documents by how many terms they
/// match and how rare those terms are. Returns null when nothing is left to
/// search for.
String? buildFtsMatchQuery(String query, {int maxTerms = 16}) {
  final seen = <String>{};
  final terms = <String>[];
  for (final token in contentTokens(query)) {
    if (seen.add(token)) {
      terms.add('"$token"');
      if (terms.length == maxTerms) {
        break;
      }
    }
  }
  if (terms.isEmpty) {
    return null;
  }
  return terms.join(' OR ');
}
