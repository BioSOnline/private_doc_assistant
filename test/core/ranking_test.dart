import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:private_doc_assistant/src/core/models.dart';
import 'package:private_doc_assistant/src/core/ports.dart';
import 'package:private_doc_assistant/src/core/retrieval/bm25.dart';
import 'package:private_doc_assistant/src/core/retrieval/in_memory_vector_store.dart';
import 'package:private_doc_assistant/src/core/retrieval/rrf.dart';
import 'package:private_doc_assistant/src/core/retrieval/vector_math.dart';

void main() {
  group('Bm25Index', () {
    late Bm25Index index;

    setUp(() {
      index = Bm25Index()
        ..add(1, 'the heat pump error code E14 means low water flow')
        ..add(2, 'clean the air filter every three months')
        ..add(3, 'the heat pump needs a 20 A circuit breaker')
        ..add(4, 'error codes are shown on the display');
    });

    test('matches hand-computed Okapi BM25 scores (k1=1.2, b=0.75)', () {
      // Reference values from scripts/reference.py.
      expect(index.averageLength, 8.25);
      expect(index.idf('heat'), closeTo(math.log(2), 1e-12));
      expect(index.idf('e14'), closeTo(1.2039728043259361, 1e-12));
      final hits = index.rank('What does heat pump error E14 mean?');
      expect([for (final h in hits) h.id], [1, 3, 4]);
      expect(hits[0].score, closeTo(3.021240576933068, 1e-9));
      expect(hits[1].score, closeTo(1.3365865951833207, 1e-9));
      expect(hits[2].score, closeTo(0.7389498576894572, 1e-9));
    });

    test('unknown terms and stop-word-only queries return nothing', () {
      expect(index.rank('zebra'), isEmpty);
      expect(index.rank('what is the'), isEmpty);
    });

    test('limit and deterministic tie-break by id', () {
      final ties = Bm25Index()
        ..add(7, 'alpha beta')
        ..add(5, 'alpha beta');
      expect([for (final h in ties.rank('alpha')) h.id], [5, 7]);
      expect(index.rank('heat pump', limit: 1), hasLength(1));
    });

    test('works as a KeywordIndex and deletes by document', () async {
      final kw = Bm25Index();
      await kw.index(const [
        KeywordEntry(chunkId: 10, docId: 1, text: 'sourdough starter ratio'),
        KeywordEntry(chunkId: 11, docId: 2, text: 'starter motor'),
      ]);
      expect([for (final h in await kw.search('starter', 5)) h.id],
          unorderedEquals([10, 11]));
      await kw.deleteDocument(1);
      expect([for (final h in await kw.search('starter', 5)) h.id], [11]);
      expect(kw.size, 1);
    });
  });

  group('RrfFusion', () {
    const rrf = RrfFusion();

    test('sums 1/(k + rank) across lists', () {
      final fused = rrf.fuse({
        'dense': [1, 2, 3],
        'keyword': [3, 1, 4],
      });
      expect([for (final f in fused) f.id], [1, 3, 2, 4]);
      expect(fused[0].score, closeTo(1 / 61 + 1 / 62, 1e-15));
      expect(fused[1].score, closeTo(1 / 63 + 1 / 61, 1e-15));
      expect(fused[2].score, closeTo(1 / 62, 1e-15));
      expect(fused[3].score, closeTo(1 / 63, 1e-15));
      expect(fused[1].ranks, {'dense': 3, 'keyword': 1});
    });

    test('ties break by best rank, then id', () {
      final fused = rrf.fuse({
        'dense': [5],
        'keyword': [6],
      });
      expect([for (final f in fused) f.id], [5, 6]);
    });

    test('weights, duplicate ids and limit', () {
      final fused = rrf.fuse(
        {
          'dense': [1, 1, 2],
          'keyword': [2],
        },
        weights: {'keyword': 2.0},
        limit: 1,
      );
      expect(fused, hasLength(1));
      expect(fused.single.id, 2);
      // Duplicate "1" does not shift 2's dense rank: 1/62 + 2/61.
      expect(fused.single.score, closeTo(1 / 62 + 2 / 61, 1e-15));
    });

    test('a document found by both arms beats one found by one arm', () {
      final fused = rrf.fuse({
        'dense': [9, 1],
        'keyword': [8, 1],
      });
      expect(fused.first.id, 1);
    });
  });

  group('vector math', () {
    test('l2Normalize gives unit vectors and keeps zero vectors', () {
      final v = l2Normalize([3, 4]);
      expect(v[0], closeTo(0.6, 1e-6));
      expect(v[1], closeTo(0.8, 1e-6));
      expect(l2Normalize([0, 0]), [0, 0]);
    });

    test('topKByDot equals a full sort', () {
      final rng = math.Random(42);
      const dim = 8;
      const n = 200;
      final matrix = Float32List(n * dim);
      for (var i = 0; i < matrix.length; i++) {
        matrix[i] = rng.nextDouble() * 2 - 1;
      }
      final ids = [for (var i = 0; i < n; i++) 1000 + i];
      final query =
          Float32List.fromList([for (var i = 0; i < dim; i++) rng.nextDouble()]);
      final expected = [
        for (var r = 0; r < n; r++) RankedHit(ids[r], dot(query, matrix, r * dim)),
      ]..sort((a, b) => b.score.compareTo(a.score));
      final top = topKByDot(query, matrix, ids, 10);
      expect([for (final h in top) h.id],
          [for (final h in expected.take(10)) h.id]);
      expect(topKByDot(Float32List(0), Float32List(0), [1], 5), isEmpty);
    });

    test('BLOB round trip', () {
      final v = Float32List.fromList([0.25, -1.5, 3]);
      expect(blobToVector(vectorToBlob(v)), v);
    });

    test('InMemoryVectorStore returns cosine similarities', () async {
      final store = InMemoryVectorStore();
      await store.upsert([
        VectorEntry(chunkId: 1, docId: 1, vector: Float32List.fromList([1, 0])),
        VectorEntry(chunkId: 2, docId: 1, vector: Float32List.fromList([1, 1])),
        VectorEntry(chunkId: 3, docId: 2, vector: Float32List.fromList([0, 1])),
      ]);
      final hits = await store.search(Float32List.fromList([2, 0]), 2);
      expect([for (final h in hits) h.id], [1, 2]);
      expect(hits[0].score, closeTo(1, 1e-6));
      expect(hits[1].score, closeTo(math.sqrt1_2, 1e-6));
      await store.deleteDocument(1);
      expect(await store.count(), 1);
      expect((await store.search(Float32List.fromList([1, 0]), 5)).single.id, 3);
    });
  });
}
