/// Reciprocal Rank Fusion (Cormack, Clarke & Buettcher, SIGIR 2009).
///
/// Each input is a ranked list of ids (best first). A document's fused score
/// is the sum over lists of `weight / (k + rank)` with 1-based ranks. Using
/// ranks instead of raw scores means BM25 scores (unbounded) and cosine
/// similarities (-1..1) can be combined without calibration.
class RrfFusion {
  const RrfFusion({this.k = 60});

  /// Damping constant; 60 is the value from the original paper and works
  /// well without tuning.
  final int k;

  /// Fuses [rankings] (label -> ids, best first). Missing [weights] default
  /// to 1. Ties are broken by the best rank achieved in any list, then by
  /// ascending id, so the output is deterministic.
  List<FusedHit> fuse(
    Map<String, List<int>> rankings, {
    Map<String, double> weights = const {},
    int? limit,
  }) {
    final scores = <int, double>{};
    final ranks = <int, Map<String, int>>{};
    for (final entry in rankings.entries) {
      final weight = weights[entry.key] ?? 1.0;
      final seen = <int>{};
      var rank = 0;
      for (final id in entry.value) {
        if (!seen.add(id)) {
          continue; // A list may not vote twice for the same id.
        }
        rank++;
        scores.update(id, (s) => s + weight / (k + rank),
            ifAbsent: () => weight / (k + rank));
        ranks.putIfAbsent(id, () => <String, int>{})[entry.key] = rank;
      }
    }
    final fused = [
      for (final e in scores.entries)
        FusedHit(id: e.key, score: e.value, ranks: ranks[e.key]!),
    ]..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) {
          return byScore;
        }
        final byBest = a.bestRank.compareTo(b.bestRank);
        return byBest != 0 ? byBest : a.id.compareTo(b.id);
      });
    if (limit != null && fused.length > limit) {
      return fused.sublist(0, limit);
    }
    return fused;
  }
}

class FusedHit {
  const FusedHit({required this.id, required this.score, required this.ranks});

  final int id;
  final double score;

  /// 1-based rank of this id in each input list it appeared in.
  final Map<String, int> ranks;

  int get bestRank =>
      ranks.values.reduce((a, b) => a < b ? a : b);
}
