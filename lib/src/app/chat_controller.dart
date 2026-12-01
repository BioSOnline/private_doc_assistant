import 'package:flutter/foundation.dart';
import 'package:private_doc_assistant/src/app/app_controller.dart';
import 'package:private_doc_assistant/src/core/rag/ask_service.dart';
import 'package:private_doc_assistant/src/core/rag/routing.dart';
import 'package:private_doc_assistant/src/core/retrieval/retriever.dart';
import 'package:private_doc_assistant/src/infra/cloud/openai_compatible_client.dart';

/// One question and its (possibly streaming) answer.
class ChatTurn {
  ChatTurn(this.question, {this.forcedCloud = false});

  final String question;
  final bool forcedCloud;
  final StringBuffer streamed = StringBuffer();
  RetrievalResult? retrieval;
  RouteDecision? decision;
  AskAnswer? answer;
  String? error;

  /// Host the question was sent to when it left the device.
  String? cloudHost;

  bool get isStreaming => answer == null && error == null;
}

class ChatController extends ChangeNotifier {
  ChatController(this.app);

  final AppController app;
  final List<ChatTurn> turns = [];
  bool _busy = false;

  bool get busy => _busy;

  Future<void> ask(String question, {bool forceCloud = false}) async {
    final q = question.trim();
    if (q.isEmpty || _busy) {
      return;
    }
    final turn = ChatTurn(q, forcedCloud: forceCloud);
    turns.add(turn);
    _busy = true;
    notifyListeners();

    OpenAiCompatibleClient? cloud;
    try {
      cloud = await app.cloudClient();
      final settings = app.settings;
      final events = app.askService.ask(
        q,
        policy: settings.routingPolicy,
        mode: settings.retrievalMode,
        k: settings.topK,
        cloud: cloud,
        cloudEnabled: settings.cloudEnabled,
        forceCloud: forceCloud,
      );
      await for (final event in events) {
        switch (event) {
          case AskRetrieved(:final retrieval, :final decision):
            turn.retrieval = retrieval;
            turn.decision = decision;
            if (decision.route == AnswerRoute.cloud) {
              turn.cloudHost = cloud?.host;
            }
          case AskToken(:final text):
            turn.streamed.write(text);
          case AskCompleted(:final answer):
            turn.answer = answer;
        }
        notifyListeners();
      }
    } catch (e) {
      turn.error = '$e';
    } finally {
      cloud?.close();
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> stop() => app.askService.stop();

  void clear() {
    if (_busy) {
      return;
    }
    turns.clear();
    notifyListeners();
  }
}
