import 'package:private_doc_assistant/src/core/models.dart';
import 'package:private_doc_assistant/src/core/ports.dart';
import 'package:private_doc_assistant/src/core/retrieval/rrf.dart';

enum RetrievalMode {
  dense('Dense only'),
  keyword('Keyword only'),
  hybrid('Hybrid (RRF)');

  const RetrievalMode(this.label);

  final String label;

  static RetrievalMode byName(String? name) => RetrievalMode.values
      .firstWhere((m) => m.name == name, orElse: () => RetrievalMode.hybrid);
}

/// One retrieved chunk with the evidence that put it there.
class RetrievedChunk {
  const RetrievedChunk({
    required this.chunk,
    required this.score,
    this.denseRank,
    this.keywordRank,
    this.denseSimilarity,
  });

  final StoredChunk chunk;

  /// Score in the active mode: cosine (dense), bm25 (keyword) or RRF.
  final double score;
  final int? denseRank;
  final int? keywordRank;
  final double? denseSimilarity;
}

class RetrievalResult {
  const RetrievalResult({
    required this.query,
    required this.mode,
    required this.chunks,
    required this.denseIds,
    required this.keywordIds,
    required this.topDenseSimilarity,
    required this.embedLatency,
    required this.searchLatency,
    required this.totalLatency,
  });

  final String query;
  final RetrievalMode mode;

  /// Final ranking, best first, hydrated.
  final List<RetrievedChunk> chunks;

  /// Raw candidate lists before fusion (empty for the mode not used).
  final List<int> denseIds;
  final List<int> keywordIds;

  /// Best cosine similarity among dense candidates, or null if dense
  /// retrieval did not run or found nothing.
  final double? topDenseSimilarity;

  final Duration embedLatency;
  final Duration searchLatency;
  final Duration totalLatency;

  bool get isEmpty => chunks.isEmpty;
}

/// What the eval harness and the ask pipeline depend on.
abstract interface class Retriever {
  Future<RetrievalResult> retrieve(
    String query, {
    int k = 5,
    RetrievalMode mode = RetrievalMode.hybrid,
  });
}

/// Dense + keyword retrieval fused with RRF.
///
/// Each arm fetches [candidatePool] candidates; fusion re-ranks the union
/// and keeps the top k. Dense and keyword search run concurrently.
class HybridRetriever implements Retriever {
  HybridRetriever({
    required this.embedder,
    required this.vectorStore,
    required this.keywordIndex,
    required this.documents,
    this.candidatePool = 20,
    this.fusion = const RrfFusion(),
  });

  final Embedder embedder;
  final VectorStore vectorStore;
  final KeywordIndex keywordIndex;
  final DocumentStore documents;
  final int candidatePool;
  final RrfFusion fusion;

  static const String denseLabel = 'dense';
  static const String keywordLabel = 'keyword';

  @override
  Future<RetrievalResult> retrieve(
    String query, {
    int k = 5,
    RetrievalMode mode = RetrievalMode.hybrid,
  }) async {
    final total = Stopwatch()..start();
    final pool = candidatePool < k ? k : candidatePool;
    final useDense = mode != RetrievalMode.keyword;
    final useKeyword = mode != RetrievalMode.dense;

    var embedLatency = Duration.zero;
    Future<List<RankedHit>> denseFuture = Future.value(const []);
    if (useDense) {
      final embedWatch = Stopwatch()..start();
      final queryVector = await embedder.embedQuery(query);
      embedLatency = embedWatch.elapsed;
      denseFuture = vectorStore.search(queryVector, pool);
    }
    final searchWatch = Stopwatch()..start();
    final keywordFuture = useKeyword
        ? keywordIndex.search(query, pool)
        : Future.value(const <RankedHit>[]);
    final denseHits = await denseFuture;
    final keywordHits = await keywordFuture;
    final searchLatency = searchWatch.elapsed;

    final denseRank = <int, int>{};
    final denseSim = <int, double>{};
    for (var i = 0; i < denseHits.length; i++) {
      denseRank.putIfAbsent(denseHits[i].id, () => i + 1);
      denseSim.putIfAbsent(denseHits[i].id, () => denseHits[i].score);
    }
    final keywordRank = <int, int>{};
    for (var i = 0; i < keywordHits.length; i++) {
      keywordRank.putIfAbsent(keywordHits[i].id, () => i + 1);
    }

    final List<RankedHit> ranked;
    switch (mode) {
      case RetrievalMode.dense:
        ranked = denseHits.take(k).toList();
      case RetrievalMode.keyword:
        ranked = keywordHits.take(k).toList();
      case RetrievalMode.hybrid:
        ranked = [
          for (final hit in fusion.fuse({
            denseLabel: [for (final h in denseHits) h.id],
            keywordLabel: [for (final h in keywordHits) h.id],
          }, limit: k))
            RankedHit(hit.id, hit.score),
        ];
    }

    final hydrated = await documents.getChunks(ranked.map((h) => h.id));
    final chunks = <RetrievedChunk>[
      for (final hit in ranked)
        if (hydrated[hit.id] != null)
          RetrievedChunk(
            chunk: hydrated[hit.id]!,
            score: hit.score,
            denseRank: denseRank[hit.id],
            keywordRank: keywordRank[hit.id],
            denseSimilarity: denseSim[hit.id],
          ),
    ];

    return RetrievalResult(
      query: query,
      mode: mode,
      chunks: chunks,
      denseIds: [for (final h in denseHits) h.id],
      keywordIds: [for (final h in keywordHits) h.id],
      topDenseSimilarity: denseHits.isEmpty ? null : denseHits.first.score,
      embedLatency: embedLatency,
      searchLatency: searchLatency,
      totalLatency: total.elapsed,
    );
  }
}
