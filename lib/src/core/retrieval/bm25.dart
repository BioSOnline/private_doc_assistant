import 'dart:math' as math;

import 'package:private_doc_assistant/src/core/models.dart';
import 'package:private_doc_assistant/src/core/ports.dart';
import 'package:private_doc_assistant/src/core/text/tokenizer.dart';

/// Okapi BM25 over an in-memory inverted index.
///
/// Production keyword search uses SQLite FTS5's built-in `bm25()`; this pure
/// Dart version is the reference implementation the unit tests pin down, and
/// a fallback [KeywordIndex] for platforms without FTS5.
///
/// score(D, Q) = sum over unique terms t in Q of
///   idf(t) * tf(t, D) * (k1 + 1) / (tf(t, D) + k1 * (1 - b + b * |D| / avgdl))
/// with the non-negative idf(t) = ln(1 + (N - n(t) + 0.5) / (n(t) + 0.5)).
class Bm25Index implements KeywordIndex {
  Bm25Index({this.k1 = 1.2, this.b = 0.75});

  final double k1;
  final double b;

  final Map<int, Map<String, int>> _termFreqs = {};
  final Map<int, int> _docLengths = {};
  final Map<int, int> _docOfChunk = {};
  final Map<String, Set<int>> _postings = {};
  int _totalLength = 0;

  int get size => _docLengths.length;

  double get averageLength => size == 0 ? 0 : _totalLength / size;

  /// Adds or replaces one passage.
  void add(int id, String text, {int docId = 0}) {
    remove(id);
    final tf = <String, int>{};
    final tokens = tokenize(text);
    for (final token in tokens) {
      tf.update(token, (c) => c + 1, ifAbsent: () => 1);
    }
    _termFreqs[id] = tf;
    _docLengths[id] = tokens.length;
    _docOfChunk[id] = docId;
    _totalLength += tokens.length;
    for (final term in tf.keys) {
      _postings.putIfAbsent(term, () => <int>{}).add(id);
    }
  }

  void remove(int id) {
    final tf = _termFreqs.remove(id);
    if (tf == null) {
      return;
    }
    _totalLength -= _docLengths.remove(id)!;
    _docOfChunk.remove(id);
    for (final term in tf.keys) {
      final posting = _postings[term]!..remove(id);
      if (posting.isEmpty) {
        _postings.remove(term);
      }
    }
  }

  double idf(String term) {
    final n = _postings[term]?.length ?? 0;
    return math.log(1 + (size - n + 0.5) / (n + 0.5));
  }

  /// Ranks passages for [query]; ties are broken by ascending id so results
  /// are deterministic.
  List<RankedHit> rank(String query, {int limit = 10}) {
    if (size == 0) {
      return const [];
    }
    final terms = contentTokens(query).toSet();
    final avgdl = averageLength;
    final scores = <int, double>{};
    for (final term in terms) {
      final posting = _postings[term];
      if (posting == null) {
        continue;
      }
      final termIdf = idf(term);
      for (final id in posting) {
        final tf = _termFreqs[id]![term]!;
        final norm = k1 * (1 - b + b * _docLengths[id]! / avgdl);
        final contribution = termIdf * tf * (k1 + 1) / (tf + norm);
        scores.update(id, (s) => s + contribution,
            ifAbsent: () => contribution);
      }
    }
    final hits = [
      for (final e in scores.entries) RankedHit(e.key, e.value),
    ]..sort((x, y) {
        final byScore = y.score.compareTo(x.score);
        return byScore != 0 ? byScore : x.id.compareTo(y.id);
      });
    return hits.length > limit ? hits.sublist(0, limit) : hits;
  }

  // --- KeywordIndex ---------------------------------------------------------

  @override
  Future<void> index(List<KeywordEntry> entries) async {
    for (final e in entries) {
      add(e.chunkId, e.text, docId: e.docId);
    }
  }

  @override
  Future<List<RankedHit>> search(String query, int k) async =>
      rank(query, limit: k);

  @override
  Future<void> deleteDocument(int docId) async {
    final ids = [
      for (final e in _docOfChunk.entries)
        if (e.value == docId) e.key,
    ];
    ids.forEach(remove);
  }
}
