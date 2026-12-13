import 'dart:typed_data';

import 'package:private_doc_assistant/src/core/models.dart';
import 'package:private_doc_assistant/src/core/ports.dart';
import 'package:private_doc_assistant/src/core/retrieval/vector_math.dart';

/// Exact cosine search over vectors held in memory.
///
/// Vectors are packed into one contiguous Float32List on first search after
/// a change, so a query is a single cache-friendly pass. At 384 dimensions,
/// 20k chunks is ~7.7M multiply-adds: a few milliseconds on a phone, which
/// is why exact search is a reasonable default at personal-library scale.
class InMemoryVectorStore implements VectorStore {
  InMemoryVectorStore({this.backendName = 'exact scan (memory)'});

  @override
  final String backendName;

  final Map<int, Float32List> _vectors = {};
  final Map<int, int> _docOf = {};

  Float32List? _matrix;
  List<int>? _ids;

  void put(int chunkId, int docId, Float32List vector) {
    _vectors[chunkId] = vector;
    _docOf[chunkId] = docId;
    _matrix = null;
    _ids = null;
  }

  void clear() {
    _vectors.clear();
    _docOf.clear();
    _matrix = null;
    _ids = null;
  }

  @override
  Future<void> upsert(List<VectorEntry> entries) async {
    for (final e in entries) {
      put(e.chunkId, e.docId, l2Normalize(e.vector));
    }
  }

  @override
  Future<List<RankedHit>> search(Float32List query, int k) async {
    if (_vectors.isEmpty) {
      return const [];
    }
    _pack();
    return topKByDot(l2Normalize(query), _matrix!, _ids!, k);
  }

  @override
  Future<void> deleteDocument(int docId) async {
    _vectors.removeWhere((chunkId, _) => _docOf[chunkId] == docId);
    _docOf.removeWhere((_, d) => d == docId);
    _matrix = null;
    _ids = null;
  }

  @override
  Future<int> count() async => _vectors.length;

  void _pack() {
    if (_matrix != null) {
      return;
    }
    final ids = _vectors.keys.toList()..sort();
    final dim = _vectors[ids.first]!.length;
    final matrix = Float32List(ids.length * dim);
    for (var row = 0; row < ids.length; row++) {
      matrix.setAll(row * dim, _vectors[ids[row]]!);
    }
    _ids = ids;
    _matrix = matrix;
  }
}
