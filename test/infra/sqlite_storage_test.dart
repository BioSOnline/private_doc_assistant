import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:private_doc_assistant/src/core/metrics/query_metrics.dart';
import 'package:private_doc_assistant/src/core/models.dart';
import 'package:private_doc_assistant/src/core/ports.dart';
import 'package:private_doc_assistant/src/core/rag/routing.dart';
import 'package:private_doc_assistant/src/core/retrieval/retriever.dart';
import 'package:private_doc_assistant/src/infra/storage/sqlite_storage.dart';

/// Runs the real SQLite schema and queries (FTS5 + BLOB vectors) against an
/// in-memory database, using the SQLite that package:sqlite3 bundles.
void main() {
  late AppDatabase adb;
  late SqliteDocumentStore docs;

  setUp(() {
    adb = AppDatabase.openInMemory();
    docs = SqliteDocumentStore(adb);
  });

  tearDown(() => adb.close());

  Future<(int, List<int>)> addDoc(String file, List<String> texts) async {
    final docId = await docs.insertDocument(
      title: file,
      fileName: file,
      type: SourceType.fromFileName(file),
      pageCount: texts.length,
      sha256: 'sha-$file',
    );
    final ids = await docs.insertChunks(docId, [
      for (var i = 0; i < texts.length; i++)
        Chunk(
          ordinal: i,
          text: texts[i],
          pageStart: i + 1,
          pageEnd: i + 1,
          primaryPage: i + 1,
          startWord: 0,
          endWord: 1,
        ),
    ]);
    await docs.setChunkCount(docId, ids.length);
    return (docId, ids);
  }

  test('documents and chunks round-trip with page numbers', () async {
    final (docId, ids) = await addDoc('manual.pdf', ['alpha', 'beta']);
    expect((await docs.findBySha256('sha-manual.pdf'))!.id, docId);
    final list = await docs.listDocuments();
    expect(list.single.chunkCount, 2);
    expect(list.single.type, SourceType.pdf);
    final chunks = await docs.getChunks(ids.reversed);
    expect(chunks[ids[1]]!.pageStart, 2);
    expect(chunks[ids[1]]!.fileName, 'manual.pdf');
  });

  test('FTS5 keyword search ranks with bm25 and stems', () async {
    final index = SqliteFtsKeywordIndex(adb);
    final (docId, ids) = await addDoc('manual.pdf', [
      'Error E14 means low water flow',
      'Clean the filters every three months',
      'Errors are shown on the display',
    ]);
    await index.index([
      for (var i = 0; i < ids.length; i++)
        KeywordEntry(chunkId: ids[i], docId: docId, text: [
          'Error E14 means low water flow',
          'Clean the filters every three months',
          'Errors are shown on the display',
        ][i]),
    ]);
    final hits = await index.search('What does error E14 mean?', 5);
    expect(hits.first.id, ids[0]);
    // Porter stemming: "filter" matches "filters".
    expect((await index.search('filter', 5)).single.id, ids[1]);
    // FTS operators in user input are neutralised.
    expect(await index.search('NEAR(" OR', 5), isEmpty);
    await index.deleteDocument(docId);
    expect(await index.search('E14', 5), isEmpty);
  });

  test('BLOB vector store searches exactly and cascades deletes', () async {
    final store = SqliteBlobVectorStore(adb);
    final (docId, ids) = await addDoc('a.txt', ['x', 'y']);
    await store.upsert([
      VectorEntry(chunkId: ids[0], docId: docId, vector: Float32List.fromList([1, 0, 0])),
      VectorEntry(chunkId: ids[1], docId: docId, vector: Float32List.fromList([0, 1, 0])),
    ]);
    final hits = await store.search(Float32List.fromList([0.1, 0.9, 0]), 2);
    expect(hits.first.id, ids[1]);
    expect(await store.count(), 2);

    await docs.deleteDocument(docId); // ON DELETE CASCADE
    expect(await store.count(), 0);
  });

  test('settings and metrics persist', () async {
    final settings = SqliteSettingsRepository(adb);
    await settings.saveAll({'a': '1', 'b': 'two'});
    await settings.saveAll({'a': '3'});
    expect(await settings.loadAll(), {'a': '3', 'b': 'two'});

    final metrics = SqliteMetricsRepository(adb);
    await metrics.add(QueryMetrics(
      at: DateTime.utc(2026, 12, 1),
      route: AnswerRoute.cloud,
      mode: RetrievalMode.dense,
      confidence: 0.3,
      retrievalMs: 12,
    ));
    final recent = await metrics.recent();
    expect(recent.single.route, AnswerRoute.cloud);
    await metrics.clear();
    expect(await metrics.recent(), isEmpty);
  });

  test('clearLibrary empties every table', () async {
    final index = SqliteFtsKeywordIndex(adb);
    final (docId, ids) = await addDoc('n.md', ['hello world']);
    await index.index([KeywordEntry(chunkId: ids[0], docId: docId, text: 'hello world')]);
    adb.clearLibrary();
    expect(await docs.listDocuments(), isEmpty);
    expect(await index.search('hello', 5), isEmpty);
  });
}
