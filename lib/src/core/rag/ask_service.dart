import 'dart:async';

import 'package:private_doc_assistant/src/core/metrics/query_metrics.dart';
import 'package:private_doc_assistant/src/core/ports.dart';
import 'package:private_doc_assistant/src/core/rag/grounding.dart';
import 'package:private_doc_assistant/src/core/rag/prompt_builder.dart';
import 'package:private_doc_assistant/src/core/rag/routing.dart';
import 'package:private_doc_assistant/src/core/retrieval/retriever.dart';

sealed class AskEvent {
  const AskEvent();
}

/// Retrieval finished and the router picked who answers.
class AskRetrieved extends AskEvent {
  const AskRetrieved(this.retrieval, this.decision);

  final RetrievalResult retrieval;
  final RouteDecision decision;
}

/// A piece of streamed answer text.
class AskToken extends AskEvent {
  const AskToken(this.text);

  final String text;
}

class AskCompleted extends AskEvent {
  const AskCompleted(this.answer);

  final AskAnswer answer;
}

class AskAnswer {
  const AskAnswer({
    required this.question,
    required this.displayText,
    required this.rawText,
    required this.decision,
    required this.sources,
    required this.citedSources,
    required this.verdict,
    required this.metrics,
    required this.generatorName,
    this.stopped = false,
  });

  final String question;

  /// What the UI shows: the model's answer, or the "I don't know" message
  /// when the router abstained or the answer failed the grounding check.
  final String displayText;

  /// Unmodified model output ('' if no model ran).
  final String rawText;
  final RouteDecision decision;
  final List<SourceRef> sources;
  final List<SourceRef> citedSources;
  final GroundingVerdict? verdict;
  final QueryMetrics metrics;
  final String generatorName;
  final bool stopped;

  AnswerRoute get route => decision.route;

  bool get leftDevice => route == AnswerRoute.cloud;

  /// The model produced text that was replaced by "I don't know".
  bool get suppressedUnsupportedAnswer =>
      verdict != null && !verdict!.grounded && rawText.trim().isNotEmpty;
}

/// Samples RSS on a timer and remembers the peak.
class RssSampler {
  RssSampler(this._probe, {Duration interval = const Duration(milliseconds: 100)})
      : _peak = _probe.currentRss() {
    _timer = Timer.periodic(interval, (_) => _sample());
  }

  final MemoryProbe _probe;
  late final Timer _timer;
  int _peak;

  void _sample() {
    final now = _probe.currentRss();
    if (now > _peak) {
      _peak = now;
    }
  }

  /// Stops sampling and returns the peak observed.
  int stop() {
    _timer.cancel();
    _sample();
    return _peak;
  }
}

/// Retrieve -> route -> prompt -> stream -> ground -> record metrics.
///
/// Depends only on interfaces, so every branch (abstain, on-device, cloud,
/// unsupported answer) is covered by unit tests with fakes.
class AskService {
  AskService({
    required this.retriever,
    required this.localLlm,
    required this.metrics,
    required this.memory,
    this.confidence = const ConfidenceEstimator(),
    this.promptBuilder = const PromptBuilder(),
    this.grounding = const GroundingChecker(),
    this.generationOptions = const GenerationOptions(),
  });

  final Retriever retriever;
  final LlmEngine localLlm;
  final MetricsRepository metrics;
  final MemoryProbe memory;
  final ConfidenceEstimator confidence;
  final PromptBuilder promptBuilder;
  final GroundingChecker grounding;
  final GenerationOptions generationOptions;

  TextGenerator? _active;
  bool _stopRequested = false;

  /// Stops the answer being generated, if any.
  Future<void> stop() async {
    _stopRequested = true;
    await _active?.cancel();
  }

  Stream<AskEvent> ask(
    String question, {
    required RoutingPolicy policy,
    RetrievalMode mode = RetrievalMode.hybrid,
    int k = 5,
    TextGenerator? cloud,
    bool cloudEnabled = false,
    bool forceCloud = false,
  }) async* {
    _stopRequested = false;
    final retrieval = await retriever.retrieve(question, k: k, mode: mode);
    final score = confidence.estimate(retrieval);
    final decision = policy.decide(
      confidence: score,
      hasContext: !retrieval.isEmpty,
      cloudEnabled: cloudEnabled,
      cloudConfigured: cloud != null,
      userRequestedCloud: forceCloud,
    );
    yield AskRetrieved(retrieval, decision);

    final retrievalMs = _ms(retrieval.totalLatency);
    final embedMs = retrieval.embedLatency == Duration.zero
        ? null
        : _ms(retrieval.embedLatency);

    if (decision.route == AnswerRoute.abstain) {
      final m = QueryMetrics(
        at: DateTime.now(),
        route: AnswerRoute.abstain,
        mode: mode,
        confidence: score,
        retrievalMs: retrievalMs,
        embedMs: embedMs,
        saidIdk: true,
      );
      await metrics.add(m);
      yield AskCompleted(AskAnswer(
        question: question,
        displayText: kIdkUserMessage,
        rawText: '',
        decision: decision,
        sources: const [],
        citedSources: const [],
        verdict: null,
        metrics: m,
        generatorName: 'Router',
      ));
      return;
    }

    final prompt = promptBuilder.build(question, retrieval.chunks);
    final TextGenerator generator =
        decision.route == AnswerRoute.cloud ? cloud! : localLlm;
    if (generator is LlmEngine && !generator.isLoaded) {
      await generator.load();
    }

    _active = generator;
    final sampler = RssSampler(memory);
    final raw = StringBuffer();
    final watch = Stopwatch()..start();
    Duration? firstToken;
    var peakRss = 0;
    try {
      await for (final piece in
          generator.generate(prompt.text, options: generationOptions)) {
        if (piece.isEmpty) {
          continue;
        }
        firstToken ??= watch.elapsed;
        raw.write(piece);
        yield AskToken(piece);
        if (_stopRequested) {
          break;
        }
      }
    } finally {
      peakRss = sampler.stop();
      _active = null;
    }
    final end = watch.elapsed;
    final rawText = raw.toString().trim();

    int? outputTokens;
    int? promptTokens;
    if (generator is LlmEngine) {
      outputTokens = rawText.isEmpty ? 0 : await generator.countTokens(rawText);
      promptTokens = await generator.countTokens(prompt.text);
    }

    final verdict = grounding.check(rawText, prompt.sources);
    final showModelText = verdict.grounded && !verdict.saidIdk;
    final m = QueryMetrics(
      at: DateTime.now(),
      route: decision.route,
      mode: mode,
      confidence: score,
      retrievalMs: retrievalMs,
      embedMs: embedMs,
      ttftMs: firstToken == null ? null : _ms(firstToken),
      decodeMs: firstToken == null ? null : _ms(end - firstToken),
      promptTokens: promptTokens,
      outputTokens: outputTokens,
      peakRssBytes: generator.isRemote ? null : peakRss,
      grounded: verdict.grounded,
      saidIdk: verdict.saidIdk || !showModelText,
    );
    await metrics.add(m);
    yield AskCompleted(AskAnswer(
      question: question,
      displayText: showModelText ? rawText : kIdkUserMessage,
      rawText: rawText,
      decision: decision,
      sources: prompt.sources,
      citedSources: showModelText
          ? [for (final n in verdict.citedSources) prompt.sources[n - 1]]
          : const [],
      verdict: verdict,
      metrics: m,
      generatorName: generator.name,
      stopped: _stopRequested,
    ));
  }

  static double _ms(Duration d) => d.inMicroseconds / 1000;
}
