import 'dart:async';
import 'dart:typed_data';

import 'package:private_doc_assistant/src/core/models.dart';
import 'package:private_doc_assistant/src/core/ports.dart';
import 'package:private_doc_assistant/src/core/retrieval/vector_math.dart';
import 'package:private_doc_assistant/src/core/text/tokenizer.dart';

/// Deterministic "embedding": hashed bag of content words, L2-normalised.
/// Texts that share words get high cosine similarity, which is all the
/// retrieval tests need.
class FakeEmbedder implements Embedder {
  FakeEmbedder({this.dimension = 64});

  @override
  final int dimension;

  @override
  String get modelId => 'fake-bow-$dimension';

  int documentCalls = 0;

  Float32List _embed(String text) {
    final v = List<double>.filled(dimension, 0);
    for (final token in contentTokens(text)) {
      var h = 0;
      for (final unit in token.codeUnits) {
        h = (h * 31 + unit) & 0x7fffffff;
      }
      v[h % dimension] += 1;
    }
    return l2Normalize(v);
  }

  @override
  Future<List<Float32List>> embedDocuments(List<String> texts) async {
    documentCalls++;
    return [for (final t in texts) _embed(t)];
  }

  @override
  Future<Float32List> embedQuery(String text) async => _embed(text);
}

class InMemoryDocumentStore implements DocumentStore {
  final Map<int, DocumentRecord> docs = {};
  final Map<int, StoredChunk> rows = {};
  int _nextDoc = 1;
  int _nextChunk = 1;

  @override
  Future<DocumentRecord?> findBySha256(String sha256) async {
    for (final d in docs.values) {
      if (d.sha256 == sha256) {
        return d;
      }
    }
    return null;
  }

  @override
  Future<int> insertDocument({
    required String title,
    required String fileName,
    required SourceType type,
    required int pageCount,
    required String sha256,
  }) async {
    final id = _nextDoc++;
    docs[id] = DocumentRecord(
      id: id,
      title: title,
      fileName: fileName,
      type: type,
      pageCount: pageCount,
      chunkCount: 0,
      sha256: sha256,
      importedAt: DateTime(2026),
    );
    return id;
  }

  @override
  Future<List<int>> insertChunks(int docId, List<Chunk> chunks) async {
    final doc = docs[docId]!;
    final ids = <int>[];
    for (final c in chunks) {
      final id = _nextChunk++;
      rows[id] = StoredChunk(
        id: id,
        docId: docId,
        docTitle: doc.title,
        fileName: doc.fileName,
        ordinal: c.ordinal,
        text: c.text,
        pageStart: c.pageStart,
        pageEnd: c.pageEnd,
        primaryPage: c.primaryPage,
      );
      ids.add(id);
    }
    return ids;
  }

  @override
  Future<void> setChunkCount(int docId, int chunkCount) async {
    final d = docs[docId]!;
    docs[docId] = DocumentRecord(
      id: d.id,
      title: d.title,
      fileName: d.fileName,
      type: d.type,
      pageCount: d.pageCount,
      chunkCount: chunkCount,
      sha256: d.sha256,
      importedAt: d.importedAt,
    );
  }

  @override
  Future<List<DocumentRecord>> listDocuments() async => docs.values.toList();

  @override
  Future<Map<int, StoredChunk>> getChunks(Iterable<int> ids) async => {
        for (final id in ids)
          if (rows[id] != null) id: rows[id]!,
      };

  @override
  Future<void> deleteDocument(int docId) async {
    docs.remove(docId);
    rows.removeWhere((_, c) => c.docId == docId);
  }
}

/// Scripted on-device LLM.
class FakeLlm implements LlmEngine {
  FakeLlm(this.pieces, {this.name = 'fake-llm'});

  /// Text pieces streamed for every prompt.
  List<String> pieces;

  @override
  final String name;

  final List<String> prompts = [];
  bool loaded = false;
  int cancelCalls = 0;

  @override
  bool get isRemote => false;

  @override
  bool get isLoaded => loaded;

  @override
  Future<void> load() async {
    loaded = true;
  }

  @override
  Stream<String> generate(
    String prompt, {
    GenerationOptions options = const GenerationOptions(),
  }) async* {
    prompts.add(prompt);
    for (final p in pieces) {
      await Future<void>.delayed(Duration.zero);
      yield p;
    }
  }

  /// One token per whitespace-separated word.
  @override
  Future<int> countTokens(String text) async =>
      text.trim().isEmpty ? 0 : text.trim().split(RegExp(r'\s+')).length;

  @override
  Future<void> cancel() async {
    cancelCalls++;
  }

  @override
  Future<void> dispose() async {
    loaded = false;
  }
}

class FakeCloud implements TextGenerator {
  FakeCloud(this.pieces);

  final List<String> pieces;
  final List<String> prompts = [];

  @override
  String get name => 'fake-cloud';

  @override
  bool get isRemote => true;

  @override
  Stream<String> generate(
    String prompt, {
    GenerationOptions options = const GenerationOptions(),
  }) async* {
    prompts.add(prompt);
    for (final p in pieces) {
      yield p;
    }
  }

  @override
  Future<void> cancel() async {}
}

class FakeMemoryProbe implements MemoryProbe {
  FakeMemoryProbe(this.values);

  /// Successive currentRss() results; the last one repeats.
  final List<int> values;
  int _i = 0;

  @override
  int currentRss() {
    final v = values[_i < values.length ? _i : values.length - 1];
    _i++;
    return v;
  }

  @override
  int maxRss() => values.reduce((a, b) => a > b ? a : b);
}

/// Builds a [StoredChunk] for tests that do not need a store.
StoredChunk storedChunk(
  int id, {
  String fileName = 'doc.pdf',
  int page = 1,
  int? pageEnd,
  String text = '',
  int docId = 1,
}) =>
    StoredChunk(
      id: id,
      docId: docId,
      docTitle: fileName,
      fileName: fileName,
      ordinal: id,
      text: text,
      pageStart: page,
      pageEnd: pageEnd ?? page,
      primaryPage: page,
    );

/// Completes when [stream] is done, collecting all events.
Future<List<T>> collect<T>(Stream<T> stream) => stream.toList();

/// Lets a test observe a stream while it runs.
StreamSubscription<T> listenAll<T>(Stream<T> stream, List<T> sink) =>
    stream.listen(sink.add);
