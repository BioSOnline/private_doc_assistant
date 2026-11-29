import 'package:private_doc_assistant/src/core/download/model_catalog.dart';
import 'package:private_doc_assistant/src/core/rag/routing.dart';
import 'package:private_doc_assistant/src/core/retrieval/retriever.dart';

/// User settings. Persisted as a string map (SQLite `settings` table);
/// the cloud API key is NOT part of this and lives in the OS keystore.
class AppSettings {
  const AppSettings({
    this.llmModelId = 'gemma-3-1b-it-q4_k_m',
    this.gpuOffload = false,
    this.retrievalMode = RetrievalMode.hybrid,
    this.topK = 5,
    this.cloudEnabled = false,
    this.cloudBaseUrl = 'https://api.openai.com/v1',
    this.cloudModel = '',
    this.abstainBelow = 0.20,
    this.cloudBelow = 0.45,
  });

  final String llmModelId;

  /// Offload layers to the GPU (Metal on iOS, Vulkan where available on
  /// Android). Off by default: CPU is the most predictable on Android.
  final bool gpuOffload;
  final RetrievalMode retrievalMode;
  final int topK;

  /// Cloud fallback is opt-in and off by default.
  final bool cloudEnabled;

  /// Any OpenAI-compatible endpoint (OpenAI, OpenRouter, Groq, a local
  /// server, ...). `/chat/completions` is appended.
  final String cloudBaseUrl;
  final String cloudModel;
  final double abstainBelow;
  final double cloudBelow;

  ModelSpec get llmSpec => ModelCatalog.llmById(llmModelId);

  RoutingPolicy get routingPolicy =>
      RoutingPolicy(abstainBelow: abstainBelow, cloudBelow: cloudBelow);

  AppSettings copyWith({
    String? llmModelId,
    bool? gpuOffload,
    RetrievalMode? retrievalMode,
    int? topK,
    bool? cloudEnabled,
    String? cloudBaseUrl,
    String? cloudModel,
    double? abstainBelow,
    double? cloudBelow,
  }) =>
      AppSettings(
        llmModelId: llmModelId ?? this.llmModelId,
        gpuOffload: gpuOffload ?? this.gpuOffload,
        retrievalMode: retrievalMode ?? this.retrievalMode,
        topK: topK ?? this.topK,
        cloudEnabled: cloudEnabled ?? this.cloudEnabled,
        cloudBaseUrl: cloudBaseUrl ?? this.cloudBaseUrl,
        cloudModel: cloudModel ?? this.cloudModel,
        abstainBelow: abstainBelow ?? this.abstainBelow,
        cloudBelow: cloudBelow ?? this.cloudBelow,
      );

  Map<String, String> toMap() => {
        'llmModelId': llmModelId,
        'gpuOffload': '$gpuOffload',
        'retrievalMode': retrievalMode.name,
        'topK': '$topK',
        'cloudEnabled': '$cloudEnabled',
        'cloudBaseUrl': cloudBaseUrl,
        'cloudModel': cloudModel,
        'abstainBelow': '$abstainBelow',
        'cloudBelow': '$cloudBelow',
      };

  /// Unknown or malformed values fall back to defaults.
  static AppSettings fromMap(Map<String, String> map) {
    const d = AppSettings();
    bool b(String key, bool fallback) =>
        map[key] == null ? fallback : map[key] == 'true';
    double f(String key, double fallback) =>
        double.tryParse(map[key] ?? '') ?? fallback;
    final topK = int.tryParse(map['topK'] ?? '') ?? d.topK;
    return AppSettings(
      llmModelId: map['llmModelId'] ?? d.llmModelId,
      gpuOffload: b('gpuOffload', d.gpuOffload),
      retrievalMode: RetrievalMode.byName(map['retrievalMode']),
      topK: topK.clamp(1, 10),
      cloudEnabled: b('cloudEnabled', d.cloudEnabled),
      cloudBaseUrl: map['cloudBaseUrl'] ?? d.cloudBaseUrl,
      cloudModel: map['cloudModel'] ?? d.cloudModel,
      abstainBelow: f('abstainBelow', d.abstainBelow).clamp(0.0, 1.0),
      cloudBelow: f('cloudBelow', d.cloudBelow).clamp(0.0, 1.0),
    );
  }
}

abstract interface class SettingsRepository {
  Future<Map<String, String>> loadAll();

  Future<void> saveAll(Map<String, String> values);
}

/// Where the cloud API key lives (Keychain / Android Keystore in the app).
abstract interface class SecretStore {
  Future<String?> readApiKey();

  Future<void> writeApiKey(String? value);
}
