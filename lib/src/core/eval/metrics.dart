/// Retrieval metrics over binary relevance lists.
///
/// Each inner list holds, for one query, whether the result at that rank
/// (index 0 = rank 1) is relevant.
library;

/// Recall@k with a single gold location per question: the fraction of
/// queries with at least one relevant result in the top [k]. (With one
/// relevant item per query this equals hit-rate@k.)
double recallAtK(List<List<bool>> relevance, int k) {
  if (relevance.isEmpty) {
    return 0;
  }
  var hits = 0;
  for (final list in relevance) {
    if (list.take(k).any((r) => r)) {
      hits++;
    }
  }
  return hits / relevance.length;
}

/// 1-based rank of the first relevant result, or null if none.
int? firstRelevantRank(List<bool> relevance, {int? cutoff}) {
  final n = cutoff == null || cutoff > relevance.length
      ? relevance.length
      : cutoff;
  for (var i = 0; i < n; i++) {
    if (relevance[i]) {
      return i + 1;
    }
  }
  return null;
}

/// Mean Reciprocal Rank: mean of 1/rank of the first relevant result,
/// counting 0 for queries with no relevant result within [cutoff].
double meanReciprocalRank(List<List<bool>> relevance, {int? cutoff}) {
  if (relevance.isEmpty) {
    return 0;
  }
  var sum = 0.0;
  for (final list in relevance) {
    final rank = firstRelevantRank(list, cutoff: cutoff);
    if (rank != null) {
      sum += 1 / rank;
    }
  }
  return sum / relevance.length;
}

/// Percentile (0..100) with linear interpolation between closest ranks.
double percentile(List<double> values, double p) {
  if (values.isEmpty) {
    return double.nan;
  }
  final sorted = [...values]..sort();
  if (sorted.length == 1) {
    return sorted.first;
  }
  final pos = (p / 100) * (sorted.length - 1);
  final lower = pos.floor();
  final upper = pos.ceil();
  final frac = pos - lower;
  return sorted[lower] + (sorted[upper] - sorted[lower]) * frac;
}

double mean(List<double> values) => values.isEmpty
    ? double.nan
    : values.reduce((a, b) => a + b) / values.length;
