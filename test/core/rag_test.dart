import 'package:flutter_test/flutter_test.dart';
import 'package:private_doc_assistant/src/core/metrics/query_metrics.dart';
import 'package:private_doc_assistant/src/core/rag/ask_service.dart';
import 'package:private_doc_assistant/src/core/rag/grounding.dart';
import 'package:private_doc_assistant/src/core/rag/prompt_builder.dart';
import 'package:private_doc_assistant/src/core/rag/routing.dart';
import 'package:private_doc_assistant/src/core/retrieval/retriever.dart';

import '../fakes/fakes.dart';

const _e14 = 'Error E14 means low water flow. Check the strainer and open '
    'all valves.';
const _filter = 'Clean the air filter every three months using part '
    'TX-200-FLT.';

List<SourceRef> _sources() => const PromptBuilder().build('q', [
      RetrievedChunk(
          chunk: storedChunk(1, fileName: 'manual.pdf', page: 6, text: _e14),
          score: 1),
      RetrievedChunk(
          chunk: storedChunk(2,
              fileName: 'manual.pdf', page: 5, pageEnd: 6, text: _filter),
          score: 0.5),
    ]).sources;

/// A retriever that returns canned results regardless of the query.
class _CannedRetriever implements Retriever {
  _CannedRetriever(this.result);

  final RetrievalResult result;
  int calls = 0;

  @override
  Future<RetrievalResult> retrieve(String query,
      {int k = 5, RetrievalMode mode = RetrievalMode.hybrid}) async {
    calls++;
    return result;
  }
}

RetrievalResult _retrieval({required double? topSim, bool empty = false}) =>
    RetrievalResult(
      query: 'q',
      mode: RetrievalMode.hybrid,
      chunks: empty
          ? const []
          : [
              RetrievedChunk(
                  chunk: storedChunk(1,
                      fileName: 'manual.pdf', page: 6, text: _e14),
                  score: 0.03),
              RetrievedChunk(
                  chunk: storedChunk(2,
                      fileName: 'manual.pdf', page: 5, text: _filter),
                  score: 0.02),
            ],
      denseIds: empty ? const [] : const [1, 2],
      keywordIds: empty ? const [] : const [1],
      topDenseSimilarity: empty ? null : topSim,
      embedLatency: const Duration(milliseconds: 5),
      searchLatency: const Duration(milliseconds: 3),
      totalLatency: const Duration(milliseconds: 9),
    );

void main() {
  group('citations and I-don\'t-know detection', () {
    test('extracts [n], [n][m] and [n, m] in order, ignoring bad indexes', () {
      expect(extractCitations('A [2]. B [1][2]. C [3, 1]. D [9].', maxIndex: 3),
          [2, 1, 3]);
      expect(extractCitations('No citations here.', maxIndex: 3), isEmpty);
    });

    test('recognises abstentions', () {
      expect(isIdkAnswer("I don't know."), isTrue);
      expect(isIdkAnswer('I do not know based on these sources.'), isTrue);
      expect(isIdkAnswer('  I dont know'), isTrue);
      expect(isIdkAnswer('I know that E14 means low flow [1].'), isFalse);
    });

    test('stripCitations', () {
      expect(stripCitations('Low flow [1][2]. Done [3, 4].'), 'Low flow . Done .');
    });
  });

  group('GroundingChecker', () {
    const checker = GroundingChecker();

    test('grounded when cited sources contain the answer words', () {
      final v = checker.check(
          'E14 means low water flow; check the strainer [1].', _sources());
      expect(v.grounded, isTrue);
      expect(v.citedSources, [1]);
      expect(v.lexicalSupport, 1);
    });

    test('not grounded without citations', () {
      final v = checker.check('E14 means low water flow.', _sources());
      expect(v.grounded, isFalse);
      expect(v.reason, contains('cites no source'));
    });

    test('not grounded when the cited source does not support it', () {
      final v = checker.check(
          'The compressor warranty lasts seven years after registration [2].',
          _sources());
      expect(v.grounded, isFalse);
      expect(v.lexicalSupport, lessThan(0.45));
    });

    test('short cited answers pass on citations alone', () {
      final v = checker.check('TX-200-FLT [2].', _sources());
      expect(v.grounded, isTrue);
    });

    test('I don\'t know is a grounded abstention', () {
      final v = checker.check("I don't know.", _sources());
      expect(v.saidIdk, isTrue);
      expect(v.grounded, isTrue);
    });
  });

  group('PromptBuilder', () {
    test('numbers sources with file and page labels', () {
      final built = const PromptBuilder().build('What is E14?', [
        RetrievedChunk(
            chunk: storedChunk(1, fileName: 'manual.pdf', page: 6, text: _e14),
            score: 1),
        RetrievedChunk(
            chunk: storedChunk(2,
                fileName: 'manual.pdf', page: 5, pageEnd: 6, text: _filter),
            score: 1),
      ]);
      expect(built.sources.map((s) => s.index), [1, 2]);
      expect(built.text, contains('[1] (manual.pdf, p. 6)'));
      expect(built.text, contains('[2] (manual.pdf, pp. 5-6)'));
      expect(built.text, contains(kIdkModelPhrase));
      expect(built.text.trim(), endsWith('Answer:'));
      expect(built.text, contains('Question: What is E14?'));
    });

    test('respects the context budget', () {
      final long = 'word ' * 1000;
      final built = const PromptBuilder(maxContextChars: 1500, maxChunkChars: 1000)
          .build('q', [
        for (var i = 1; i <= 5; i++)
          RetrievedChunk(chunk: storedChunk(i, text: long), score: 1),
      ]);
      // 1000 chars for [1], 500 for [2], then the remaining budget is spent.
      expect(built.sources, hasLength(2));
      expect(built.text.length, lessThan(1500 + 800));
    });
  });

  group('AskService', () {
    late InMemoryMetricsRepository metrics;

    setUp(() => metrics = InMemoryMetricsRepository());

    AskService service(RetrievalResult r, FakeLlm llm) => AskService(
          retriever: _CannedRetriever(r),
          localLlm: llm,
          metrics: metrics,
          memory: FakeMemoryProbe([100, 300, 200]),
        );

    const policy = RoutingPolicy(abstainBelow: 0.2, cloudBelow: 0.45);

    test('confident retrieval answers on-device with citations + metrics',
        () async {
      final llm = FakeLlm(['E14 means ', 'low water flow ', '[1].']);
      final events =
          await service(_retrieval(topSim: 0.8), llm).ask('E14?', policy: policy).toList();

      expect(events.first, isA<AskRetrieved>());
      final tokens = events.whereType<AskToken>().map((t) => t.text).join();
      expect(tokens, 'E14 means low water flow [1].');
      final answer = (events.last as AskCompleted).answer;
      expect(answer.route, AnswerRoute.onDevice);
      expect(answer.displayText, 'E14 means low water flow [1].');
      expect(answer.citedSources.single.page, 6);
      expect(answer.leftDevice, isFalse);
      expect(llm.loaded, isTrue);
      expect(llm.prompts.single, contains('Error E14 means low water flow'));

      final m = answer.metrics;
      expect(m.outputTokens, 6);
      expect(m.ttftMs, isNotNull);
      expect(m.peakRssBytes, 300);
      expect(m.retrievalMs, 9);
      expect(m.embedMs, 5);
      expect((await metrics.recent()).single.route, AnswerRoute.onDevice);
    });

    test('weak retrieval abstains without calling any model', () async {
      final llm = FakeLlm(['should not run']);
      final events = await service(_retrieval(topSim: 0.2, empty: true), llm)
          .ask('Capital of Australia?', policy: policy)
          .toList();
      final answer = (events.last as AskCompleted).answer;
      expect(answer.route, AnswerRoute.abstain);
      expect(answer.displayText, kIdkUserMessage);
      expect(llm.prompts, isEmpty);
      expect(answer.metrics.route.keptOnDevice, isTrue);
    });

    test('unsupported model output is replaced by I don\'t know', () async {
      final llm =
          FakeLlm(['The warranty is seven years and covers lasers [2].']);
      final events = await service(_retrieval(topSim: 0.8), llm)
          .ask('Warranty?', policy: policy)
          .toList();
      final answer = (events.last as AskCompleted).answer;
      expect(answer.displayText, kIdkUserMessage);
      expect(answer.suppressedUnsupportedAnswer, isTrue);
      expect(answer.citedSources, isEmpty);
      expect(answer.verdict!.citedSources, [2]);
      expect(answer.rawText, contains('lasers'));
      expect(answer.metrics.grounded, isFalse);
    });

    test('low confidence goes to the cloud only when enabled', () async {
      final llm = FakeLlm(['local [1].']);
      final cloud = FakeCloud(['E14 means low water flow [1].']);
      // topSim 0.6 -> 0.6*0.4286 + 0.25*0.5 + 0.15 = 0.532 (on-device);
      // topSim 0.5 -> 0.0857 + 0.125 + 0.15 = 0.361 (cloud band).
      final events = await service(_retrieval(topSim: 0.5), llm)
          .ask('E14?', policy: policy, cloud: cloud, cloudEnabled: true)
          .toList();
      final answer = (events.last as AskCompleted).answer;
      expect(answer.route, AnswerRoute.cloud);
      expect(answer.leftDevice, isTrue);
      expect(cloud.prompts, hasLength(1));
      expect(llm.prompts, isEmpty);
      expect(answer.metrics.peakRssBytes, isNull);
      expect(answer.metrics.outputTokens, isNull);

      final offline = await service(_retrieval(topSim: 0.5), llm)
          .ask('E14?', policy: policy, cloud: cloud)
          .toList();
      expect((offline.last as AskCompleted).answer.route, AnswerRoute.onDevice);
    });

    test('forceCloud sends a confident question to the cloud', () async {
      final cloud = FakeCloud(["I don't know."]);
      final events = await service(_retrieval(topSim: 0.9), FakeLlm([]))
          .ask('E14?',
              policy: policy, cloud: cloud, cloudEnabled: true, forceCloud: true)
          .toList();
      final answer = (events.last as AskCompleted).answer;
      expect(answer.route, AnswerRoute.cloud);
      expect(answer.displayText, kIdkUserMessage);
      expect(answer.verdict!.saidIdk, isTrue);
    });

    test('summary counts local abstentions as on-device', () async {
      final llm = FakeLlm(['E14 means low water flow [1].']);
      await service(_retrieval(topSim: 0.8), llm).ask('a', policy: policy).toList();
      await service(_retrieval(topSim: 0.1, empty: true), llm)
          .ask('b', policy: policy)
          .toList();
      await service(_retrieval(topSim: 0.5), llm)
          .ask('c', policy: policy, cloud: FakeCloud(['x [1].']), cloudEnabled: true)
          .toList();
      final summary = MetricsSummary.from(await metrics.recent());
      expect(summary.totalQueries, 3);
      expect(summary.onDeviceQueries, 1);
      expect(summary.abstainedQueries, 1);
      expect(summary.cloudQueries, 1);
      expect(summary.fullyOnDeviceShare, closeTo(2 / 3, 1e-12));
      expect(summary.maxQueryPeakRssBytes, 300);
    });
  });
}
