import 'dart:typed_data';

import 'package:llamadart/llamadart.dart'
    show
        GenerationParams,
        LlamaChatMessage,
        LlamaChatRole,
        LlamaEngine,
        LlamaModel,
        ModelParams,
        ModelSource;
import 'package:private_doc_assistant/src/core/ports.dart';
import 'package:private_doc_assistant/src/core/retrieval/vector_math.dart';

/// On-device chat model through llama.cpp (package:llamadart).
///
/// This is the only file that knows about llamadart's chat API; swapping in
/// another runtime (e.g. LiteRT-LM via flutter_edge_ai) means writing one
/// more [LlmEngine] next to it.
class LlamaDartLlm implements LlmEngine {
  LlamaDartLlm({
    required this.modelPath,
    required this.name,
    this.contextSize = 4096,
    this.useGpu = false,
  });

  final String modelPath;

  @override
  final String name;
  final int contextSize;
  final bool useGpu;

  LlamaEngine? _engine;
  Future<void>? _loading;

  @override
  bool get isRemote => false;

  @override
  bool get isLoaded => _engine != null;

  @override
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      _engine = await LlamaEngine.load(
        LlamaModel(ModelSource.path(modelPath)),
        params: ModelParams(
          contextSize: contextSize,
          // 99 = "all layers" for a 1B model; 0 keeps everything on CPU.
          gpuLayers: useGpu ? 99 : 0,
        ),
      );
    } catch (_) {
      _loading = null; // Allow a retry after e.g. freeing memory.
      rethrow;
    }
  }

  LlamaEngine get _ready {
    final engine = _engine;
    if (engine == null) {
      throw StateError('Model not loaded. Call load() first.');
    }
    return engine;
  }

  @override
  Stream<String> generate(
    String prompt, {
    GenerationOptions options = const GenerationOptions(),
  }) async* {
    final stream = _ready.create(
      [LlamaChatMessage.fromText(role: LlamaChatRole.user, text: prompt)],
      params: GenerationParams(
        maxTokens: options.maxTokens,
        temp: options.temperature,
        topK: options.topK,
        topP: options.topP,
        penalty: options.repeatPenalty,
      ),
      enableThinking: false,
    );
    await for (final chunk in stream) {
      for (final choice in chunk.choices) {
        final text = choice.delta.content;
        if (text != null && text.isNotEmpty) {
          yield text;
        }
      }
    }
  }

  @override
  Future<int> countTokens(String text) => _ready.getTokenCount(text);

  @override
  Future<void> cancel() async {
    _engine?.cancelGeneration();
  }

  @override
  Future<void> dispose() async {
    final engine = _engine;
    _engine = null;
    _loading = null;
    await engine?.dispose();
  }
}

/// Sentence embeddings through llama.cpp with a GGUF embedding model
/// (BGE-small by default: 384-d, mean-pooled, 512-token window).
class LlamaDartEmbedder implements Embedder {
  LlamaDartEmbedder({
    required this.modelPath,
    required this.modelId,
    this.dimension = 384,
    this.queryPrefix =
        'Represent this sentence for searching relevant passages: ',
  });

  final String modelPath;

  @override
  final String modelId;

  @override
  final int dimension;

  /// BGE v1.5 recommends this instruction on queries (not on passages).
  final String queryPrefix;

  LlamaEngine? _engine;
  Future<void>? _loading;

  bool get isLoaded => _engine != null;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      _engine = await LlamaEngine.load(
        LlamaModel(ModelSource.path(modelPath)),
        params: const ModelParams(
          contextSize: 512,
          batchSize: 512,
          microBatchSize: 512,
          gpuLayers: 0,
        ),
      );
    } catch (_) {
      _loading = null;
      rethrow;
    }
  }

  Future<LlamaEngine> _ready() async {
    await load();
    return _engine!;
  }

  @override
  Future<List<Float32List>> embedDocuments(List<String> texts) async {
    if (texts.isEmpty) {
      return const [];
    }
    final engine = await _ready();
    final vectors = await engine.embedBatch(texts);
    return [for (final v in vectors) l2Normalize(v)];
  }

  @override
  Future<Float32List> embedQuery(String text) async {
    final engine = await _ready();
    return l2Normalize(await engine.embed('$queryPrefix$text'));
  }

  Future<void> dispose() async {
    final engine = _engine;
    _engine = null;
    _loading = null;
    await engine?.dispose();
  }
}
