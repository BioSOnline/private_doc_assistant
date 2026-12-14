import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:private_doc_assistant/src/core/llm/chat_sse.dart';
import 'package:private_doc_assistant/src/core/metrics/query_metrics.dart';
import 'package:private_doc_assistant/src/core/rag/routing.dart';
import 'package:private_doc_assistant/src/core/retrieval/retriever.dart';
import 'package:private_doc_assistant/src/core/settings/app_settings.dart';
import 'package:private_doc_assistant/src/infra/cloud/openai_compatible_client.dart';

void main() {
  group('AppSettings', () {
    test('cloud fallback is off by default', () {
      const s = AppSettings();
      expect(s.cloudEnabled, isFalse);
      expect(s.retrievalMode, RetrievalMode.hybrid);
      expect(s.llmSpec.id, 'gemma-3-1b-it-q4_k_m');
    });

    test('round-trips through a string map', () {
      const s = AppSettings(
        llmModelId: 'llama-3.2-1b-instruct-q4_k_m',
        gpuOffload: true,
        retrievalMode: RetrievalMode.keyword,
        topK: 7,
        cloudEnabled: true,
        cloudBaseUrl: 'https://example.com/v1',
        cloudModel: 'm',
        abstainBelow: 0.1,
        cloudBelow: 0.5,
      );
      final back = AppSettings.fromMap(s.toMap());
      expect(back.toMap(), s.toMap());
      expect(back.llmSpec.fileName, 'Llama-3.2-1B-Instruct-Q4_K_M.gguf');
    });

    test('malformed values fall back to defaults and are clamped', () {
      final s = AppSettings.fromMap(const {
        'topK': '99',
        'retrievalMode': 'nonsense',
        'abstainBelow': 'x',
        'cloudBelow': '7',
      });
      expect(s.topK, 10);
      expect(s.retrievalMode, RetrievalMode.hybrid);
      expect(s.abstainBelow, 0.20);
      expect(s.cloudBelow, 1.0);
    });
  });

  group('chat SSE', () {
    test('extracts content deltas and ignores the rest', () {
      expect(
          parseChatSseLine(
              'data: {"choices":[{"delta":{"content":"Hel"}}]}'),
          'Hel');
      expect(parseChatSseLine('data: {"choices":[{"delta":{"role":"assistant"}}]}'),
          isNull);
      expect(parseChatSseLine(': keep-alive'), isNull);
      expect(parseChatSseLine('data: [DONE]'), isNull);
      expect(parseChatSseLine('data: not json'), isNull);
    });

    test('surfaces API errors', () {
      expect(() => parseChatSseLine('data: {"error":{"message":"bad key"}}'),
          throwsA(isA<CloudApiException>()));
    });

    test('decodes a byte stream split mid-line', () async {
      const body = 'data: {"choices":[{"delta":{"content":"Hello"}}]}\n\n'
          'data: {"choices":[{"delta":{"content":" world"}}]}\n\n'
          'data: [DONE]\n\n';
      final bytes = utf8.encode(body);
      final stream = Stream.fromIterable([
        bytes.sublist(0, 20),
        bytes.sublist(20, 70),
        bytes.sublist(70),
      ]);
      expect(await decodeChatSse(stream).join(), 'Hello world');
    });
  });

  group('QueryMetrics', () {
    final m = QueryMetrics(
      at: DateTime.utc(2026, 12, 1),
      route: AnswerRoute.onDevice,
      mode: RetrievalMode.hybrid,
      confidence: 0.7,
      retrievalMs: 40,
      ttftMs: 800,
      decodeMs: 2000,
      promptTokens: 400,
      outputTokens: 41,
      peakRssBytes: 1 << 30,
    );

    test('decode and prefill speeds', () {
      expect(m.tokensPerSecond, 20); // 40 tokens after the first in 2 s
      expect(m.prefillTokensPerSecond, 500); // 400 prompt tokens in 0.8 s
    });

    test('JSON round trip', () {
      final back = QueryMetrics.fromJson(
          (jsonDecode(jsonEncode(m.toJson())) as Map).cast<String, Object?>());
      expect(back.toJson(), m.toJson());
    });

    test('no speed without enough tokens', () {
      final abstained = QueryMetrics(
        at: DateTime.utc(2026),
        route: AnswerRoute.abstain,
        mode: RetrievalMode.hybrid,
        confidence: 0,
        retrievalMs: 10,
      );
      expect(abstained.tokensPerSecond, isNull);
      expect(abstained.prefillTokensPerSecond, isNull);
    });

    test('summary spreads', () {
      final summary = MetricsSummary.from([
        m,
        QueryMetrics(
          at: DateTime.utc(2026),
          route: AnswerRoute.onDevice,
          mode: RetrievalMode.hybrid,
          confidence: 0.9,
          retrievalMs: 60,
          ttftMs: 1200,
          decodeMs: 1000,
          outputTokens: 11,
        ),
      ]);
      expect(summary.tokensPerSecond.median, 15);
      expect(summary.ttftMs.median, 1000);
      expect(summary.retrievalMs.median, 50);
      expect(summary.fullyOnDeviceShare, 1);
      expect(summary.maxQueryPeakRssBytes, 1 << 30);
    });
  });

  test('OpenAiCompatibleClient.host falls back when URL has no host', () {
    final full = OpenAiCompatibleClient(
      baseUrl: 'https://api.example.com/v1',
      model: 'm',
      apiKey: 'k',
    );
    final raw = OpenAiCompatibleClient(
      baseUrl: 'my-local-endpoint',
      model: 'm',
      apiKey: 'k',
    );
    try {
      expect(full.host, 'api.example.com');
      expect(raw.host, 'my-local-endpoint');
    } finally {
      full.close();
      raw.close();
    }
  });
}
