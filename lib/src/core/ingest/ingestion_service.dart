import 'package:private_doc_assistant/src/core/models.dart';
import 'package:private_doc_assistant/src/core/ports.dart';
import 'package:private_doc_assistant/src/core/text/chunker.dart';

enum IngestStage { checking, chunking, embedding, indexing, done, skipped }

class IngestProgress {
  const IngestProgress(this.stage, {this.done = 0, this.total = 0, this.docId});

  final IngestStage stage;
  final int done;
  final int total;
  final int? docId;

  double get fraction => total == 0 ? 0 : done / total;
}

class IngestException implements Exception {
  const IngestException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Extracted pages -> chunks -> embeddings -> vector store + keyword index.
class IngestionService {
  IngestionService({
    required this.documents,
    required this.embedder,
    required this.vectorStore,
    required this.keywordIndex,
    this.chunker = const Chunker(),
    this.embedBatchSize = 16,
  });

  final DocumentStore documents;
  final Embedder embedder;
  final VectorStore vectorStore;
  final KeywordIndex keywordIndex;
  final Chunker chunker;
  final int embedBatchSize;

  /// Imports [doc]. Re-importing identical bytes ([sha256]) is a no-op.
  Stream<IngestProgress> ingest(
    ExtractedDocument doc, {
    required String sha256,
    String? title,
  }) async* {
    yield const IngestProgress(IngestStage.checking);
    final existing = await documents.findBySha256(sha256);
    if (existing != null) {
      yield IngestProgress(IngestStage.skipped, docId: existing.id);
      return;
    }

    yield const IngestProgress(IngestStage.chunking);
    final chunks = chunker.chunk(doc.pages);
    if (chunks.isEmpty) {
      throw IngestException(doc.type == SourceType.pdf
          ? '${doc.fileName} has no extractable text. It may be a scanned '
              'PDF; OCR is not supported yet.'
          : '${doc.fileName} is empty.');
    }

    final docId = await documents.insertDocument(
      title: title ?? _titleFrom(doc.fileName),
      fileName: doc.fileName,
      type: doc.type,
      pageCount: doc.pageCount,
      sha256: sha256,
    );
    try {
      final ids = await documents.insertChunks(docId, chunks);
      for (var start = 0; start < chunks.length; start += embedBatchSize) {
        final end = start + embedBatchSize < chunks.length
            ? start + embedBatchSize
            : chunks.length;
        yield IngestProgress(IngestStage.embedding,
            done: start, total: chunks.length, docId: docId);
        final vectors = await embedder.embedDocuments(
            [for (var i = start; i < end; i++) chunks[i].text]);
        await vectorStore.upsert([
          for (var i = start; i < end; i++)
            VectorEntry(
                chunkId: ids[i], docId: docId, vector: vectors[i - start]),
        ]);
      }
      yield IngestProgress(IngestStage.indexing,
          done: chunks.length, total: chunks.length, docId: docId);
      await keywordIndex.index([
        for (var i = 0; i < chunks.length; i++)
          KeywordEntry(chunkId: ids[i], docId: docId, text: chunks[i].text),
      ]);
      await documents.setChunkCount(docId, chunks.length);
    } catch (_) {
      // Leave no half-indexed document behind.
      await vectorStore.deleteDocument(docId);
      await keywordIndex.deleteDocument(docId);
      await documents.deleteDocument(docId);
      rethrow;
    }
    yield IngestProgress(IngestStage.done,
        done: chunks.length, total: chunks.length, docId: docId);
  }

  Future<void> delete(int docId) async {
    await vectorStore.deleteDocument(docId);
    await keywordIndex.deleteDocument(docId);
    await documents.deleteDocument(docId);
  }

  static String _titleFrom(String fileName) {
    final dot = fileName.lastIndexOf('.');
    final base = dot > 0 ? fileName.substring(0, dot) : fileName;
    return base.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
  }
}
