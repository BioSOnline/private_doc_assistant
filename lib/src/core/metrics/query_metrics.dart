import 'package:private_doc_assistant/src/core/eval/metrics.dart';
import 'package:private_doc_assistant/src/core/rag/routing.dart';
import 'package:private_doc_assistant/src/core/retrieval/retriever.dart';

/// Measurements for one question.
class QueryMetrics {
  const QueryMetrics({
    required this.at,
    required this.route,
    required this.mode,
    required this.confidence,
    required this.retrievalMs,
    this.embedMs,
    this.ttftMs,
    this.decodeMs,
    this.promptTokens,
    this.outputTokens,
    this.peakRssBytes,
    this.grounded = true,
    this.saidIdk = false,
  });

  final DateTime at;
  final AnswerRoute route;
  final RetrievalMode mode;
  final double confidence;

  /// Query embedding + search + hydration.
  final double retrievalMs;
  final double? embedMs;

  /// Time from sending the prompt to the first generated text (includes
  /// prompt prefill). Null when the assistant abstained.
  final double? ttftMs;

  /// Time from the first to the last generated text.
  final double? decodeMs;
  final int? promptTokens;
  final int? outputTokens;

  /// Highest RSS sampled while this query ran.
  final int? peakRssBytes;
  final bool grounded;
  final bool saidIdk;

  /// Decode speed: tokens after the first divided by the time between the
  /// first and last token. Excludes prefill, which [ttftMs] covers.
  double? get tokensPerSecond {
    final tokens = outputTokens;
    final ms = decodeMs;
    if (tokens == null || ms == null || tokens < 2 || ms <= 0) {
      return null;
    }
    return (tokens - 1) / (ms / 1000);
  }

  /// Prompt-processing speed implied by TTFT.
  double? get prefillTokensPerSecond {
    final tokens = promptTokens;
    final ms = ttftMs;
    if (tokens == null || ms == null || ms <= 0) {
      return null;
    }
    return tokens / (ms / 1000);
  }

  Map<String, Object?> toJson() => {
        'at': at.toIso8601String(),
        'route': route.name,
        'mode': mode.name,
        'confidence': confidence,
        'retrievalMs': retrievalMs,
        'embedMs': embedMs,
        'ttftMs': ttftMs,
        'decodeMs': decodeMs,
        'promptTokens': promptTokens,
        'outputTokens': outputTokens,
        'peakRssBytes': peakRssBytes,
        'grounded': grounded,
        'saidIdk': saidIdk,
      };

  static QueryMetrics fromJson(Map<String, Object?> json) {
    double? d(String key) => (json[key] as num?)?.toDouble();
    int? i(String key) => (json[key] as num?)?.toInt();
    return QueryMetrics(
      at: DateTime.parse(json['at']! as String),
      route: AnswerRoute.values.byName(json['route']! as String),
      mode: RetrievalMode.byName(json['mode'] as String?),
      confidence: d('confidence') ?? 0,
      retrievalMs: d('retrievalMs') ?? 0,
      embedMs: d('embedMs'),
      ttftMs: d('ttftMs'),
      decodeMs: d('decodeMs'),
      promptTokens: i('promptTokens'),
      outputTokens: i('outputTokens'),
      peakRssBytes: i('peakRssBytes'),
      grounded: json['grounded'] as bool? ?? true,
      saidIdk: json['saidIdk'] as bool? ?? false,
    );
  }
}

/// Median / p90 pair.
class Spread {
  const Spread(this.median, this.p90, this.n);

  final double median;
  final double p90;
  final int n;

  static Spread of(List<double> values) =>
      Spread(percentile(values, 50), percentile(values, 90), values.length);

  bool get isEmpty => n == 0;
}

/// Aggregates shown on the metrics screen.
class MetricsSummary {
  const MetricsSummary({
    required this.totalQueries,
    required this.onDeviceQueries,
    required this.cloudQueries,
    required this.abstainedQueries,
    required this.tokensPerSecond,
    required this.prefillTokensPerSecond,
    required this.ttftMs,
    required this.retrievalMs,
    required this.maxQueryPeakRssBytes,
  });

  final int totalQueries;

  /// Answered by the local model.
  final int onDeviceQueries;
  final int cloudQueries;

  /// "I don't know" without calling any model (kept on-device).
  final int abstainedQueries;

  /// On-device generations only.
  final Spread tokensPerSecond;
  final Spread prefillTokensPerSecond;
  final Spread ttftMs;

  /// All queries.
  final Spread retrievalMs;
  final int? maxQueryPeakRssBytes;

  /// Share of queries where nothing left the device (local answers and
  /// local abstentions).
  double get fullyOnDeviceShare => totalQueries == 0
      ? 0
      : (onDeviceQueries + abstainedQueries) / totalQueries;

  static MetricsSummary from(List<QueryMetrics> all) {
    final local = all.where((m) => m.route == AnswerRoute.onDevice).toList();
    final peaks = [
      for (final m in local)
        if (m.peakRssBytes != null) m.peakRssBytes!,
    ];
    return MetricsSummary(
      totalQueries: all.length,
      onDeviceQueries: local.length,
      cloudQueries: all.where((m) => m.route == AnswerRoute.cloud).length,
      abstainedQueries: all.where((m) => m.route == AnswerRoute.abstain).length,
      tokensPerSecond: Spread.of([
        for (final m in local)
          if (m.tokensPerSecond != null) m.tokensPerSecond!,
      ]),
      prefillTokensPerSecond: Spread.of([
        for (final m in local)
          if (m.prefillTokensPerSecond != null) m.prefillTokensPerSecond!,
      ]),
      ttftMs: Spread.of([
        for (final m in local)
          if (m.ttftMs != null) m.ttftMs!,
      ]),
      retrievalMs: Spread.of([for (final m in all) m.retrievalMs]),
      maxQueryPeakRssBytes:
          peaks.isEmpty ? null : peaks.reduce((a, b) => a > b ? a : b),
    );
  }
}

/// Persistence for [QueryMetrics]; SQLite in the app, memory in tests.
abstract interface class MetricsRepository {
  Future<void> add(QueryMetrics metrics);

  /// Most recent first.
  Future<List<QueryMetrics>> recent({int limit = 500});

  Future<void> clear();
}

class InMemoryMetricsRepository implements MetricsRepository {
  final List<QueryMetrics> _items = [];

  @override
  Future<void> add(QueryMetrics metrics) async => _items.add(metrics);

  @override
  Future<List<QueryMetrics>> recent({int limit = 500}) async =>
      _items.reversed.take(limit).toList();

  @override
  Future<void> clear() async => _items.clear();
}
