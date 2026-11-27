import 'package:flutter_test/flutter_test.dart';
import 'package:private_doc_assistant/src/core/models.dart';
import 'package:private_doc_assistant/src/core/text/chunker.dart';
import 'package:private_doc_assistant/src/core/text/text_cleaner.dart';
import 'package:private_doc_assistant/src/core/text/tokenizer.dart';

String words(String prefix, int n) =>
    [for (var i = 1; i <= n; i++) '$prefix$i'].join(' ');

void main() {
  group('Chunker', () {
    const small = Chunker(
      config: ChunkerConfig(chunkSizeWords: 10, overlapWords: 3, minChunkWords: 3),
    );

    test('windows overlap and remember page ranges across page breaks', () {
      final chunks = small.chunk([
        PageText(1, words('a', 12)),
        PageText(2, words('b', 8)),
        const PageText(3, '   '), // blank page is skipped
        PageText(4, words('c', 5)),
      ]);

      expect(chunks, hasLength(3));
      expect(chunks[0].text, 'a1 a2 a3 a4 a5 a6 a7 a8 a9 a10');
      expect([chunks[0].pageStart, chunks[0].pageEnd], [1, 1]);

      expect(chunks[1].text, 'a8 a9 a10 a11 a12 b1 b2 b3 b4 b5');
      expect([chunks[1].pageStart, chunks[1].pageEnd], [1, 2]);
      expect(chunks[1].primaryPage, 1); // 5 words from p1 vs 5 from p2: tie -> earlier

      // Last window would leave 1 word (< minChunkWords), so it is absorbed.
      expect(chunks[2].text, 'b3 b4 b5 b6 b7 b8 c1 c2 c3 c4 c5');
      expect([chunks[2].pageStart, chunks[2].pageEnd], [2, 4]);
      expect(chunks[2].primaryPage, 2);
      expect([chunks[2].startWord, chunks[2].endWord], [14, 25]);
      expect([for (final c in chunks) c.ordinal], [0, 1, 2]);
    });

    test('consecutive chunks share exactly overlapWords words', () {
      const chunker = Chunker(
        config: ChunkerConfig(chunkSizeWords: 10, overlapWords: 2, minChunkWords: 5),
      );
      final chunks = chunker.chunk([PageText(1, words('w', 23))]);
      expect([for (final c in chunks) [c.startWord, c.endWord]], [
        [0, 10],
        [8, 18],
        [16, 23],
      ]);
      final first = chunks[0].text.split(' ');
      final second = chunks[1].text.split(' ');
      expect(first.sublist(8), second.sublist(0, 2));
    });

    test('single page tie goes to the earlier page', () {
      const chunker = Chunker(
        config: ChunkerConfig(chunkSizeWords: 8, overlapWords: 2, minChunkWords: 0),
      );
      final chunks = chunker.chunk(const [
        PageText(1, 'a b c d'),
        PageText(2, 'e f g h'),
      ]);
      expect(chunks, hasLength(1));
      expect(chunks.single.primaryPage, 1);
      expect(chunks.single.pageEnd, 2);
    });

    test('empty input gives no chunks', () {
      expect(const Chunker().chunk(const [PageText(1, '  \n ')]), isEmpty);
    });

    test('default config keeps chunks near 120 words', () {
      final chunks = const Chunker().chunk([PageText(1, words('x', 1000))]);
      for (final c in chunks.take(chunks.length - 1)) {
        expect(c.wordCount, 120);
      }
      expect(chunks.last.endWord, 1000);
    });
  });

  group('TextCleaner', () {
    test('joins hyphenated line breaks and collapses whitespace', () {
      expect(
        const TextCleaner().clean('informa-\n tion is  here\r\n\u0007x­yz'),
        'information is here xyz',
      );
    });
  });

  group('tokenizer', () {
    test('lower-cases and splits on non-alphanumerics', () {
      expect(tokenize('Error E14: low-water FLOW!'),
          ['error', 'e14', 'low', 'water', 'flow']);
    });

    test('contentTokens drops stop words', () {
      expect(contentTokens('What does heat pump error E14 mean?'),
          ['heat', 'pump', 'error', 'e14', 'mean']);
    });

    test('FTS5 query quotes terms so user input cannot inject operators', () {
      expect(
        buildFtsMatchQuery('What is the E14 error? E14, AND -NEAR(x) col:umn'),
        '"e14" OR "error" OR "near" OR "x" OR "col" OR "umn"',
      );
    });

    test('FTS5 query is null when only stop words remain', () {
      expect(buildFtsMatchQuery('what is it?'), isNull);
      expect(buildFtsMatchQuery(''), isNull);
    });

    test('FTS5 query caps the number of terms', () {
      final q = buildFtsMatchQuery(words('t', 30), maxTerms: 4);
      expect(q, '"t1" OR "t2" OR "t3" OR "t4"');
    });
  });

  test('SourceType from file name', () {
    expect(SourceType.fromFileName('A.PDF'), SourceType.pdf);
    expect(SourceType.fromFileName('notes.md'), SourceType.markdown);
    expect(SourceType.fromFileName('log.txt'), SourceType.text);
  });
}
