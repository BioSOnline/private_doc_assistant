import 'dart:math' as math;

import 'package:private_doc_assistant/src/core/models.dart';
import 'package:private_doc_assistant/src/core/text/text_cleaner.dart';

class ChunkerConfig {
  const ChunkerConfig({
    this.chunkSizeWords = 120,
    this.overlapWords = 30,
    this.minChunkWords = 30,
  })  : assert(chunkSizeWords > 0),
        assert(overlapWords >= 0 && overlapWords < chunkSizeWords),
        assert(minChunkWords >= 0);

  /// Target words per chunk. ~120 words is ~160 tokens: small enough that
  /// five chunks fit a 1B model's prompt budget, large enough to hold a fact
  /// together with its context.
  final int chunkSizeWords;

  /// Words shared by consecutive chunks so facts on a boundary survive.
  final int overlapWords;

  /// A trailing remainder shorter than this is merged into the last chunk.
  final int minChunkWords;

  int get stride => chunkSizeWords - overlapWords;
}

/// Splits a document into overlapping word windows that remember which
/// page(s) each window came from.
///
/// Pages are flattened into one word stream, so a chunk may span a page
/// break; it records [Chunk.pageStart], [Chunk.pageEnd] and the
/// [Chunk.primaryPage] that contributes most words (ties go to the earlier
/// page).
class Chunker {
  const Chunker({
    this.config = const ChunkerConfig(),
    this.cleaner = const TextCleaner(),
  });

  final ChunkerConfig config;
  final TextCleaner cleaner;

  List<Chunk> chunk(List<PageText> pages) {
    final words = <String>[];
    final wordPages = <int>[];
    for (final page in pages) {
      final cleaned = cleaner.clean(page.text);
      if (cleaned.isEmpty) {
        continue;
      }
      for (final word in cleaned.split(' ')) {
        words.add(word);
        wordPages.add(page.pageNumber);
      }
    }
    if (words.isEmpty) {
      return const [];
    }

    final chunks = <Chunk>[];
    var start = 0;
    while (start < words.length) {
      var end = math.min(start + config.chunkSizeWords, words.length);
      if (words.length - end < config.minChunkWords) {
        end = words.length;
      }
      chunks.add(Chunk(
        ordinal: chunks.length,
        text: words.sublist(start, end).join(' '),
        pageStart: wordPages[start],
        pageEnd: wordPages[end - 1],
        primaryPage: _primaryPage(wordPages, start, end),
        startWord: start,
        endWord: end,
      ));
      if (end == words.length) {
        break;
      }
      start += config.stride;
    }
    return chunks;
  }

  static int _primaryPage(List<int> wordPages, int start, int end) {
    final counts = <int, int>{};
    for (var i = start; i < end; i++) {
      counts.update(wordPages[i], (c) => c + 1, ifAbsent: () => 1);
    }
    var best = wordPages[start];
    var bestCount = -1;
    // Map iteration order is insertion order, i.e. ascending page order here,
    // so the strict '>' keeps the earlier page on ties.
    for (final entry in counts.entries) {
      if (entry.value > bestCount) {
        best = entry.key;
        bestCount = entry.value;
      }
    }
    return best;
  }
}
