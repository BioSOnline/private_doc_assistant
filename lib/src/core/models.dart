/// Value types shared by the core logic. Pure Dart: no Flutter imports, so
/// everything that uses them can be unit-tested with `flutter test` quickly.
library;

/// The kind of file a document was imported from.
enum SourceType {
  pdf,
  text,
  markdown;

  static SourceType fromFileName(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.pdf')) {
      return SourceType.pdf;
    }
    if (lower.endsWith('.md') || lower.endsWith('.markdown')) {
      return SourceType.markdown;
    }
    return SourceType.text;
  }
}

/// Text of one page. Plain-text notes have a single page numbered 1.
class PageText {
  const PageText(this.pageNumber, this.text);

  /// 1-based page number.
  final int pageNumber;
  final String text;
}

/// Output of a [TextExtractor]: the pages of one file.
class ExtractedDocument {
  const ExtractedDocument({
    required this.fileName,
    required this.type,
    required this.pages,
  });

  final String fileName;
  final SourceType type;
  final List<PageText> pages;

  int get pageCount => pages.length;
}

/// A chunk produced by the chunker, before it is stored.
class Chunk {
  const Chunk({
    required this.ordinal,
    required this.text,
    required this.pageStart,
    required this.pageEnd,
    required this.primaryPage,
    required this.startWord,
    required this.endWord,
  });

  /// Position of the chunk within its document (0-based).
  final int ordinal;
  final String text;

  /// First and last page the chunk's words come from (inclusive).
  final int pageStart;
  final int pageEnd;

  /// The page that contributes the most words; used for citations.
  final int primaryPage;

  /// Word offsets into the document's flattened word list ([start, end)).
  final int startWord;
  final int endWord;

  int get wordCount => endWord - startWord;
}

/// A document row as stored in the database.
class DocumentRecord {
  const DocumentRecord({
    required this.id,
    required this.title,
    required this.fileName,
    required this.type,
    required this.pageCount,
    required this.chunkCount,
    required this.sha256,
    required this.importedAt,
  });

  final int id;
  final String title;
  final String fileName;
  final SourceType type;
  final int pageCount;
  final int chunkCount;
  final String sha256;
  final DateTime importedAt;
}

/// A chunk as stored, joined with the fields of its document that
/// retrieval, prompting and citations need.
class StoredChunk {
  const StoredChunk({
    required this.id,
    required this.docId,
    required this.docTitle,
    required this.fileName,
    required this.ordinal,
    required this.text,
    required this.pageStart,
    required this.pageEnd,
    required this.primaryPage,
  });

  final int id;
  final int docId;
  final String docTitle;
  final String fileName;
  final int ordinal;
  final String text;
  final int pageStart;
  final int pageEnd;
  final int primaryPage;

  /// Human-readable page label: "p. 3" or "pp. 3-4".
  String get pageLabel =>
      pageStart == pageEnd ? 'p. $pageStart' : 'pp. $pageStart-$pageEnd';

  bool coversPage(int page) => page >= pageStart && page <= pageEnd;
}

/// One hit from a ranked list: an id plus the score that produced the rank.
class RankedHit {
  const RankedHit(this.id, this.score);

  final int id;
  final double score;

  @override
  String toString() => 'RankedHit($id, ${score.toStringAsFixed(4)})';
}
