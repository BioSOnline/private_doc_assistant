import 'dart:convert';
import 'dart:typed_data';

import 'package:private_doc_assistant/src/core/metrics/query_metrics.dart';
import 'package:private_doc_assistant/src/core/models.dart';
import 'package:private_doc_assistant/src/core/ports.dart';
import 'package:private_doc_assistant/src/core/retrieval/in_memory_vector_store.dart';
import 'package:private_doc_assistant/src/core/retrieval/vector_math.dart';
import 'package:private_doc_assistant/src/core/settings/app_settings.dart';
import 'package:private_doc_assistant/src/core/text/tokenizer.dart';
import 'package:sqlite3/sqlite3.dart'
    show Database, Row, SqliteException, sqlite3;

/// Schema version stored in `PRAGMA user_version`.
const int kSchemaVersion = 1;

/// The single on-device database: documents, chunks, vectors, the FTS5
/// keyword index, settings and query metrics.
class AppDatabase {
  AppDatabase._(this.db, {required this.vecAvailable});

  final Database db;

  /// True when the SQLite build includes the sqlite-vec extension (see
  /// README: "Enabling sqlite-vec"). Otherwise vectors are searched with an
  /// exact scan over BLOBs.
  final bool vecAvailable;

  static AppDatabase open(String path) => _init(sqlite3.open(path));

  static AppDatabase openInMemory() => _init(sqlite3.openInMemory());

  static AppDatabase _init(Database db) {
    db.execute('PRAGMA foreign_keys = ON');
    db.execute('PRAGMA journal_mode = WAL');
    db.execute('PRAGMA synchronous = NORMAL');
    _migrate(db);
    var vec = false;
    try {
      db.select('SELECT vec_version()');
      vec = true;
    } on SqliteException {
      vec = false;
    }
    return AppDatabase._(db, vecAvailable: vec);
  }

  static void _migrate(Database db) {
    if (db.userVersion >= kSchemaVersion) {
      return;
    }
    db.execute('''
      CREATE TABLE IF NOT EXISTS documents (
        id INTEGER PRIMARY KEY,
        title TEXT NOT NULL,
        file_name TEXT NOT NULL,
        source_type TEXT NOT NULL,
        page_count INTEGER NOT NULL,
        chunk_count INTEGER NOT NULL DEFAULT 0,
        sha256 TEXT NOT NULL UNIQUE,
        imported_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS chunks (
        id INTEGER PRIMARY KEY,
        doc_id INTEGER NOT NULL REFERENCES documents(id) ON DELETE CASCADE,
        ordinal INTEGER NOT NULL,
        text TEXT NOT NULL,
        page_start INTEGER NOT NULL,
        page_end INTEGER NOT NULL,
        primary_page INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS chunks_doc_id ON chunks(doc_id);
      CREATE TABLE IF NOT EXISTS chunk_vectors (
        chunk_id INTEGER PRIMARY KEY REFERENCES chunks(id) ON DELETE CASCADE,
        doc_id INTEGER NOT NULL,
        dim INTEGER NOT NULL,
        vector BLOB NOT NULL
      );
      CREATE INDEX IF NOT EXISTS chunk_vectors_doc_id ON chunk_vectors(doc_id);
      CREATE VIRTUAL TABLE IF NOT EXISTS chunks_fts USING fts5(
        text,
        tokenize = 'porter unicode61 remove_diacritics 2'
      );
      CREATE TABLE IF NOT EXISTS settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS query_metrics (
        id INTEGER PRIMARY KEY,
        created_at INTEGER NOT NULL,
        json TEXT NOT NULL
      );
    ''');
    db.userVersion = kSchemaVersion;
  }

  T transaction<T>(T Function() body) {
    db.execute('BEGIN IMMEDIATE');
    try {
      final result = body();
      db.execute('COMMIT');
      return result;
    } catch (_) {
      try {
        db.execute('ROLLBACK');
      } catch (_) {
        // Keep the original error if SQLite already rolled back.
      }
      rethrow;
    }
  }

  /// Deletes every document, chunk, vector and keyword entry.
  void clearLibrary() {
    transaction(() {
      db.execute('DELETE FROM chunks_fts');
      db.execute('DELETE FROM chunk_vectors');
      db.execute('DELETE FROM chunks');
      db.execute('DELETE FROM documents');
      final hasVecTable = db.select(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' "
          "AND name = 'chunk_vec'").isNotEmpty;
      if (hasVecTable) {
        db.execute('DELETE FROM chunk_vec');
      }
    });
  }

  void close() => db.close();
}

class SqliteDocumentStore implements DocumentStore {
  SqliteDocumentStore(this._adb);

  final AppDatabase _adb;

  Database get _db => _adb.db;

  @override
  Future<DocumentRecord?> findBySha256(String sha256) async {
    final rows = _db.select('SELECT * FROM documents WHERE sha256 = ?', [sha256]);
    return rows.isEmpty ? null : _doc(rows.first);
  }

  @override
  Future<int> insertDocument({
    required String title,
    required String fileName,
    required SourceType type,
    required int pageCount,
    required String sha256,
  }) async {
    _db.execute(
      'INSERT INTO documents (title, file_name, source_type, page_count, '
      'sha256, imported_at) VALUES (?, ?, ?, ?, ?, ?)',
      [
        title,
        fileName,
        type.name,
        pageCount,
        sha256,
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
    return _db.lastInsertRowId;
  }

  @override
  Future<List<int>> insertChunks(int docId, List<Chunk> chunks) async {
    return _adb.transaction(() {
      final ids = <int>[];
      for (final c in chunks) {
        _db.execute(
          'INSERT INTO chunks (doc_id, ordinal, text, page_start, page_end, '
          'primary_page) VALUES (?, ?, ?, ?, ?, ?)',
          [docId, c.ordinal, c.text, c.pageStart, c.pageEnd, c.primaryPage],
        );
        ids.add(_db.lastInsertRowId);
      }
      return ids;
    });
  }

  @override
  Future<void> setChunkCount(int docId, int chunkCount) async {
    _db.execute('UPDATE documents SET chunk_count = ? WHERE id = ?',
        [chunkCount, docId]);
  }

  @override
  Future<List<DocumentRecord>> listDocuments() async => [
        for (final row
            in _db.select('SELECT * FROM documents ORDER BY imported_at DESC'))
          _doc(row),
      ];

  @override
  Future<Map<int, StoredChunk>> getChunks(Iterable<int> ids) async {
    final list = ids.toSet().toList();
    if (list.isEmpty) {
      return const {};
    }
    final placeholders = List.filled(list.length, '?').join(', ');
    final rows = _db.select(
      'SELECT c.id, c.doc_id, c.ordinal, c.text, c.page_start, c.page_end, '
      'c.primary_page, d.title, d.file_name FROM chunks c '
      'JOIN documents d ON d.id = c.doc_id WHERE c.id IN ($placeholders)',
      list,
    );
    return {
      for (final row in rows)
        row['id'] as int: StoredChunk(
          id: row['id'] as int,
          docId: row['doc_id'] as int,
          docTitle: row['title'] as String,
          fileName: row['file_name'] as String,
          ordinal: row['ordinal'] as int,
          text: row['text'] as String,
          pageStart: row['page_start'] as int,
          pageEnd: row['page_end'] as int,
          primaryPage: row['primary_page'] as int,
        ),
    };
  }

  @override
  Future<void> deleteDocument(int docId) async {
    // chunks and chunk_vectors go with it via ON DELETE CASCADE.
    _db.execute('DELETE FROM documents WHERE id = ?', [docId]);
  }

  static DocumentRecord _doc(Row row) => DocumentRecord(
        id: row['id'] as int,
        title: row['title'] as String,
        fileName: row['file_name'] as String,
        type: SourceType.values.byName(row['source_type'] as String),
        pageCount: row['page_count'] as int,
        chunkCount: row['chunk_count'] as int,
        sha256: row['sha256'] as String,
        importedAt:
            DateTime.fromMillisecondsSinceEpoch(row['imported_at'] as int),
      );
}

/// Vectors as Float32 BLOBs, searched exactly with an in-memory cache that
/// is loaded on first search. Works on every platform with no extension.
class SqliteBlobVectorStore implements VectorStore {
  SqliteBlobVectorStore(this._adb);

  final AppDatabase _adb;
  final InMemoryVectorStore _cache = InMemoryVectorStore();
  bool _loaded = false;

  @override
  String get backendName => 'SQLite BLOB + exact scan';

  @override
  Future<void> upsert(List<VectorEntry> entries) async {
    _adb.transaction(() {
      for (final e in entries) {
        final v = l2Normalize(e.vector);
        _adb.db.execute(
          'INSERT OR REPLACE INTO chunk_vectors (chunk_id, doc_id, dim, vector) '
          'VALUES (?, ?, ?, ?)',
          [e.chunkId, e.docId, v.length, vectorToBlob(v)],
        );
        if (_loaded) {
          _cache.put(e.chunkId, e.docId, v);
        }
      }
    });
  }

  @override
  Future<List<RankedHit>> search(Float32List query, int k) async {
    _ensureLoaded();
    return _cache.search(query, k);
  }

  @override
  Future<void> deleteDocument(int docId) async {
    _adb.db.execute('DELETE FROM chunk_vectors WHERE doc_id = ?', [docId]);
    await _cache.deleteDocument(docId);
  }

  @override
  Future<int> count() async =>
      _adb.db.select('SELECT COUNT(*) AS n FROM chunk_vectors').first['n']
          as int;

  /// Drops the in-memory copy (e.g. after clearing the library).
  void invalidate() {
    _cache.clear();
    _loaded = false;
  }

  void _ensureLoaded() {
    if (_loaded) {
      return;
    }
    for (final row in _adb.db
        .select('SELECT chunk_id, doc_id, vector FROM chunk_vectors')) {
      _cache.put(row['chunk_id'] as int, row['doc_id'] as int,
          blobToVector(row['vector'] as Uint8List));
    }
    _loaded = true;
  }
}

/// Approximate-free KNN inside SQLite via sqlite-vec's `vec0` virtual table.
/// BLOBs are still written to `chunk_vectors` so the index can be rebuilt.
class SqliteVecVectorStore implements VectorStore {
  SqliteVecVectorStore(this._adb, {required this.dimension}) {
    _adb.db.execute('CREATE VIRTUAL TABLE IF NOT EXISTS chunk_vec USING '
        'vec0(embedding float[$dimension] distance_metric=cosine)');
  }

  final AppDatabase _adb;
  final int dimension;

  @override
  String get backendName => 'sqlite-vec (vec0)';

  @override
  Future<void> upsert(List<VectorEntry> entries) async {
    _adb.transaction(() {
      for (final e in entries) {
        final blob = vectorToBlob(l2Normalize(e.vector));
        _adb.db.execute(
          'INSERT OR REPLACE INTO chunk_vectors (chunk_id, doc_id, dim, vector) '
          'VALUES (?, ?, ?, ?)',
          [e.chunkId, e.docId, e.vector.length, blob],
        );
        _adb.db.execute('DELETE FROM chunk_vec WHERE rowid = ?', [e.chunkId]);
        _adb.db.execute(
            'INSERT INTO chunk_vec (rowid, embedding) VALUES (?, ?)',
            [e.chunkId, blob]);
      }
    });
  }

  @override
  Future<List<RankedHit>> search(Float32List query, int k) async {
    final rows = _adb.db.select(
      'SELECT rowid, distance FROM chunk_vec WHERE embedding MATCH ? '
      'AND k = ? ORDER BY distance',
      [vectorToBlob(l2Normalize(query)), k],
    );
    return [
      for (final row in rows)
        RankedHit(row['rowid'] as int, 1 - (row['distance'] as num).toDouble()),
    ];
  }

  @override
  Future<void> deleteDocument(int docId) async {
    _adb.transaction(() {
      _adb.db.execute(
          'DELETE FROM chunk_vec WHERE rowid IN '
          '(SELECT chunk_id FROM chunk_vectors WHERE doc_id = ?)',
          [docId]);
      _adb.db.execute('DELETE FROM chunk_vectors WHERE doc_id = ?', [docId]);
    });
  }

  @override
  Future<int> count() async =>
      _adb.db.select('SELECT COUNT(*) AS n FROM chunk_vectors').first['n']
          as int;
}

/// BM25 keyword search with SQLite FTS5 (porter stemming, unicode61).
class SqliteFtsKeywordIndex implements KeywordIndex {
  SqliteFtsKeywordIndex(this._adb);

  final AppDatabase _adb;

  @override
  Future<void> index(List<KeywordEntry> entries) async {
    _adb.transaction(() {
      for (final e in entries) {
        _adb.db.execute('INSERT INTO chunks_fts (rowid, text) VALUES (?, ?)',
            [e.chunkId, e.text]);
      }
    });
  }

  @override
  Future<List<RankedHit>> search(String query, int k) async {
    final match = buildFtsMatchQuery(query);
    if (match == null) {
      return const [];
    }
    // bm25() is "lower is better" (negative); negate so higher is better.
    final rows = _adb.db.select(
      'SELECT rowid, bm25(chunks_fts) AS score FROM chunks_fts '
      'WHERE chunks_fts MATCH ? ORDER BY score, rowid LIMIT ?',
      [match, k],
    );
    return [
      for (final row in rows)
        RankedHit(row['rowid'] as int, -(row['score'] as num).toDouble()),
    ];
  }

  @override
  Future<void> deleteDocument(int docId) async {
    _adb.db.execute(
        'DELETE FROM chunks_fts WHERE rowid IN '
        '(SELECT id FROM chunks WHERE doc_id = ?)',
        [docId]);
  }
}

class SqliteSettingsRepository implements SettingsRepository {
  SqliteSettingsRepository(this._adb);

  final AppDatabase _adb;

  @override
  Future<Map<String, String>> loadAll() async => {
        for (final row in _adb.db.select('SELECT key, value FROM settings'))
          row['key'] as String: row['value'] as String,
      };

  @override
  Future<void> saveAll(Map<String, String> values) async {
    _adb.transaction(() {
      for (final e in values.entries) {
        _adb.db.execute(
            'INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)',
            [e.key, e.value]);
      }
    });
  }
}

class SqliteMetricsRepository implements MetricsRepository {
  SqliteMetricsRepository(this._adb);

  final AppDatabase _adb;

  @override
  Future<void> add(QueryMetrics metrics) async {
    _adb.db.execute(
        'INSERT INTO query_metrics (created_at, json) VALUES (?, ?)',
        [metrics.at.millisecondsSinceEpoch, jsonEncode(metrics.toJson())]);
  }

  @override
  Future<List<QueryMetrics>> recent({int limit = 500}) async => [
        for (final row in _adb.db.select(
            'SELECT json FROM query_metrics ORDER BY id DESC LIMIT ?',
            [limit]))
          QueryMetrics.fromJson(
              (jsonDecode(row['json'] as String) as Map).cast<String, Object?>()),
      ];

  @override
  Future<void> clear() async => _adb.db.execute('DELETE FROM query_metrics');
}
