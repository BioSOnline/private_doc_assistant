import 'package:flutter_test/flutter_test.dart';
import 'package:private_doc_assistant/src/core/eval/eval_runner.dart';
import 'package:private_doc_assistant/src/core/eval/eval_set.dart';
import 'package:private_doc_assistant/src/core/eval/metrics.dart';
import 'package:private_doc_assistant/src/core/models.dart';
import 'package:private_doc_assistant/src/core/rag/routing.dart';
import 'package:private_doc_assistant/src/core/retrieval/retriever.dart';

import '../fakes/fakes.dart';

/// Returns a fixed ranking per (mode, question).
class _ScriptedRetriever implements Retriever {
  _ScriptedRetriever(this.script);

  final Map<RetrievalMode, Map<String, List<StoredChunk>>> script;
  static const double _topSim = 0.9;

  @override
  Future<RetrievalResult> retrieve(String query,
      {int k = 5, RetrievalMode mode = RetrievalMode.hybrid}) async {
    final chunks = (script[mode]?[query] ?? const <StoredChunk>[]).take(k);
    final ids = [for (final c in chunks) c.id];
    return RetrievalResult(
      query: query,
      mode: mode,
      chunks: [for (final c in chunks) RetrievedChunk(chunk: c, score: 1)],
      denseIds: ids,
      keywordIds: ids,
      topDenseSimilarity: ids.isEmpty ? null : _topSim,
      embedLatency: Duration.zero,
      searchLatency: Duration.zero,
      totalLatency: const Duration(milliseconds: 2),
    );
  }
}

void main() {
  group('metrics', () {
    final rel = [
      [true, false, false], // rank 1
      [false, false, true], // rank 3
      [false, false, false], // miss
      [false, true], // rank 2
    ];

    test('recall@k', () {
      expect(recallAtK(rel, 1), 0.25);
      expect(recallAtK(rel, 2), 0.5);
      expect(recallAtK(rel, 3), 0.75);
      expect(recallAtK(const [], 5), 0);
    });

    test('MRR with and without a cutoff', () {
      expect(meanReciprocalRank(rel), closeTo((1 + 1 / 3 + 0 + 1 / 2) / 4, 1e-12));
      expect(meanReciprocalRank(rel, cutoff: 2), closeTo((1 + 0.5) / 4, 1e-12));
      expect(firstRelevantRank(const [false, true]), 2);
      expect(firstRelevantRank(const [false, true], cutoff: 1), isNull);
    });

    test('percentile interpolates linearly', () {
      expect(percentile([40, 10, 30, 20], 50), 25);
      expect(percentile([10, 20, 30, 40], 90), closeTo(37, 1e-12));
      expect(percentile([5], 90), 5);
      expect(percentile(const [], 50), isNaN);
    });
  });

  group('parseEvalSet', () {
    test('JSON array with aliases', () {
      final qs = parseEvalSet('''
        [{"id": "a", "question": "Q1?", "doc": "x.pdf", "page": 2},
         {"question": "Q2?", "expected_doc": "y.md", "expected_page": "1"}]
      ''');
      expect(qs, hasLength(2));
      expect(qs[0].id, 'a');
      expect(qs[1].id, 'q2');
      expect(qs[1].docFileName, 'y.md');
      expect(qs[1].page, 1);
    });

    test('JSON Lines', () {
      final qs = parseEvalSet('{"question": "A?", "doc": "a.pdf", "page": 3}\n'
          '\n{"question": "B?", "document": "b.pdf", "page": 1}\n');
      expect([for (final q in qs) q.page], [3, 1]);
    });

    test('rejects malformed items', () {
      expect(() => parseEvalSet('[{"question": "A?", "page": 1}]'),
          throwsA(isA<EvalSetFormatException>()));
      expect(() => parseEvalSet('[{"question": "A?", "doc": "a", "page": 0}]'),
          throwsA(isA<EvalSetFormatException>()));
      expect(() => parseEvalSet(''), throwsA(isA<EvalSetFormatException>()));
      expect(() => parseEvalSet('[]'), throwsA(isA<EvalSetFormatException>()));
    });

    test('question lists accept strings or objects', () {
      expect(parseQuestionList('["a", {"question": "b"}, {"x": 1}]'), ['a', 'b']);
    });
  });

  test('relevance matches file base name and page range', () {
    const q = EvalQuestion(
        id: '1', question: 'q', docFileName: 'Manual.PDF', page: 3);
    expect(isRelevant(storedChunk(1, fileName: 'manual.pdf', page: 2, pageEnd: 3), q),
        isTrue);
    expect(isRelevant(storedChunk(1, fileName: 'dir/manual.pdf', page: 3), q),
        isTrue);
    expect(isRelevant(storedChunk(1, fileName: 'manual.pdf', page: 4), q),
        isFalse);
    expect(isRelevant(storedChunk(1, fileName: 'other.pdf', page: 3), q),
        isFalse);
  });

  test('EvalRunner scores every mode and the router', () async {
    const questions = [
      EvalQuestion(id: 'q1', question: 'one', docFileName: 'a.pdf', page: 1),
      EvalQuestion(id: 'q2', question: 'two', docFileName: 'a.pdf', page: 2),
    ];
    final hit1 = storedChunk(1, fileName: 'a.pdf', page: 1);
    final hit2 = storedChunk(2, fileName: 'a.pdf', page: 2);
    final noise = storedChunk(3, fileName: 'b.pdf', page: 1);
    final retriever = _ScriptedRetriever({
      RetrievalMode.dense: {
        'one': [noise, hit1],
        'two': [noise],
      },
      RetrievalMode.keyword: {
        'one': [hit1],
        'two': [noise, noise, hit2],
      },
      RetrievalMode.hybrid: {
        'one': [hit1],
        'two': [hit2],
      },
    });
    final run = await EvalRunner(retriever: retriever, k: 2)
        .run(questions, unanswerable: ['nothing here'])
        .toList();
    final progress = run.whereType<EvalProgress>().toList();
    expect(progress.last.done, 2 * 3 + 1);
    final report = (run.last as EvalFinished).report;

    final byMode = {for (final m in report.modes) m.mode: m};
    expect(byMode[RetrievalMode.dense]!.recallAt1, 0);
    expect(byMode[RetrievalMode.dense]!.recallAtK, 0.5);
    expect(byMode[RetrievalMode.dense]!.mrr, 0.25);
    expect(byMode[RetrievalMode.keyword]!.recallAt1, 0.5);
    expect(byMode[RetrievalMode.keyword]!.recallAtK, 0.5);
    expect(byMode[RetrievalMode.keyword]!.mrr, closeTo((1 + 1 / 3) / 2, 1e-12));
    expect(byMode[RetrievalMode.hybrid]!.recallAt1, 1);
    expect(byMode[RetrievalMode.hybrid]!.ranks, [1, 1]);
    expect(byMode[RetrievalMode.keyword]!.ranks, [1, 3]);
    expect(byMode[RetrievalMode.dense]!.meanLatencyMs, 2);

    final calibration = report.calibration!;
    expect(calibration.answerable[AnswerRoute.onDevice], 2);
    expect(calibration.unanswerable[AnswerRoute.abstain], 1);

    final md = report.toMarkdown();
    expect(md, contains('| Hybrid (RRF) | 1.000 | 1.000 | 1.000 |'));
    expect(md, contains('| Unanswerable | 0% | 0% | 100% |'));
    final csv = report.toCsv().trim().split('\n');
    expect(csv.first, 'id,question,doc,page,dense_rank,keyword_rank,hybrid_rank');
    expect(csv[2], 'q2,"two",a.pdf,2,,3,1');
  });
}
