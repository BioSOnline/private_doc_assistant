import 'package:material_ui/material_ui.dart';
import 'package:private_doc_assistant/src/app/app_controller.dart';
import 'package:private_doc_assistant/src/core/download/model_catalog.dart';
import 'package:private_doc_assistant/src/core/download/model_downloader.dart';
import 'package:private_doc_assistant/src/ui/format.dart';

class ModelsScreen extends StatelessWidget {
  const ModelsScreen({super.key, required this.app});

  final AppController app;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('On-device models')),
      body: ListenableBuilder(
        listenable: app,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const _SectionHeader('Embedding model - needed to import and search'),
            for (final spec in ModelCatalog.embedders)
              _ModelCard(app: app, spec: spec, selected: true),
            const SizedBox(height: 16),
            const _SectionHeader('Language model - writes the answers'),
            for (final spec in ModelCatalog.llms)
              _ModelCard(
                app: app,
                spec: spec,
                selected: spec.id == app.settings.llmModelId,
              ),
            const SizedBox(height: 16),
            Text(
              'Models are downloaded once over HTTPS from Hugging Face, '
              'checked against a pinned SHA-256 and kept in private app '
              'storage. Downloads resume after interruptions. Nothing is '
              'bundled in the app.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text, style: Theme.of(context).textTheme.titleSmall),
    );
  }
}

class _ModelCard extends StatelessWidget {
  const _ModelCard({
    required this.app,
    required this.spec,
    required this.selected,
  });

  final AppController app;
  final ModelSpec spec;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final installed = app.isInstalled(spec);
    final state = app.downloadState(spec);
    final progress = state.progress;
    final isLlm = spec.role == ModelRole.llm;

    final status = <Widget>[];
    if (state.running) {
      final verifying = progress?.phase == DownloadPhase.verifying;
      status
        ..add(LinearProgressIndicator(
            value: verifying ? null : progress?.fraction))
        ..add(const SizedBox(height: 4))
        ..add(Text(
          verifying
              ? 'Verifying SHA-256...'
              : '${formatBytes(progress?.received)} of '
                  '${formatBytes(spec.sizeBytes)}'
                  ' - ${formatBytes(progress?.bytesPerSecond)}/s',
          style: theme.textTheme.bodySmall,
        ));
    } else if (!installed && state.partialBytes > 0) {
      status.add(Text(
        'Paused at ${formatBytes(state.partialBytes)} of '
        '${formatBytes(spec.sizeBytes)}',
        style: theme.textTheme.bodySmall,
      ));
    }
    final error = state.error;
    if (error != null && !state.running) {
      status.add(Text(error,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.error)));
    }

    final actions = <Widget>[];
    if (installed) {
      if (isLlm && !selected) {
        actions.add(FilledButton.tonal(
          onPressed: () => app.updateSettings(
              app.settings.copyWith(llmModelId: spec.id)),
          child: const Text('Use this model'),
        ));
      }
      actions.add(TextButton(
        onPressed: () => _confirmDelete(context),
        child: const Text('Delete'),
      ));
    } else if (state.running) {
      actions.add(TextButton(
        onPressed: () => app.pauseDownload(spec),
        child: const Text('Pause'),
      ));
    } else {
      actions.add(FilledButton(
        onPressed: () => app.download(spec),
        child: Text(state.partialBytes > 0 ? 'Resume' : 'Download'),
      ));
    }
    if (isLlm && !installed && !selected) {
      actions.add(TextButton(
        onPressed: () => app.updateSettings(
            app.settings.copyWith(llmModelId: spec.id)),
        child: const Text('Select'),
      ));
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(spec.displayName,
                      style: theme.textTheme.titleMedium),
                ),
                if (installed)
                  Icon(Icons.check_circle, color: theme.colorScheme.primary)
                else if (isLlm && selected)
                  const Icon(Icons.radio_button_checked),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${formatBytes(spec.sizeBytes)} - ${spec.license}'
              '${isLlm && selected ? ' - selected' : ''}\n${spec.notes}',
              style: theme.textTheme.bodySmall,
            ),
            if (status.isNotEmpty) ...[
              const SizedBox(height: 8),
              ...status,
            ],
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: actions),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete model?'),
        content: Text(
          '${spec.displayName} (${formatBytes(spec.sizeBytes)}) will be '
          'removed from this device. You can download it again later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok ?? false) {
      await app.deleteModel(spec);
    }
  }
}
