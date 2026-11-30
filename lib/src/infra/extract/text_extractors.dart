import 'dart:convert';
import 'dart:io';

import 'package:pdfrx/pdfrx.dart' show PdfDocument;
import 'package:private_doc_assistant/src/core/models.dart';
import 'package:private_doc_assistant/src/core/ports.dart';

/// PDF text per page with PDFium (package:pdfrx). Page numbers are the PDF's
/// physical pages (1-based), which is what citations show.
class PdfTextExtractor implements TextExtractor {
  const PdfTextExtractor();

  @override
  bool supports(String fileName) => fileName.toLowerCase().endsWith('.pdf');

  @override
  Future<ExtractedDocument> extract(
    String path, {
    required String fileName,
    void Function(int done, int total)? onProgress,
  }) async {
    final document = await PdfDocument.openFile(path);
    try {
      final pages = <PageText>[];
      final total = document.pages.length;
      for (final page in document.pages) {
        final raw = await page.loadText();
        pages.add(PageText(page.pageNumber, raw?.fullText ?? ''));
        onProgress?.call(page.pageNumber, total);
      }
      return ExtractedDocument(
          fileName: fileName, type: SourceType.pdf, pages: pages);
    } finally {
      await document.dispose();
    }
  }
}

/// .txt / .md notes: one logical page.
class PlainTextExtractor implements TextExtractor {
  const PlainTextExtractor();

  static const List<String> extensions = ['.txt', '.md', '.markdown'];

  @override
  bool supports(String fileName) {
    final lower = fileName.toLowerCase();
    return extensions.any(lower.endsWith);
  }

  @override
  Future<ExtractedDocument> extract(
    String path, {
    required String fileName,
    void Function(int done, int total)? onProgress,
  }) async {
    final bytes = await File(path).readAsBytes();
    final text = const Utf8Decoder(allowMalformed: true).convert(bytes);
    onProgress?.call(1, 1);
    return ExtractedDocument(
      fileName: fileName,
      type: SourceType.fromFileName(fileName),
      pages: [PageText(1, text)],
    );
  }
}

class CompositeTextExtractor implements TextExtractor {
  const CompositeTextExtractor(this.extractors);

  final List<TextExtractor> extractors;

  static const List<String> supportedExtensions = ['pdf', 'txt', 'md', 'markdown'];

  @override
  bool supports(String fileName) => extractors.any((e) => e.supports(fileName));

  @override
  Future<ExtractedDocument> extract(
    String path, {
    required String fileName,
    void Function(int done, int total)? onProgress,
  }) {
    for (final e in extractors) {
      if (e.supports(fileName)) {
        return e.extract(path, fileName: fileName, onProgress: onProgress);
      }
    }
    throw UnsupportedError('Unsupported file type: $fileName');
  }
}
