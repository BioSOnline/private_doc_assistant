import 'package:file_picker/file_picker.dart'
    show FilePicker, FileType, PlatformFile;
import 'package:material_ui/material_ui.dart';
import 'package:private_doc_assistant/src/app/app_controller.dart';
import 'package:private_doc_assistant/src/core/models.dart';
import 'package:private_doc_assistant/src/infra/extract/text_extractors.dart';

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({
    super.key,
    required this.app,
    required this.onOpenModels,
  });

  final AppController app;
  final VoidCallback onOpenModels;

  Future<void> _pickAndImport() async {
    List<PlatformFile> files;
    try {
      files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: CompositeTextExtractor.supportedExtensions,
      );
    } catch (_) {
      // Some Android versions have no MIME type for ".md"; fall back to
      // "any file" and filter below.
      files = await FilePicker.pickFiles();
    }
    for (final file in files) {
      await app.importStream(file.name, file.readAsByteStream());
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final job = app.importJob;
        final canImport = app.embedderReady && job == null;
        final theme = Theme.of(context);
        return Scaffold(
          floatingActionButton: FloatingActionButton.extended(
            onPressed: canImport ? _pickAndImport : null,
            icon: const Icon(Icons.upload_file),
            label: const Text('Import'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              if (!app.embedderReady)
                _NoticeCard(
                  icon: Icons.download_outlined,
                  text: 'Download the embedding model '
                      '(about 37 MB) to import and search documents.',
                  action: 'Models',
                  onAction: onOpenModels,
                )
              else if (!app.llmReady)
                _NoticeCard(
                  icon: Icons.info_outline,
                  text: 'The language model is not downloaded yet. You can '
                      'import documents and run the retrieval eval now; '
                      'answers need the model.',
                  action: 'Models',
                  onAction: onOpenModels,
                ),
              if (job != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(job.fileName, style: theme.textTheme.titleSmall),
                        const SizedBox(height: 4),
                        Text(job.label, style: theme.textTheme.bodySmall),
                        const SizedBox(height: 8),
                        LinearProgressIndicator(value: job.fraction),
                      ],
                    ),
                  ),
                ),
              if (app.lastImportMessage != null && job == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(app.lastImportMessage!,
                      style: theme.textTheme.bodySmall),
                ),
              if (app.documents.isEmpty && job == null)
                _EmptyLibrary(
                  enabled: canImport,
                  onImport: _pickAndImport,
                  onSample: app.importSampleCorpus,
                ),
              for (final doc in app.documents)
                _DocumentTile(
                  doc: doc,
                  onDelete: () => _confirmDelete(context, doc),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmDelete(BuildContext context, DocumentRecord doc) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove document?'),
        content: Text('"${doc.title}" and its index will be deleted from '
            'this device.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await app.deleteDocument(doc.id);
    }
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({
    required this.icon,
    required this.text,
    required this.action,
    required this.onAction,
  });

  final IconData icon;
  final String text;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Icon(icon),
        title: Text(text),
        trailing: TextButton(onPressed: onAction, child: Text(action)),
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({
    required this.enabled,
    required this.onImport,
    required this.onSample,
  });

  final bool enabled;
  final VoidCallback onImport;
  final VoidCallback onSample;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          Icon(Icons.description_outlined,
              size: 48, color: theme.colorScheme.outline),
          const SizedBox(height: 12),
          Text('No documents yet', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Import PDFs, .txt or .md notes. Text is extracted, chunked and '
            'indexed on this device.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: enabled ? onImport : null,
                icon: const Icon(Icons.upload_file),
                label: const Text('Import files'),
              ),
              OutlinedButton.icon(
                onPressed: enabled ? onSample : null,
                icon: const Icon(Icons.science_outlined),
                label: const Text('Load sample corpus'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DocumentTile extends StatelessWidget {
  const _DocumentTile({required this.doc, required this.onDelete});

  final DocumentRecord doc;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final icon = switch (doc.type) {
      SourceType.pdf => Icons.picture_as_pdf_outlined,
      SourceType.markdown => Icons.notes,
      SourceType.text => Icons.article_outlined,
    };
    final pages = doc.pageCount == 1 ? '1 page' : '${doc.pageCount} pages';
    return Card(
      child: ListTile(
        leading: Icon(icon),
        title: Text(doc.title),
        subtitle: Text('${doc.fileName}\n$pages - ${doc.chunkCount} chunks'),
        isThreeLine: true,
        trailing: IconButton(
          tooltip: 'Remove',
          icon: const Icon(Icons.delete_outline),
          onPressed: onDelete,
        ),
      ),
    );
  }
}
