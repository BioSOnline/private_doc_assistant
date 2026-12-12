import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:private_doc_assistant/src/app/app_controller.dart';
import 'package:private_doc_assistant/src/core/metrics/query_metrics.dart';
import 'package:private_doc_assistant/src/ui/format.dart';

class MetricsScreen extends StatefulWidget {
  const MetricsScreen({super.key, required this.app});

  final AppController app;

  @override
  State<MetricsScreen> createState() => _MetricsScreenState();
}

class _MetricsScreenState extends State<MetricsScreen> {
  MetricsSummary? _summary;
  List<QueryMetrics> _recent = const [];
  int _vectorCount = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MetricsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _load(); // Parent rebuilds on tab switches: refresh then.
  }

  Future<void> _load() async {
    final summary = await widget.app.metricsSummary();
    final recent = await widget.app.recentMetrics(limit: 30);
    final vectors = await widget.app.vectorStore.count();
    if (!mounted) {
      return;
    }
    setState(() {
      _summary = summary;
      _recent = recent;
      _vectorCount = vectors;
    });
  }

  String _markdownRow(MetricsSummary s) {
    final app = widget.app;
    return '| <device> | ${app.settings.llmSpec.displayName} '
        '| ${app.settings.gpuOffload ? 'GPU' : 'CPU'} '
        '| ${formatRate(s.tokensPerSecond.median, 'tok/s')} '
        '| ${formatMs(s.ttftMs.median)} '
        '| ${formatBytes(s.maxQueryPeakRssBytes)} '
        '| ${formatMs(s.retrievalMs.median)} '
        '| ${formatPercent(s.fullyOnDeviceShare)} (${s.totalQueries}) |';
  }

  Future<void> _copy(MetricsSummary s) async {
    await Clipboard.setData(ClipboardData(text: _markdownRow(s)));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Results row copied as Markdown')),
    );
  }

  Future<void> _reset() async {
    await widget.app.clearMetrics();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    if (s == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final memory = widget.app.memory;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _MetricCard(
            title: 'Answered fully on-device',
            value: s.totalQueries == 0
                ? '-'
                : formatPercent(s.fullyOnDeviceShare),
            detail: '${s.onDeviceQueries} local answers, '
                '${s.abstainedQueries} local "I don\'t know", '
                '${s.cloudQueries} sent to cloud '
                '(${s.totalQueries} queries)',
          ),
          _MetricCard(
            title: 'Decode speed (on-device)',
            value: formatRate(s.tokensPerSecond.median, 'tok/s'),
            detail: 'median; p90 ${formatRate(s.tokensPerSecond.p90, 'tok/s')}'
                ' over ${s.tokensPerSecond.n} answers',
          ),
          _MetricCard(
            title: 'Time to first token',
            value: formatMs(s.ttftMs.median),
            detail: 'median; p90 ${formatMs(s.ttftMs.p90)}. Includes prompt '
                'prefill at ${formatRate(s.prefillTokensPerSecond.median, 'tok/s')}',
          ),
          _MetricCard(
            title: 'Peak RAM during an answer',
            value: formatBytes(s.maxQueryPeakRssBytes),
            detail: 'max sampled RSS; process peak ${formatBytes(memory.maxRss())}, '
                'now ${formatBytes(memory.currentRss())}',
          ),
          _MetricCard(
            title: 'Retrieval latency',
            value: formatMs(s.retrievalMs.median),
            detail: 'median; p90 ${formatMs(s.retrievalMs.p90)}. '
                '$_vectorCount vectors, ${widget.app.vectorStore.backendName}',
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => _copy(s),
                icon: const Icon(Icons.copy),
                label: const Text('Copy results row'),
              ),
              TextButton.icon(
                onPressed: _reset,
                icon: const Icon(Icons.restart_alt),
                label: const Text('Reset'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Recent queries', style: Theme.of(context).textTheme.titleSmall),
          for (final m in _recent)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(m.route.keptOnDevice
                  ? Icons.lock_outline
                  : Icons.cloud_upload_outlined),
              title: Text('${m.route.label} - ${m.mode.label}'),
              subtitle: Text([
                'retrieval ${formatMs(m.retrievalMs)}',
                if (m.ttftMs != null) 'TTFT ${formatMs(m.ttftMs)}',
                if (m.tokensPerSecond != null)
                  formatRate(m.tokensPerSecond, 'tok/s'),
                if (m.peakRssBytes != null) 'RSS ${formatBytes(m.peakRssBytes)}',
              ].join(' - ')),
            ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.title,
    required this.value,
    required this.detail,
  });

  final String title;
  final String value;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(value, style: theme.textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(detail, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
