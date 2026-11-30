import 'package:private_doc_assistant/src/core/eval/eval_set.dart';
import 'package:private_doc_assistant/src/core/eval/metrics.dart';
import 'package:private_doc_assistant/src/core/models.dart';
import 'package:private_doc_assistant/src/core/rag/routing.dart';
import 'package:private_doc_assistant/src/core/retrieval/retriever.dart';

class ModeReport {
  const ModeReport({
    required this.mode,
    required this.recallAt1,
    required this.recallAtK,
    required this.mrr,
    required this.meanLatencyMs,
    required this.p90LatencyMs,
    required this.ranks,
  });

  final RetrievalMode mode;
  final double recallAt1;
  final double recallAtK;
  final double mrr;
  final double meanLatencyMs;
  final double p90LatencyMs;

  /// Rank of the first relevant chunk per question (null = not found).
  final List<int?> ranks;
}

/// How the router would treat answerable vs unanswerable questions,
/// assuming cloud fallback is enabled and configured.
class CalibrationReport {
  const CalibrationReport({
    required this.answerable,
    required this.unanswerable,
  });

  final Map<AnswerRoute, int> answerable;
  final Map<AnswerRoute, int> unanswerable;

  static double share(Map<AnswerRoute, int> counts, AnswerRoute route) {
    final total = counts.values.fold<int>(0, (a, b) => a + b);
    return total == 0 ? 0 : (counts[route] ?? 0) / total;
  }
}

class EvalReport {
  const EvalReport({
    required this.questions,
    required this.modes,
    required this.k,
    required this.mrrCutoff,
    required this.finishedAt,
    this.calibration,
  });

  final List<EvalQuestion> questions;
  final List<ModeReport> modes;
  final int k;
  final int mrrCutoff;
  final DateTime finishedAt;
  final CalibrationReport? calibration;

  String toMarkdown() {
    final b = StringBuffer()
      ..writeln('| Retrieval | Recall@1 | Recall@$k | MRR@$mrrCutoff '
          '| Mean latency (ms) | p90 latency (ms) |')
      ..writeln('|---|---|---|---|---|---|');
    for (final m in modes) {
      b.writeln('| ${m.mode.label} | ${_f(m.recallAt1)} | ${_f(m.recallAtK)} '
          '| ${_f(m.mrr)} | ${m.meanLatencyMs.toStringAsFixed(1)} '
          '| ${m.p90LatencyMs.toStringAsFixed(1)} |');
    }
    b
      ..writeln()
      ..writeln('n = ${questions.length} questions, '
          'relevant = chunk from the expected document covering the '
          'expected page.');
    final c = calibration;
    if (c != null) {
      b
        ..writeln()
        ..writeln('| Router (cloud enabled) | On-device | Cloud | Abstain |')
        ..writeln('|---|---|---|---|')
        ..writeln(_calibrationRow('Answerable', c.answerable))
        ..writeln(_calibrationRow('Unanswerable', c.unanswerable));
    }
    return b.toString();
  }

  /// One row per question with the first-relevant rank in each mode.
  String toCsv() {
    final b = StringBuffer()
      ..writeln([
        'id',
        'question',
        'doc',
        'page',
        for (final m in modes) '${m.mode.name}_rank',
      ].join(','));
    for (var i = 0; i < questions.length; i++) {
      final q = questions[i];
      b.writeln([
        q.id,
        '"${q.question.replaceAll('"', '""')}"',
        q.docFileName,
        q.page,
        for (final m in modes) m.ranks[i]?.toString() ?? '',
      ].join(','));
    }
    return b.toString();
  }

  static String _f(double v) => v.toStringAsFixed(3);

  static String _calibrationRow(String label, Map<AnswerRoute, int> counts) {
    String pct(AnswerRoute r) =>
        '${(CalibrationReport.share(counts, r) * 100).toStringAsFixed(0)}%';
    return '| $label | ${pct(AnswerRoute.onDevice)} | ${pct(AnswerRoute.cloud)} '
        '| ${pct(AnswerRoute.abstain)} |';
  }
}

sealed class EvalEvent {
  const EvalEvent();
}

class EvalProgress extends EvalEvent {
  const EvalProgress(this.done, this.total, this.label);

  final int done;
  final int total;
  final String label;
}

class EvalFinished extends EvalEvent {
  const EvalFinished(this.report);

  final EvalReport report;
}

/// True if [chunk] is a correct hit for [q]: same file (compared by base
/// name, case-insensitive) and the chunk covers the expected page.
bool isRelevant(StoredChunk chunk, EvalQuestion q) =>
    _baseName(chunk.fileName) == _baseName(q.docFileName) &&
    chunk.coversPage(q.page);

String _baseName(String path) =>
    path.split(RegExp(r'[\\/]')).last.trim().toLowerCase();

/// Runs every question through each retrieval mode and scores the results.
class EvalRunner {
  const EvalRunner({
    required this.retriever,
    this.k = 5,
    this.mrrCutoff = 10,
    this.confidence = const ConfidenceEstimator(),
    this.policy = const RoutingPolicy(),
  });

  final Retriever retriever;
  final int k;
  final int mrrCutoff;
  final ConfidenceEstimator confidence;
  final RoutingPolicy policy;

  Stream<EvalEvent> run(
    List<EvalQuestion> questions, {
    List<RetrievalMode> modes = RetrievalMode.values,
    List<String> unanswerable = const [],
  }) async* {
    final depth = mrrCutoff > k ? mrrCutoff : k;
    final total = questions.length * modes.length + unanswerable.length;
    var done = 0;
    final reports = <ModeReport>[];
    final answerableRoutes = <AnswerRoute, int>{};

    for (final mode in modes) {
      final relevance = <List<bool>>[];
      final latencies = <double>[];
      final ranks = <int?>[];
      for (final q in questions) {
        final result = await retriever.retrieve(q.question, k: depth, mode: mode);
        final rel = [for (final c in result.chunks) isRelevant(c.chunk, q)];
        relevance.add(rel);
        ranks.add(firstRelevantRank(rel, cutoff: mrrCutoff));
        latencies.add(result.totalLatency.inMicroseconds / 1000);
        if (mode == RetrievalMode.hybrid) {
          _count(answerableRoutes, _route(result));
        }
        done++;
        yield EvalProgress(done, total, mode.label);
      }
      reports.add(ModeReport(
        mode: mode,
        recallAt1: recallAtK(relevance, 1),
        recallAtK: recallAtK(relevance, k),
        mrr: meanReciprocalRank(relevance, cutoff: mrrCutoff),
        meanLatencyMs: mean(latencies),
        p90LatencyMs: percentile(latencies, 90),
        ranks: ranks,
      ));
    }

    CalibrationReport? calibration;
    if (unanswerable.isNotEmpty && modes.contains(RetrievalMode.hybrid)) {
      final unanswerableRoutes = <AnswerRoute, int>{};
      for (final question in unanswerable) {
        final result = await retriever.retrieve(question, k: k);
        _count(unanswerableRoutes, _route(result));
        done++;
        yield EvalProgress(done, total, 'Router calibration');
      }
      calibration = CalibrationReport(
        answerable: answerableRoutes,
        unanswerable: unanswerableRoutes,
      );
    }

    yield EvalFinished(EvalReport(
      questions: questions,
      modes: reports,
      k: k,
      mrrCutoff: mrrCutoff,
      finishedAt: DateTime.now(),
      calibration: calibration,
    ));
  }

  AnswerRoute _route(RetrievalResult result) => policy
      .decide(
        confidence: confidence.estimate(result),
        hasContext: !result.isEmpty,
        cloudEnabled: true,
        cloudConfigured: true,
      )
      .route;

  static void _count(Map<AnswerRoute, int> counts, AnswerRoute route) =>
      counts.update(route, (c) => c + 1, ifAbsent: () => 1);
}
