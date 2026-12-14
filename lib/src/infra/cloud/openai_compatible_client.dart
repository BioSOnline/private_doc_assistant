import 'dart:convert';
import 'dart:io';

import 'package:private_doc_assistant/src/core/llm/chat_sse.dart';
import 'package:private_doc_assistant/src/core/ports.dart';

/// Optional cloud fallback: any OpenAI-compatible `/chat/completions`
/// endpoint with a user-supplied key. Only constructed when the user has
/// enabled cloud fallback AND saved a key; the router decides when it runs.
class OpenAiCompatibleClient implements TextGenerator {
  OpenAiCompatibleClient({
    required this.baseUrl,
    required this.model,
    required String apiKey,
    HttpClient? httpClient,
  })  : _apiKey = apiKey,
        _client = httpClient ??
            (HttpClient()..connectionTimeout = const Duration(seconds: 20));

  final String baseUrl;
  final String model;
  final String _apiKey;
  final HttpClient _client;
  HttpClientRequest? _request;

  /// Host the data is sent to, shown in the "left device" indicator.
  String get host {
    final parsed = Uri.tryParse(baseUrl);
    return parsed != null && parsed.host.isNotEmpty ? parsed.host : baseUrl;
  }

  @override
  String get name => '$model @ $host';

  @override
  bool get isRemote => true;

  @override
  Stream<String> generate(
    String prompt, {
    GenerationOptions options = const GenerationOptions(),
  }) async* {
    final root = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final request = await _client.postUrl(Uri.parse('$root/chat/completions'));
    _request = request;
    request.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer $_apiKey')
      ..set(HttpHeaders.contentTypeHeader, 'application/json')
      ..set(HttpHeaders.acceptHeader, 'text/event-stream');
    // max_tokens / temperature are omitted on purpose: newer models reject
    // one or the other, and the prompt already asks for a short answer.
    request.add(utf8.encode(jsonEncode({
      'model': model,
      'stream': true,
      'messages': [
        {'role': 'user', 'content': prompt},
      ],
    })));
    try {
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        final body = await utf8.decodeStream(response);
        final snippet = body.length > 300 ? '${body.substring(0, 300)}...' : body;
        throw CloudApiException(
            'Cloud request failed (HTTP ${response.statusCode}): $snippet');
      }
      yield* decodeChatSse(response);
    } finally {
      _request = null;
    }
  }

  @override
  Future<void> cancel() async {
    _request?.abort();
  }

  void close() => _client.close(force: true);
}
