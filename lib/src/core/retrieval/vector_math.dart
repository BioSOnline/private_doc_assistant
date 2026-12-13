import 'dart:math' as math;
import 'dart:typed_data';

import 'package:private_doc_assistant/src/core/models.dart';

/// Returns a unit-length copy of [v] (or a zero vector if [v] is all zeros).
Float32List l2Normalize(List<double> v) {
  var sumSq = 0.0;
  for (final x in v) {
    sumSq += x * x;
  }
  final out = Float32List(v.length);
  if (sumSq == 0) {
    return out;
  }
  final inv = 1 / math.sqrt(sumSq);
  for (var i = 0; i < v.length; i++) {
    out[i] = v[i] * inv;
  }
  return out;
}

double dot(Float32List a, Float32List b, [int bOffset = 0]) {
  var s = 0.0;
  for (var i = 0; i < a.length; i++) {
    s += a[i] * b[bOffset + i];
  }
  return s;
}

/// Exact top-k by dot product over a row-major [matrix] of [ids.length] rows
/// of [query.length] floats. Keeps a small sorted buffer, so it runs in
/// O(n * dim + n * k) without sorting all n scores. Ties go to the lower id.
List<RankedHit> topKByDot(
  Float32List query,
  Float32List matrix,
  List<int> ids,
  int k,
) {
  final dim = query.length;
  assert(matrix.length == ids.length * dim);
  if (dim == 0 || k <= 0 || ids.isEmpty) {
    return const [];
  }
  final best = <RankedHit>[];
  for (var row = 0; row < ids.length; row++) {
    final score = dot(query, matrix, row * dim);
    final hit = RankedHit(ids[row], score);
    if (best.length == k && !_better(hit, best.last)) {
      continue;
    }
    var pos = best.length;
    while (pos > 0 && _better(hit, best[pos - 1])) {
      pos--;
    }
    best.insert(pos, hit);
    if (best.length > k) {
      best.removeLast();
    }
  }
  return best;
}

bool _better(RankedHit a, RankedHit b) =>
    a.score > b.score || (a.score == b.score && a.id < b.id);

/// Float32 vector -> little-endian BLOB bytes (native order on all targets).
Uint8List vectorToBlob(Float32List v) =>
    Uint8List.fromList(v.buffer.asUint8List(v.offsetInBytes, v.lengthInBytes));

/// BLOB bytes -> Float32 vector. Copies first: SQLite buffers are not
/// guaranteed to be 4-byte aligned, which Float32List.view requires.
Float32List blobToVector(Uint8List blob) {
  final copy = Uint8List.fromList(blob);
  return copy.buffer.asFloat32List(0, copy.length ~/ 4);
}
