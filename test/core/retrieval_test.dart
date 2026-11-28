import 'package:flutter_test/flutter_test.dart';
import 'package:private_doc_assistant/src/core/ingest/ingestion_service.dart';
import 'package:private_doc_assistant/src/core/models.dart';
import 'package:private_doc_assistant/src/core/rag/routing.dart';
import 'package:private_doc_assistant/src/core/retrieval/bm25.dart';
import 'package:private_doc_assistant/src/core/retrieval/in_memory_vector_store.dart';
import 'package:private_doc_assistant/src/core/retrieval/retriever.dart';
import 'package:private_doc_assistant/src/core/text/chunker.dart';

import '../fakes/fakes.dart';

class _Harness {
  _Harness() {
    ingestion = IngestionService(
      documents: store,
      embedder: embedder,
      vectorStore: vectors,
      keywordIndex: keywords,
      chunker: const Chunker(
        config: ChunkerConfig(chunkSizeWords: 12, overlapWords: 3, minChunkWords: 3),
      ),
      embedBatchSize: 2,
    );
    retriever = HybridRetriever(
      embedder: embedder,
      vectorStore: vectors,
      keywordIndex: keywords,
      documents: store,
      candidatePool: 10,
    );
  }

  final store = InMemoryDocumentStore();
  final embedder = FakeEmbedder();
  final vectors = InMemoryVectorStore();
  final keywords = Bm25Index();
  late final IngestionService ingestion;
  late final HybridRetriever retriever;

  Future<List<IngestProgress>> ingest(ExtractedDocument doc, String sha) =>
      ingestion.ingest(doc, sha256: sha).toList();
}

const _manual = ExtractedDocument(
  fileName: 'manual.pdf',
  type: SourceType.pdf,
  pages: [
    PageText(1, 'Safety first. The unit holds refrigerant and must be '
        'installed by a certified installer only.'),
    PageText(2, 'Error E14 means low water flow. Check the strainer and '
        'open all valves before restarting the pump.'),
    PageText(3, 'Clean the air filter every three months using part '
        'TX-200-FLT and check the pressure gauge monthly.'),
  ],
);

const _notes = ExtractedDocument(
  fileName: 'notes.md',
  type: SourceType.markdown,
  pages: [
    PageText(1, 'Sourdough starter fed at a one to five to five ratio every '
        'morning, bulk fermentation five hours.'),
  ],
);

void main() {
  test('ingestion chunks, embeds in batches and indexes both arms', () async {
    final h = _Harness();
    final events = await h.ingest(_manual, 'sha-manual');
    expect(events.first.stage, IngestStage.checking);
    expect(events.last.stage, IngestStage.done);
    final docId = events.last.docId!;
    final chunkCount = h.store.docs[docId]!.chunkCount;
    expect(chunkCount, greaterThan(1));
    expect(await h.vectors.count(), chunkCount);
    expect(h.keywords.size, chunkCount);
    expect(h.embedder.documentCalls, (chunkCount / 2).ceil());
  });

  test('re-importing identical bytes is skipped', () async {
    final h = _Harness();
    await h.ingest(_manual, 'same');
    final again = await h.ingest(_manual, 'same');
    expect(again.last.stage, IngestStage.skipped);
    expect(h.store.docs, hasLength(1));
  });

  test('an empty PDF is rejected with a helpful message', () async {
    final h = _Harness();
    const empty = ExtractedDocument(
        fileName: 'scan.pdf', type: SourceType.pdf, pages: [PageText(1, '')]);
    await expectLater(
      h.ingestion.ingest(empty, sha256: 'x').toList(),
      throwsA(isA<IngestException>()
          .having((e) => e.message, 'message', contains('scanned'))),
    );
    expect(h.store.docs, isEmpty);
  });

  group('HybridRetriever', () {
    late _Harness h;

    setUp(() async {
      h = _Harness();
      await h.ingest(_manual, 'a');
      await h.ingest(_notes, 'b');
    });

    test('keyword mode finds exact identifiers', () async {
      final r = await h.retriever.retrieve('E14', mode: RetrievalMode.keyword);
      expect(r.chunks.first.chunk.text, contains('E14'));
      expect(r.chunks.first.chunk.coversPage(2), isTrue);
      expect(r.denseIds, isEmpty);
      expect(r.topDenseSimilarity, isNull);
    });

    test('dense mode ranks by similarity and reports it', () async {
      final r = await h.retriever.retrieve('sourdough starter ratio',
          mode: RetrievalMode.dense, k: 3);
      expect(r.chunks.first.chunk.fileName, 'notes.md');
      expect(r.topDenseSimilarity, greaterThan(0.3));
      expect(r.keywordIds, isEmpty);
      expect(r.chunks.first.denseRank, 1);
    });

    test('hybrid fuses both lists and keeps per-arm ranks', () async {
      final r = await h.retriever.retrieve('air filter part TX-200-FLT', k: 3);
      expect(r.mode, RetrievalMode.hybrid);
      expect(r.chunks, isNotEmpty);
      final top = r.chunks.first;
      expect(top.chunk.text, contains('TX-200-FLT'));
      expect(top.denseRank, isNotNull);
      expect(top.keywordRank, isNotNull);
      expect(r.chunks.length, lessThanOrEqualTo(3));
    });

    test('deleting a document removes it from both arms', () async {
      final notesId = h.store.docs.values
          .firstWhere((d) => d.fileName == 'notes.md')
          .id;
      await h.ingestion.delete(notesId);
      final r = await h.retriever.retrieve('sourdough starter');
      expect(r.chunks.where((c) => c.chunk.fileName == 'notes.md'), isEmpty);
    });
  });

  group('ConfidenceEstimator', () {
    const estimator = ConfidenceEstimator();

    RetrievalResult result({
      double? topSim,
      List<int> dense = const [],
      List<int> keyword = const [],
      bool empty = false,
    }) =>
        RetrievalResult(
          query: 'q',
          mode: RetrievalMode.hybrid,
          chunks: empty
              ? const []
              : [RetrievedChunk(chunk: storedChunk(1), score: 1)],
          denseIds: dense,
          keywordIds: keyword,
          topDenseSimilarity: topSim,
          embedLatency: Duration.zero,
          searchLatency: Duration.zero,
          totalLatency: Duration.zero,
        );

    test('combines similarity, agreement and keyword evidence', () {
      expect(
          estimator.estimate(result(
              topSim: 0.8, dense: [1, 2, 3, 4, 5], keyword: [1, 2, 9])),
          closeTo(0.85, 1e-12));
      expect(estimator.estimate(result(topSim: 0.5, dense: [1])),
          closeTo(0.08571428571428569, 1e-12));
      expect(
          estimator.estimate(result(topSim: 0.9, dense: [1, 2], keyword: [3])),
          closeTo(0.75, 1e-12));
      expect(estimator.estimate(result(topSim: 0.3, dense: [1], keyword: [1])),
          closeTo(0.4, 1e-12));
    });

    test('keyword-only and empty results', () {
      expect(estimator.estimate(result(keyword: [1])), 0.5);
      expect(estimator.estimate(result()), 0);
      expect(estimator.estimate(result(topSim: 0.9, empty: true)), 0);
    });
  });

  group('RoutingPolicy', () {
    const policy = RoutingPolicy(abstainBelow: 0.2, cloudBelow: 0.45);

    AnswerRoute route(double c,
            {bool ctx = true,
            bool enabled = false,
            bool configured = false,
            bool asked = false}) =>
        policy
            .decide(
              confidence: c,
              hasContext: ctx,
              cloudEnabled: enabled,
              cloudConfigured: configured,
              userRequestedCloud: asked,
            )
            .route;

    test('cloud off: abstain below floor, otherwise on-device', () {
      expect(route(0.1), AnswerRoute.abstain);
      expect(route(0.3), AnswerRoute.onDevice);
      expect(route(0.9), AnswerRoute.onDevice);
      expect(route(0.9, ctx: false), AnswerRoute.abstain);
    });

    test('cloud only for low confidence when enabled AND configured', () {
      expect(route(0.3, enabled: true, configured: true), AnswerRoute.cloud);
      expect(route(0.3, enabled: true), AnswerRoute.onDevice);
      expect(route(0.3, configured: true), AnswerRoute.onDevice);
      expect(route(0.6, enabled: true, configured: true), AnswerRoute.onDevice);
      // Too weak to be worth sending anywhere.
      expect(route(0.1, enabled: true, configured: true), AnswerRoute.abstain);
    });

    test('user request goes to cloud only when allowed', () {
      expect(route(0.9, enabled: true, configured: true, asked: true),
          AnswerRoute.cloud);
      expect(route(0.1, enabled: true, configured: true, asked: true),
          AnswerRoute.cloud);
      expect(route(0.9, asked: true), AnswerRoute.onDevice);
      expect(
          route(0.9, ctx: false, enabled: true, configured: true, asked: true),
          AnswerRoute.abstain);
    });

    test('keptOnDevice', () {
      expect(AnswerRoute.onDevice.keptOnDevice, isTrue);
      expect(AnswerRoute.abstain.keptOnDevice, isTrue);
      expect(AnswerRoute.cloud.keptOnDevice, isFalse);
    });
  });
}
