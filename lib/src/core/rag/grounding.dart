import 'package:private_doc_assistant/src/core/rag/prompt_builder.dart';
import 'package:private_doc_assistant/src/core/text/tokenizer.dart';

final RegExp _citationGroup = RegExp(r'\[(\d{1,2}(?:\s*,\s*\d{1,2})*)\]');
final RegExp _idkPattern = RegExp(
  r"^\W*(i\s+(?:don['’]?t|do\s+not)\s+know|not\s+(?:in|covered\s+by)\s+the\s+sources)",
  caseSensitive: false,
);

/// Source numbers cited in [answer] ("[1]", "[2][3]", "[1, 4]") that are
/// within 1..[maxIndex], in order of first appearance.
List<int> extractCitations(String answer, {required int maxIndex}) {
  final cited = <int>[];
  for (final match in _citationGroup.allMatches(answer)) {
    for (final part in match[1]!.split(',')) {
      final n = int.parse(part.trim());
      if (n >= 1 && n <= maxIndex && !cited.contains(n)) {
        cited.add(n);
      }
    }
  }
  return cited;
}

/// Removes citation markers, e.g. for lexical comparison.
String stripCitations(String answer) =>
    answer.replaceAll(_citationGroup, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

/// True if the answer is (or starts with) an "I don't know".
bool isIdkAnswer(String answer) => _idkPattern.hasMatch(answer.trim());

class GroundingVerdict {
  const GroundingVerdict({
    required this.grounded,
    required this.saidIdk,
    required this.citedSources,
    required this.lexicalSupport,
    required this.reason,
  });

  /// The answer cites real sources and its content words mostly come from
  /// them.
  final bool grounded;
  final bool saidIdk;
  final List<int> citedSources;

  /// Fraction of the answer's content words found in the cited sources.
  final double lexicalSupport;
  final String reason;
}

/// Cheap post-hoc check that an answer is supported by its sources.
///
/// Not a substitute for an NLI model, but it catches the common 1B-model
/// failures: no citations at all, citing a source that does not exist, or
/// mostly words that appear nowhere in the cited text.
class GroundingChecker {
  const GroundingChecker({this.minSupport = 0.45, this.minContentTokens = 3});

  final double minSupport;

  /// Answers with fewer content words than this are judged on citations
  /// alone (e.g. "35 degrees Celsius [2].").
  final int minContentTokens;

  GroundingVerdict check(String answer, List<SourceRef> sources) {
    if (isIdkAnswer(answer)) {
      return const GroundingVerdict(
        grounded: true,
        saidIdk: true,
        citedSources: [],
        lexicalSupport: 1,
        reason: 'Model said it does not know',
      );
    }
    final cited = extractCitations(answer, maxIndex: sources.length);
    if (cited.isEmpty) {
      return const GroundingVerdict(
        grounded: false,
        saidIdk: false,
        citedSources: [],
        lexicalSupport: 0,
        reason: 'Answer cites no source',
      );
    }
    final sourceTokens = <String>{
      for (final n in cited) ...tokenize(sources[n - 1].text),
    };
    final answerTokens = contentTokens(stripCitations(answer))
        .where((t) => t.length > 1)
        .toList();
    if (answerTokens.length < minContentTokens) {
      return GroundingVerdict(
        grounded: true,
        saidIdk: false,
        citedSources: cited,
        lexicalSupport: 1,
        reason: 'Short answer with valid citations',
      );
    }
    final supported = answerTokens.where(sourceTokens.contains).length;
    final support = supported / answerTokens.length;
    final grounded = support >= minSupport;
    return GroundingVerdict(
      grounded: grounded,
      saidIdk: false,
      citedSources: cited,
      lexicalSupport: support,
      reason: grounded
          ? 'Cited sources support the answer'
          : 'Most of the answer is not found in the cited sources',
    );
  }
}
