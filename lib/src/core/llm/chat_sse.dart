import 'dart:convert';

class CloudApiException implements Exception {
  const CloudApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Extracts the text delta from one Server-Sent-Events line of an
/// OpenAI-compatible streaming chat completion.
///
/// Returns null for comments, keep-alives, role-only deltas and `[DONE]`.
/// Throws [CloudApiException] when the stream carries an error object.
String? parseChatSseLine(String line) {
  final trimmed = line.trim();
  if (!trimmed.startsWith('data:')) {
    return null;
  }
  final data = trimmed.substring(5).trim();
  if (data.isEmpty || data == '[DONE]') {
    return null;
  }
  final Object? json;
  try {
    json = jsonDecode(data);
  } on FormatException {
    return null;
  }
  if (json is! Map) {
    return null;
  }
  final error = json['error'];
  if (error != null) {
    final message = error is Map ? error['message'] : error;
    throw CloudApiException('Cloud API error: $message');
  }
  final choices = json['choices'];
  if (choices is! List || choices.isEmpty) {
    return null;
  }
  final first = choices.first;
  if (first is! Map) {
    return null;
  }
  final delta = first['delta'];
  if (delta is Map && delta['content'] is String) {
    return delta['content'] as String;
  }
  return null;
}

/// Decodes a byte stream of SSE lines into text deltas.
Stream<String> decodeChatSse(Stream<List<int>> bytes) async* {
  final lines = utf8.decoder.bind(bytes).transform(const LineSplitter());
  await for (final line in lines) {
    if (line.trim() == 'data: [DONE]') {
      return;
    }
    final text = parseChatSseLine(line);
    if (text != null && text.isNotEmpty) {
      yield text;
    }
  }
}
