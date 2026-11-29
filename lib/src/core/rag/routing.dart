import 'package:private_doc_assistant/src/core/retrieval/retriever.dart';

/// Turns retrieval evidence into one confidence number in [0, 1].
///
/// Three signals, weighted:
///  * how similar the best dense hit is (rescaled between [simFloor] and
///    [simCeil], which depend on the embedding model),
///  * whether dense and keyword search agree on the top results,
///  * whether keyword search found anything at all.
/// The weights are deliberately simple; the eval screen's router-calibration
/// report shows how they behave on answerable vs unanswerable questions.
class ConfidenceEstimator {
  const ConfidenceEstimator({
    this.simFloor = 0.45,
    this.simCeil = 0.80,
    this.similarityWeight = 0.6,
    this.agreementWeight = 0.25,
    this.keywordWeight = 0.15,
    this.agreementDepth = 5,
  });

  final double simFloor;
  final double simCeil;
  final double similarityWeight;
  final double agreementWeight;
  final double keywordWeight;
  final int agreementDepth;

  double estimate(RetrievalResult r) {
    if (r.isEmpty) {
      return 0;
    }
    final sim = r.topDenseSimilarity;
    final keywordFound = r.keywordIds.isNotEmpty;
    if (sim == null) {
      // Keyword-only retrieval: all we know is whether terms matched.
      return keywordFound ? 0.5 : 0;
    }
    final simScore = ((sim - simFloor) / (simCeil - simFloor)).clamp(0.0, 1.0);
    final denseTop = r.denseIds.take(agreementDepth).toSet();
    final keywordTop = r.keywordIds.take(agreementDepth).toSet();
    final agreement = denseTop.isEmpty
        ? 0.0
        : denseTop.intersection(keywordTop).length / denseTop.length;
    return similarityWeight * simScore +
        agreementWeight * agreement +
        keywordWeight * (keywordFound ? 1 : 0);
  }
}

enum AnswerRoute {
  onDevice('On-device'),
  cloud('Cloud'),
  abstain('Abstained');

  const AnswerRoute(this.label);

  final String label;

  /// True when nothing left the phone for this query.
  bool get keptOnDevice => this != AnswerRoute.cloud;
}

class RouteDecision {
  const RouteDecision(this.route, this.reason, this.confidence);

  final AnswerRoute route;
  final String reason;
  final double confidence;

  @override
  String toString() => 'RouteDecision(${route.name}, $reason, '
      '${confidence.toStringAsFixed(2)})';
}

/// Decides who answers: the on-device model, the optional cloud model, or
/// nobody ("I don't know").
///
/// * Nothing retrieved, or confidence below [abstainBelow]: abstain locally.
///   Sending weak context to the cloud would leak data for no benefit.
/// * The user explicitly asked for cloud and cloud is enabled + configured:
///   cloud.
/// * Confidence below [cloudBelow] with cloud enabled + configured: cloud,
///   because a 1B model is most likely to hallucinate on weak evidence.
/// * Otherwise: on-device.
class RoutingPolicy {
  const RoutingPolicy({this.abstainBelow = 0.20, this.cloudBelow = 0.45})
      : assert(abstainBelow <= cloudBelow);

  final double abstainBelow;
  final double cloudBelow;

  RouteDecision decide({
    required double confidence,
    required bool hasContext,
    required bool cloudEnabled,
    required bool cloudConfigured,
    bool userRequestedCloud = false,
  }) {
    final cloudAvailable = cloudEnabled && cloudConfigured;
    if (!hasContext) {
      return RouteDecision(
          AnswerRoute.abstain, 'No passages matched the question', confidence);
    }
    if (userRequestedCloud && cloudAvailable) {
      return RouteDecision(AnswerRoute.cloud, 'You asked for cloud', confidence);
    }
    if (confidence < abstainBelow) {
      return RouteDecision(AnswerRoute.abstain,
          'Retrieved passages look unrelated to the question', confidence);
    }
    if (confidence < cloudBelow && cloudAvailable) {
      return RouteDecision(
          AnswerRoute.cloud, 'Low retrieval confidence', confidence);
    }
    final reason = userRequestedCloud
        ? 'Cloud requested but not enabled/configured'
        : 'Confident retrieval';
    return RouteDecision(AnswerRoute.onDevice, reason, confidence);
  }
}
