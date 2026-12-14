import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:private_doc_assistant/src/core/download/model_catalog.dart';
import 'package:private_doc_assistant/src/core/download/model_downloader.dart';
import 'package:private_doc_assistant/src/core/eval/eval_runner.dart';
import 'package:private_doc_assistant/src/core/eval/eval_set.dart';
import 'package:private_doc_assistant/src/core/ingest/ingestion_service.dart';
import 'package:private_doc_assistant/src/core/metrics/query_metrics.dart';
import 'package:private_doc_assistant/src/core/models.dart';
import 'package:private_doc_assistant/src/core/ports.dart';
import 'package:private_doc_assistant/src/core/rag/ask_service.dart';
import 'package:private_doc_assistant/src/core/retrieval/retriever.dart';
import 'package:private_doc_assistant/src/core/settings/app_settings.dart';
import 'package:private_doc_assistant/src/infra/cloud/openai_compatible_client.dart';
import 'package:private_doc_assistant/src/infra/extract/text_extractors.dart';
import 'package:private_doc_assistant/src/infra/llm/llamadart_adapters.dart';
import 'package:private_doc_assistant/src/infra/storage/sqlite_storage.dart';
import 'package:private_doc_assistant/src/infra/system/system_adapters.dart';

/// State of one model download, for the setup screen.
class DownloadState {
  const DownloadState({
    this.progress,
    this.error,
    this.running = false,
    this.partialBytes = 0,
  });

  final DownloadProgress? progress;
  final String? error;
  final bool running;
  final int partialBytes;
}

/// State of the current import, for the library screen.
class ImportJob {
  const ImportJob(this.fileName, this.label, this.fraction);

  final String fileName;
  final String label;
  final double? fraction;
}

/// Files bundled in assets/sample_corpus (fictional; safe to ship).
const List<String> kSampleCorpus = [
  'orion-handbook.pdf',
  'thermia-x200-manual.pdf',
  'project-atlas-notes.md',
  'sourdough-log.txt',
];

/// Composition root and app-wide state.
///
/// Builds the real adapters (llama.cpp, SQLite, PDFium, HTTP) and wires them
/// into the core services. Screens listen to it with ListenableBuilder.
class AppController extends ChangeNotifier {
  AppController._({
    required this.database,
    required this.documentStore,
    required this.vectorStore,
    required this.keywordIndex,
    required this.settingsRepository,
    required this.metricsRepository,
    required this.secretStore,
    required this.downloader,
    required this.extractor,
    required this.memory,
    required this.workDir,
    required AppSettings settings,
    required bool hasApiKey,
  })  : _settings = settings,
        _hasApiKey = hasApiKey {
    embedder = LlamaDartEmbedder(
      modelPath: downloader.pathFor(ModelCatalog.bgeSmall),
      modelId: ModelCatalog.bgeSmall.id,
    );
    retriever = HybridRetriever(
      embedder: embedder,
      vectorStore: vectorStore,
      keywordIndex: keywordIndex,
      documents: documentStore,
    );
    ingestion = IngestionService(
      documents: documentStore,
      embedder: embedder,
      vectorStore: vectorStore,
      keywordIndex: keywordIndex,
    );
    _rebuildLlm();
  }

  static Future<AppController> create() async {
    final support = await getApplicationSupportDirectory();
    final workDir = Directory('${support.path}/imports');
    await workDir.create(recursive: true);
    final database = AppDatabase.open('${support.path}/library.db');
    final VectorStore vectorStore = database.vecAvailable
        ? SqliteVecVectorStore(database, dimension: 384)
        : SqliteBlobVectorStore(database);
    // iOS backs up Application Support to iCloud; re-downloadable models
    // belong in Caches (Apple's storage guidelines). Android excludes the
    // whole app from backup via allowBackup="false".
    final modelsBase =
        Platform.isIOS ? await getApplicationCacheDirectory() : support;
    final settingsRepository = SqliteSettingsRepository(database);
    const secretStore = SecureSecretStore();
    final settings = AppSettings.fromMap(await settingsRepository.loadAll());
    String? apiKey;
    try {
      apiKey = await secretStore.readApiKey();
    } catch (_) {
      apiKey = null; // Keystore unavailable: treat as "no key".
    }
    final controller = AppController._(
      database: database,
      documentStore: SqliteDocumentStore(database),
      vectorStore: vectorStore,
      keywordIndex: SqliteFtsKeywordIndex(database),
      settingsRepository: settingsRepository,
      metricsRepository: SqliteMetricsRepository(database),
      secretStore: secretStore,
      downloader: ModelDownloader(
        directory: '${modelsBase.path}/models',
        transport: IoHttpTransport(),
      ),
      extractor: const CompositeTextExtractor(
          [PdfTextExtractor(), PlainTextExtractor()]),
      memory: const ProcessMemoryProbe(),
      workDir: workDir,
      settings: settings,
      hasApiKey: apiKey != null && apiKey.isNotEmpty,
    );
    await controller.refresh();
    return controller;
  }

  final AppDatabase database;
  final DocumentStore documentStore;
  final VectorStore vectorStore;
  final KeywordIndex keywordIndex;
  final SettingsRepository settingsRepository;
  final MetricsRepository metricsRepository;
  final SecretStore secretStore;
  final ModelDownloader downloader;
  final TextExtractor extractor;
  final MemoryProbe memory;
  final Directory workDir;

  late final LlamaDartEmbedder embedder;
  late final HybridRetriever retriever;
  late final IngestionService ingestion;
  late LlamaDartLlm llm;
  late AskService askService;

  AppSettings _settings;
  bool _hasApiKey;
  List<DocumentRecord> _documents = const [];
  final Map<String, bool> _installed = {};
  final Map<String, DownloadState> _downloads = {};
  final Map<String, CancelToken> _cancelTokens = {};
  ImportJob? _importJob;
  String? _lastImportMessage;
  bool _importBusy = false;

  AppSettings get settings => _settings;
  bool get hasApiKey => _hasApiKey;
  List<DocumentRecord> get documents => _documents;
  ImportJob? get importJob => _importJob;
  String? get lastImportMessage => _lastImportMessage;

  bool isInstalled(ModelSpec spec) => _installed[spec.id] ?? false;
  DownloadState downloadState(ModelSpec spec) =>
      _downloads[spec.id] ?? const DownloadState();

  bool get embedderReady => isInstalled(ModelCatalog.bgeSmall);
  bool get llmReady => isInstalled(_settings.llmSpec);

  /// Cloud fallback can run only if enabled, a model is named and a key is
  /// stored.
  bool get cloudConfigured =>
      _hasApiKey && _settings.cloudModel.trim().isNotEmpty;

  Future<void> refresh() async {
    for (final spec in [...ModelCatalog.llms, ...ModelCatalog.embedders]) {
      _installed[spec.id] = await downloader.isInstalled(spec);
      final partial = await downloader.partialBytes(spec);
      final current = _downloads[spec.id];
      if (current == null || !current.running) {
        _downloads[spec.id] = DownloadState(
            partialBytes: partial,
            error: current?.error,
            progress: current?.progress);
      }
    }
    _documents = await documentStore.listDocuments();
    notifyListeners();
  }

  // --- Models ---------------------------------------------------------------

  Future<void> download(ModelSpec spec) async {
    if (downloadState(spec).running) {
      return;
    }
    final token = CancelToken();
    _cancelTokens[spec.id] = token;
    _downloads[spec.id] = const DownloadState(running: true);
    notifyListeners();
    try {
      await for (final p in downloader.download(spec, cancelToken: token)) {
        _downloads[spec.id] = DownloadState(progress: p, running: true);
        notifyListeners();
      }
      _downloads[spec.id] = const DownloadState();
    } on DownloadException catch (e) {
      _downloads[spec.id] = DownloadState(
          error: e.message, partialBytes: await downloader.partialBytes(spec));
    } catch (e) {
      _downloads[spec.id] = DownloadState(
          error: 'Download failed: $e',
          partialBytes: await downloader.partialBytes(spec));
    } finally {
      _cancelTokens.remove(spec.id);
    }
    await refresh();
  }

  void pauseDownload(ModelSpec spec) => _cancelTokens[spec.id]?.cancel();

  Future<void> deleteModel(ModelSpec spec) async {
    if (spec.role == ModelRole.llm && spec.id == _settings.llmModelId) {
      await llm.dispose();
    }
    if (spec.role == ModelRole.embedder) {
      await embedder.dispose();
    }
    await downloader.delete(spec);
    _downloads.remove(spec.id);
    await refresh();
  }

  // --- Settings ---------------------------------------------------------------

  Future<void> updateSettings(AppSettings next) async {
    final llmChanged = next.llmModelId != _settings.llmModelId ||
        next.gpuOffload != _settings.gpuOffload;
    _settings = next;
    await settingsRepository.saveAll(next.toMap());
    if (llmChanged) {
      await llm.dispose();
      _rebuildLlm();
    }
    notifyListeners();
  }

  Future<void> saveApiKey(String? key) async {
    await secretStore.writeApiKey(key);
    _hasApiKey = key != null && key.trim().isNotEmpty;
    notifyListeners();
  }

  /// A fresh cloud client, or null when cloud fallback is off or incomplete.
  Future<OpenAiCompatibleClient?> cloudClient() async {
    if (!_settings.cloudEnabled || !cloudConfigured) {
      return null;
    }
    final key = await secretStore.readApiKey();
    if (key == null || key.isEmpty) {
      return null;
    }
    return OpenAiCompatibleClient(
      baseUrl: _settings.cloudBaseUrl.trim(),
      model: _settings.cloudModel.trim(),
      apiKey: key,
    );
  }

  void _rebuildLlm() {
    final spec = _settings.llmSpec;
    llm = LlamaDartLlm(
      modelPath: downloader.pathFor(spec),
      name: spec.displayName,
      useGpu: _settings.gpuOffload,
    );
    askService = AskService(
      retriever: retriever,
      localLlm: llm,
      metrics: metricsRepository,
      memory: memory,
    );
  }

  // --- Library ---------------------------------------------------------------

  /// Imports one file from a byte stream (e.g. a file-picker result).
  Future<void> importStream(String fileName, Stream<List<int>> bytes) async {
    if (_importBusy) {
      return;
    }
    _importBusy = true;
    try {
      await _runImportStream(fileName, bytes);
    } finally {
      _importBusy = false;
    }
  }

  Future<void> importSampleCorpus() async {
    if (_importBusy) {
      return;
    }
    _importBusy = true;
    var imported = 0;
    var skipped = 0;
    final failed = <String>[];
    var blocked = false;
    try {
      for (final name in kSampleCorpus) {
        try {
          final data = await rootBundle.load('assets/sample_corpus/$name');
          final bytes =
              data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
          final outcome = await _runImportStream(name, Stream.value(bytes));
          switch (outcome) {
            case _ImportOutcome.imported:
              imported++;
            case _ImportOutcome.skipped:
              skipped++;
            case _ImportOutcome.blocked:
              blocked = true;
            case _ImportOutcome.failed:
              failed.add(name);
          }
          if (blocked) {
            break;
          }
        } catch (_) {
          failed.add(name);
        }
      }
      if (!blocked) {
        if (failed.isNotEmpty) {
          _lastImportMessage =
              'Sample corpus: $imported imported, ${failed.length} failed '
              '(${failed.join(', ')}).';
        } else if (imported == 0 && skipped > 0) {
          _lastImportMessage = 'Sample corpus is already in your library.';
        } else {
          final noun = imported == 1 ? 'document' : 'documents';
          _lastImportMessage = 'Imported $imported sample $noun.';
        }
        notifyListeners();
      }
    } finally {
      _importBusy = false;
    }
  }

  Future<_ImportOutcome> _runImportStream(
    String fileName,
    Stream<List<int>> bytes,
  ) async {
    final cleaned = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    final safeName = cleaned.isEmpty ? 'document' : cleaned;
    final copy = File('${workDir.path}/'
        '${DateTime.now().microsecondsSinceEpoch}_$safeName');
    try {
      await bytes.pipe(copy.openWrite());
      return await _importFile(copy.path, safeName);
    } catch (e) {
      _lastImportMessage = 'Could not import $safeName: $e';
      notifyListeners();
      return _ImportOutcome.failed;
    } finally {
      if (await copy.exists()) {
        await copy.delete();
      }
    }
  }

  Future<_ImportOutcome> _importFile(String path, String fileName) async {
    if (!embedderReady) {
      _lastImportMessage = 'Download the embedding model first.';
      notifyListeners();
      return _ImportOutcome.blocked;
    }
    if (!extractor.supports(fileName)) {
      _lastImportMessage = 'Unsupported file: $fileName';
      notifyListeners();
      return _ImportOutcome.failed;
    }
    try {
      _setJob(fileName, 'Hashing', null);
      final sha = await sha256OfFileInIsolate(path);
      _setJob(fileName, 'Extracting text', 0);
      final extracted = await extractor.extract(
        path,
        fileName: fileName,
        onProgress: (done, total) =>
            _setJob(fileName, 'Extracting page $done/$total', done / total),
      );
      var skipped = false;
      await for (final p in ingestion.ingest(extracted, sha256: sha)) {
        switch (p.stage) {
          case IngestStage.checking:
            _setJob(fileName, 'Checking for duplicates', null);
          case IngestStage.chunking:
            _setJob(fileName, 'Chunking', null);
          case IngestStage.embedding:
            _setJob(fileName, 'Embedding ${p.done}/${p.total} chunks',
                p.fraction);
          case IngestStage.indexing:
            _setJob(fileName, 'Indexing keywords', 1);
          case IngestStage.done:
            _setJob(fileName, 'Done', 1);
          case IngestStage.skipped:
            skipped = true;
        }
      }
      _lastImportMessage =
          skipped ? '$fileName is already in your library.' : 'Imported $fileName';
      return skipped ? _ImportOutcome.skipped : _ImportOutcome.imported;
    } catch (e) {
      _lastImportMessage = 'Could not import $fileName: $e';
      return _ImportOutcome.failed;
    } finally {
      _importJob = null;
      _documents = await documentStore.listDocuments();
      notifyListeners();
    }
  }

  void _setJob(String fileName, String label, double? fraction) {
    _importJob = ImportJob(fileName, label, fraction);
    notifyListeners();
  }

  Future<void> deleteDocument(int docId) async {
    await ingestion.delete(docId);
    _documents = await documentStore.listDocuments();
    notifyListeners();
  }

  Future<void> clearLibrary() async {
    database.clearLibrary();
    final store = vectorStore;
    if (store is SqliteBlobVectorStore) {
      store.invalidate();
    }
    _documents = const [];
    notifyListeners();
  }

  // --- Metrics & eval ----------------------------------------------------------

  Future<MetricsSummary> metricsSummary() async =>
      MetricsSummary.from(await metricsRepository.recent());

  Future<List<QueryMetrics>> recentMetrics({int limit = 50}) =>
      metricsRepository.recent(limit: limit);

  Future<void> clearMetrics() async {
    await metricsRepository.clear();
    notifyListeners();
  }

  Future<List<EvalQuestion>> bundledEvalSet() async =>
      parseEvalSet(await rootBundle.loadString('assets/eval/eval_set.json'));

  Future<List<String>> bundledUnanswerable() async => parseQuestionList(
      await rootBundle.loadString('assets/eval/unanswerable.json'));

  Stream<EvalEvent> runEval(
    List<EvalQuestion> questions, {
    List<String> unanswerable = const [],
  }) =>
      EvalRunner(
        retriever: retriever,
        k: 5,
        policy: _settings.routingPolicy,
      ).run(questions, unanswerable: unanswerable);

  @override
  void dispose() {
    unawaited(llm.dispose());
    unawaited(embedder.dispose());
    database.close();
    super.dispose();
  }
}

enum _ImportOutcome { imported, skipped, blocked, failed }
