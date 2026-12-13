import 'dart:convert';

/// One labelled retrieval question: where the answer lives.
class EvalQuestion {
  const EvalQuestion({
    required this.id,
    required this.question,
    required this.docFileName,
    required this.page,
  });

  final String id;
  final String question;

  /// File name of the document that answers it, e.g. "manual.pdf".
  final String docFileName;

  /// 1-based page that contains the answer (1 for plain-text notes).
  final int page;
}

class EvalSetFormatException implements Exception {
  const EvalSetFormatException(this.message);

  final String message;

  @override
  String toString() => 'EvalSetFormatException: $message';
}

/// Parses an eval set from a JSON array or JSON Lines.
///
/// Each item: `{"id": "q01", "question": "...", "doc": "file.pdf", "page": 3}`.
/// `id` is optional; `doc` may also be spelled `document` or `expected_doc`,
/// and `page` may be `expected_page`.
List<EvalQuestion> parseEvalSet(String source) {
  final trimmed = source.trim();
  if (trimmed.isEmpty) {
    throw const EvalSetFormatException('Empty eval set');
  }
  final List<Object?> items;
  if (trimmed.startsWith('[')) {
    final decoded = jsonDecode(trimmed);
    if (decoded is! List) {
      throw const EvalSetFormatException('Expected a JSON array');
    }
    items = decoded;
  } else {
    items = [
      for (final line in const LineSplitter().convert(trimmed))
        if (line.trim().isNotEmpty) jsonDecode(line),
    ];
  }
  final questions = <EvalQuestion>[];
  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    if (item is! Map) {
      throw EvalSetFormatException('Item ${i + 1} is not an object');
    }
    final question = item['question'];
    final doc = item['doc'] ?? item['document'] ?? item['expected_doc'];
    final page = item['page'] ?? item['expected_page'];
    if (question is! String || question.trim().isEmpty) {
      throw EvalSetFormatException('Item ${i + 1}: missing "question"');
    }
    if (doc is! String || doc.trim().isEmpty) {
      throw EvalSetFormatException('Item ${i + 1}: missing "doc"');
    }
    final pageNumber = page is int ? page : int.tryParse('$page');
    if (pageNumber == null || pageNumber < 1) {
      throw EvalSetFormatException('Item ${i + 1}: "page" must be >= 1');
    }
    questions.add(EvalQuestion(
      id: (item['id'] ?? 'q${i + 1}').toString(),
      question: question.trim(),
      docFileName: doc.trim(),
      page: pageNumber,
    ));
  }
  if (questions.isEmpty) {
    throw const EvalSetFormatException('Eval set contains no questions');
  }
  return questions;
}

/// Parses unanswerable questions: a JSON array of strings or of objects
/// with a "question" field.
List<String> parseQuestionList(String source) {
  final decoded = jsonDecode(source);
  if (decoded is! List) {
    throw const EvalSetFormatException('Expected a JSON array');
  }
  return [
    for (final item in decoded)
      if (item is String)
        item
      else if (item is Map && item['question'] is String)
        item['question'] as String,
  ];
}
