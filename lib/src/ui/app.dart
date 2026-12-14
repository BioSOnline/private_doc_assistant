import 'package:material_ui/material_ui.dart';
import 'package:private_doc_assistant/src/app/app_controller.dart';
import 'package:private_doc_assistant/src/app/chat_controller.dart';
import 'package:private_doc_assistant/src/ui/screens/ask_screen.dart';
import 'package:private_doc_assistant/src/ui/screens/eval_screen.dart';
import 'package:private_doc_assistant/src/ui/screens/library_screen.dart';
import 'package:private_doc_assistant/src/ui/screens/metrics_screen.dart';
import 'package:private_doc_assistant/src/ui/screens/models_screen.dart';
import 'package:private_doc_assistant/src/ui/screens/settings_screen.dart';

ThemeData _theme(Brightness brightness) => ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF00796B),
        brightness: brightness,
      ),
    );

class DocAssistantApp extends StatefulWidget {
  const DocAssistantApp({super.key, required this.controller});

  final AppController controller;

  @override
  State<DocAssistantApp> createState() => _DocAssistantAppState();
}

class _DocAssistantAppState extends State<DocAssistantApp> {
  late final ChatController _chat = ChatController(widget.controller);

  @override
  void dispose() {
    _chat.dispose();
    widget.controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Private Doc Assistant',
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: HomeShell(app: widget.controller, chat: _chat),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.app, required this.chat});

  final AppController app;
  final ChatController chat;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const List<String> _titles = ['Library', 'Ask', 'Metrics', 'Eval'];

  void _open(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final pages = <Widget>[
      LibraryScreen(app: app, onOpenModels: () => _open(ModelsScreen(app: app))),
      AskScreen(app: app, chat: widget.chat),
      MetricsScreen(app: app),
      EvalScreen(app: app),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_index]),
        actions: [
          if (_index == 1)
            ListenableBuilder(
              listenable: widget.chat,
              builder: (context, _) => widget.chat.turns.isEmpty
                  ? const SizedBox.shrink()
                  : IconButton(
                      tooltip: 'Clear chat',
                      icon: const Icon(Icons.delete_sweep_outlined),
                      onPressed: widget.chat.busy ? null : widget.chat.clear,
                    ),
            ),
          ListenableBuilder(
            listenable: app,
            builder: (context, _) => _PrivacyChip(
              cloudOn: app.settings.cloudEnabled && app.cloudConfigured,
            ),
          ),
          IconButton(
            tooltip: 'Models',
            icon: const Icon(Icons.memory),
            onPressed: () => _open(ModelsScreen(app: app)),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => _open(SettingsScreen(app: app)),
          ),
        ],
      ),
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.folder_outlined), label: 'Library'),
          NavigationDestination(
              icon: Icon(Icons.question_answer_outlined), label: 'Ask'),
          NavigationDestination(
              icon: Icon(Icons.speed_outlined), label: 'Metrics'),
          NavigationDestination(icon: Icon(Icons.rule), label: 'Eval'),
        ],
      ),
    );
  }
}

/// App-bar indicator: green "On-device" or amber "Cloud fallback on".
class _PrivacyChip extends StatelessWidget {
  const _PrivacyChip({required this.cloudOn});

  final bool cloudOn;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Tooltip(
        message: cloudOn
            ? 'Low-confidence questions may be sent to your cloud model'
            : 'Nothing leaves this device',
        child: Chip(
          visualDensity: VisualDensity.compact,
          avatar: Icon(
            cloudOn ? Icons.cloud_outlined : Icons.lock_outline,
            size: 16,
          ),
          label: Text(cloudOn ? 'Cloud fallback' : 'On-device'),
          backgroundColor:
              cloudOn ? scheme.tertiaryContainer : scheme.secondaryContainer,
        ),
      ),
    );
  }
}

class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key, required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('The app could not start:\n\n$error'),
          ),
        ),
      ),
    );
  }
}
