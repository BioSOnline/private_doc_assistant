import 'package:material_ui/material_ui.dart';
import 'package:private_doc_assistant/src/app/app_controller.dart';
import 'package:private_doc_assistant/src/app/chat_controller.dart';
import 'package:private_doc_assistant/src/core/rag/prompt_builder.dart';
import 'package:private_doc_assistant/src/core/rag/routing.dart';
import 'package:private_doc_assistant/src/ui/format.dart';

class AskScreen extends StatefulWidget {
  const AskScreen({super.key, required this.app, required this.chat});

  final AppController app;
  final ChatController chat;

  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  bool _forceCloud = false;

  @override
  void initState() {
    super.initState();
    widget.chat.addListener(_scrollToEnd);
  }

  @override
  void dispose() {
    widget.chat.removeListener(_scrollToEnd);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  void _send() {
    final ready = widget.app.embedderReady && widget.app.llmReady;
    final text = _input.text;
    if (!ready || widget.chat.busy || text.trim().isEmpty) {
      return;
    }
    _input.clear();
    widget.chat.ask(text, forceCloud: _forceCloud);
    setState(() => _forceCloud = false);
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final chat = widget.chat;
    return ListenableBuilder(
      listenable: Listenable.merge([app, chat]),
      builder: (context, _) {
        final cloudAvailable = app.settings.cloudEnabled && app.cloudConfigured;
        final ready = app.embedderReady && app.llmReady;
        return Column(
          children: [
            if (!ready)
              const MaterialBanner(
                content: Text('Download the embedding and language models '
                    '(Models icon above) to ask questions.'),
                actions: [SizedBox.shrink()],
              ),
            Expanded(
              child: chat.turns.isEmpty
                  ? const _EmptyChat()
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.all(12),
                      itemCount: chat.turns.length,
                      itemBuilder: (context, i) =>
                          _TurnView(turn: chat.turns[i]),
                    ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                child: Row(
                  children: [
                    if (cloudAvailable)
                      IconButton(
                        tooltip: _forceCloud
                            ? 'This question will be sent to the cloud'
                            : 'Ask the cloud model for this question',
                        isSelected: _forceCloud,
                        icon: const Icon(Icons.cloud_outlined),
                        selectedIcon: const Icon(Icons.cloud),
                        onPressed: () =>
                            setState(() => _forceCloud = !_forceCloud),
                      ),
                    Expanded(
                      child: TextField(
                        controller: _input,
                        enabled: ready,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onSubmitted:
                            ready && !chat.busy ? (_) => _send() : null,
                        decoration: InputDecoration(
                          hintText: _forceCloud
                              ? 'Ask (will leave the device)...'
                              : 'Ask your documents...',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (chat.busy)
                      IconButton.filledTonal(
                        tooltip: 'Stop',
                        icon: const Icon(Icons.stop),
                        onPressed: chat.stop,
                      )
                    else
                      IconButton.filled(
                        tooltip: 'Send',
                        icon: const Icon(Icons.send),
                        onPressed: ready ? _send : null,
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _EmptyChat extends StatelessWidget {
  const _EmptyChat();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          'Ask a question about your documents. Answers cite the document '
          'and page they came from, and the assistant says "I don\'t know" '
          'when your documents do not support an answer.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.outline),
        ),
      ),
    );
  }
}

class _TurnView extends StatelessWidget {
  const _TurnView({required this.turn});

  final ChatTurn turn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final answer = turn.answer;
    final error = turn.error;
    final text = answer?.displayText ?? turn.streamed.toString();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 320),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(turn.question),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _RouteBadge(turn: turn),
                  const SizedBox(height: 8),
                  if (error != null)
                    Text(error,
                        style: TextStyle(color: theme.colorScheme.error))
                  else if (text.isEmpty && turn.isStreaming)
                    const LinearProgressIndicator()
                  else
                    SelectableText(text),
                  if (answer != null && answer.suppressedUnsupportedAnswer)
                    _Collapsible(
                      title: 'Model draft hidden: '
                          '${answer.verdict?.reason ?? 'not supported'}',
                      child: Text(answer.rawText,
                          style: theme.textTheme.bodySmall),
                    ),
                  if (answer != null && answer.citedSources.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final s in answer.citedSources)
                          ActionChip(
                            avatar: const Icon(Icons.bookmark_outline, size: 16),
                            label: Text('[${s.index}] ${s.fileName}, '
                                '${s.pageLabel}'),
                            onPressed: () => _showSource(context, s),
                          ),
                      ],
                    ),
                  ],
                  if (answer != null && answer.sources.isNotEmpty)
                    _Collapsible(
                      title: 'Retrieved passages (${answer.sources.length})',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final s in answer.sources)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text('[${s.index}] ${s.fileName}, '
                                  '${s.pageLabel}'),
                              subtitle: Text(s.text,
                                  maxLines: 3, overflow: TextOverflow.ellipsis),
                              onTap: () => _showSource(context, s),
                            ),
                        ],
                      ),
                    ),
                  if (answer != null) ...[
                    const SizedBox(height: 6),
                    Text(_metricsLine(answer.metrics.ttftMs,
                            answer.metrics.tokensPerSecond,
                            answer.metrics.retrievalMs,
                            answer.stopped),
                        style: theme.textTheme.labelSmall
                            ?.copyWith(color: theme.colorScheme.outline)),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _metricsLine(
      double? ttft, double? tps, double retrieval, bool stopped) {
    final parts = <String>[
      'retrieval ${formatMs(retrieval)}',
      if (ttft != null) 'first token ${formatMs(ttft)}',
      if (tps != null) formatRate(tps, 'tok/s'),
      if (stopped) 'stopped',
    ];
    return parts.join(' - ');
  }

  void _showSource(BuildContext context, SourceRef s) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Text('[${s.index}] ${s.docTitle}',
                style: Theme.of(context).textTheme.titleMedium),
            Text('${s.fileName}, ${s.pageLabel}',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            SelectableText(s.text),
          ],
        ),
      ),
    );
  }
}

/// "On-device" / "Left device -> host" / "Abstained" + confidence.
class _RouteBadge extends StatelessWidget {
  const _RouteBadge({required this.turn});

  final ChatTurn turn;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final decision = turn.decision;
    if (decision == null) {
      return Text('Searching your documents...',
          style: Theme.of(context).textTheme.labelMedium);
    }
    final (IconData icon, String label, Color color) = switch (decision.route) {
      AnswerRoute.onDevice => (
          Icons.lock_outline,
          'On-device',
          scheme.secondaryContainer,
        ),
      AnswerRoute.cloud => (
          Icons.cloud_upload_outlined,
          'Left device -> ${turn.cloudHost ?? 'cloud'}',
          scheme.errorContainer,
        ),
      AnswerRoute.abstain => (
          Icons.block,
          'No answer in your documents',
          scheme.surfaceContainerHighest,
        ),
    };
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Chip(
          visualDensity: VisualDensity.compact,
          avatar: Icon(icon, size: 16),
          label: Text(label),
          backgroundColor: color,
        ),
        Tooltip(
          message: decision.reason,
          child: Text(
            'confidence ${formatPercent(decision.confidence)}',
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ),
      ],
    );
  }
}

class _Collapsible extends StatelessWidget {
  const _Collapsible({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        title: Text(title, style: Theme.of(context).textTheme.labelLarge),
        children: [child],
      ),
    );
  }
}
