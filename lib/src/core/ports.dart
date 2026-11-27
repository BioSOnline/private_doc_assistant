/// Interfaces ("ports") between the core logic and platform adapters.
///
/// The core (chunking, retrieval, fusion, routing, prompting, eval) depends
/// only on these. Real implementations live in `lib/src/infra/` (llama.cpp,
/// SQLite, PDFium, HTTP); unit tests use the fakes in `test/fakes/`.
library;

import 'dart:typed_data';

import 'package:private_doc_assistant/src/core/models.dart';

/// Turns text into dense vectors. Implementations must return L2-normalised
/// vectors so that a dot product equals cosine similarity.
abstract interface class Embedder {
  String get modelId;

  /// Vector length.
  int get dimension;

  /// Embeds passages for indexing.
  Future<List<Float32List>> embedDocuments(List<String> texts);

  /// Embeds a search query (may add a model-specific instruction prefix).
  Future<Float32List> embedQuery(String text);
}

class VectorEntry {
  const VectorEntry({
    required this.chunkId,
    required this.docId,
    required this.vector,
  });

  final int chunkId;
  final int docId;
  final Float32List vector;
}

/// Nearest-neighbour search over chunk embeddings.
abstract interface class VectorStore {
  /// Short label shown in the UI, e.g. "sqlite-vec" or "exact scan".
  String get backendName;

  Future<void> upsert(List<VectorEntry> entries);

  /// Top-[k] chunks by cosine similarity; [RankedHit.score] is the cosine.
  Future<List<RankedHit>> search(Float32List query, int k);

  Future<void> deleteDocument(int docId);

  Future<int> count();
}

class KeywordEntry {
  const KeywordEntry({
    required this.chunkId,
    required this.docId,
    required this.text,
  });

  final int chunkId;
  final int docId;
  final String text;
}

/// Lexical (BM25) search over chunk text.
abstract interface class KeywordIndex {
  Future<void> index(List<KeywordEntry> entries);

  /// Top-[k] chunks; higher [RankedHit.score] is better.
  Future<List<RankedHit>> search(String query, int k);

  Future<void> deleteDocument(int docId);
}

/// Stores documents and chunks and hydrates chunk ids into [StoredChunk]s.
abstract interface class DocumentStore {
  Future<DocumentRecord?> findBySha256(String sha256);

  Future<int> insertDocument({
    required String title,
    required String fileName,
    required SourceType type,
    required int pageCount,
    required String sha256,
  });

  /// Inserts chunks for [docId] and returns their ids in the same order.
  Future<List<int>> insertChunks(int docId, List<Chunk> chunks);

  Future<void> setChunkCount(int docId, int chunkCount);

  Future<List<DocumentRecord>> listDocuments();

  Future<Map<int, StoredChunk>> getChunks(Iterable<int> ids);

  Future<void> deleteDocument(int docId);
}

/// Extracts per-page text from a file on disk.
abstract interface class TextExtractor {
  bool supports(String fileName);

  Future<ExtractedDocument> extract(
    String path, {
    required String fileName,
    void Function(int done, int total)? onProgress,
  });
}

/// Sampling options shared by local and cloud generators.
class GenerationOptions {
  const GenerationOptions({
    this.maxTokens = 384,
    this.temperature = 0.2,
    this.topK = 40,
    this.topP = 0.9,
    this.repeatPenalty = 1.1,
  });

  final int maxTokens;
  final double temperature;
  final int topK;
  final double topP;
  final double repeatPenalty;
}

/// Anything that turns a prompt into a stream of text pieces.
abstract interface class TextGenerator {
  /// Short name shown in the UI.
  String get name;

  /// True when calls send data off the device.
  bool get isRemote;

  Stream<String> generate(
    String prompt, {
    GenerationOptions options = const GenerationOptions(),
  });

  /// Stops an in-flight [generate] call as soon as possible.
  Future<void> cancel();
}

/// An on-device LLM.
abstract interface class LlmEngine implements TextGenerator {
  bool get isLoaded;

  Future<void> load();

  /// Exact token count with the model's tokenizer.
  Future<int> countTokens(String text);

  Future<void> dispose();
}

/// Reads process memory. `ProcessInfo` in production, a fake in tests.
abstract interface class MemoryProbe {
  /// Current resident set size in bytes.
  int currentRss();

  /// Peak resident set size of the process so far, in bytes.
  int maxRss();
}
