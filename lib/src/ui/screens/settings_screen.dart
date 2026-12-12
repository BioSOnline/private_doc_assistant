import 'package:material_ui/material_ui.dart';
import 'package:private_doc_assistant/src/app/app_controller.dart';
import 'package:private_doc_assistant/src/core/retrieval/retriever.dart';
import 'package:private_doc_assistant/src/core/settings/app_settings.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.app});

  final AppController app;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _baseUrl =
      TextEditingController(text: widget.app.settings.cloudBaseUrl);
  late final TextEditingController _model =
      TextEditingController(text: widget.app.settings.cloudModel);
  final TextEditingController _apiKey = TextEditingController();

  AppController get app => widget.app;

  @override
  void dispose() {
    _baseUrl.dispose();
    _model.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  Future<void> _update(AppSettings next) => app.updateSettings(next);

  Future<void> _saveCloud() async {
    await _update(app.settings.copyWith(
      cloudBaseUrl: _baseUrl.text.trim(),
      cloudModel: _model.text.trim(),
    ));
    if (_apiKey.text.trim().isNotEmpty) {
      await app.saveApiKey(_apiKey.text);
      _apiKey.clear();
    }
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Cloud settings saved')),
    );
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear library?'),
        content: const Text('All imported documents and their indexes are '
            'deleted from this device. Downloaded models are kept.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (ok ?? false) {
      await app.clearLibrary();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          final s = app.settings;
          final theme = Theme.of(context);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Retrieval', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              SegmentedButton<RetrievalMode>(
                segments: [
                  for (final m in RetrievalMode.values)
                    ButtonSegment(value: m, label: Text(m.label)),
                ],
                selected: {s.retrievalMode},
                onSelectionChanged: (sel) =>
                    _update(s.copyWith(retrievalMode: sel.first)),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Passages per answer: ${s.topK}'),
                subtitle: Slider(
                  value: s.topK.toDouble(),
                  min: 1,
                  max: 10,
                  divisions: 9,
                  label: '${s.topK}',
                  onChanged: (v) => _update(s.copyWith(topK: v.round())),
                ),
              ),
              const Divider(),
              Text('On-device model', style: theme.textTheme.titleSmall),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('GPU offload'),
                subtitle: const Text('Metal on iOS; Vulkan on supported '
                    'Android GPUs. Compare tok/s with it on and off.'),
                value: s.gpuOffload,
                onChanged: (v) => _update(s.copyWith(gpuOffload: v)),
              ),
              const Divider(),
              Text('Cloud fallback', style: theme.textTheme.titleSmall),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow cloud fallback'),
                subtitle: const Text('Off by default. When on, a question '
                    'and its retrieved passages are sent to your endpoint '
                    'only if retrieval confidence is low or you tap the '
                    'cloud button. Such answers are marked "Left device".'),
                value: s.cloudEnabled,
                onChanged: (v) => _update(s.copyWith(cloudEnabled: v)),
              ),
              if (s.cloudEnabled) ...[
                TextField(
                  controller: _baseUrl,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'OpenAI-compatible base URL',
                    helperText: 'e.g. https://api.openai.com/v1',
                  ),
                ),
                TextField(
                  controller: _model,
                  decoration: const InputDecoration(
                    labelText: 'Model name',
                    helperText: 'As your provider names it',
                  ),
                ),
                TextField(
                  controller: _apiKey,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: app.hasApiKey
                        ? 'API key (saved - type to replace)'
                        : 'API key',
                    helperText: 'Stored in the Keychain / Android Keystore',
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: _saveCloud,
                      child: const Text('Save'),
                    ),
                    if (app.hasApiKey)
                      TextButton(
                        onPressed: () => app.saveApiKey(null),
                        child: const Text('Remove key'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  app.cloudConfigured
                      ? 'Cloud fallback is ready.'
                      : 'Needs a model name and an API key.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
              const Divider(),
              Text('Router thresholds', style: theme.textTheme.titleSmall),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Say "I don\'t know" below confidence '
                    '${s.abstainBelow.toStringAsFixed(2)}'),
                subtitle: Slider(
                  value: s.abstainBelow.clamp(0.0, 0.6),
                  max: 0.6,
                  divisions: 12,
                  onChanged: (v) => _update(s.copyWith(
                      abstainBelow: v,
                      cloudBelow: v > s.cloudBelow ? v : s.cloudBelow)),
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Use cloud (if enabled) below confidence '
                    '${s.cloudBelow.toStringAsFixed(2)}'),
                subtitle: Slider(
                  value: s.cloudBelow.clamp(0.0, 0.9),
                  max: 0.9,
                  divisions: 18,
                  onChanged: (v) => _update(s.copyWith(
                      cloudBelow: v,
                      abstainBelow: v < s.abstainBelow ? v : s.abstainBelow)),
                ),
              ),
              const Divider(),
              Text('Data', style: theme.textTheme.titleSmall),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.storage_outlined),
                title: const Text('Vector search backend'),
                subtitle: Text(app.vectorStore.backendName),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.delete_sweep_outlined),
                title: const Text('Clear library'),
                onTap: _confirmClear,
              ),
            ],
          );
        },
      ),
    );
  }
}
