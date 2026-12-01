import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart'
    show FlutterSecureStorage;
import 'package:private_doc_assistant/src/core/download/model_downloader.dart';
import 'package:private_doc_assistant/src/core/ports.dart';
import 'package:private_doc_assistant/src/core/settings/app_settings.dart';

/// Process memory via dart:io. On Android and iOS this is the whole app
/// process, so it includes llama.cpp's native allocations and the mmapped
/// model pages that are resident. See docs/MEASURING.md for how this
/// relates to Android PSS and iOS phys_footprint.
class ProcessMemoryProbe implements MemoryProbe {
  const ProcessMemoryProbe();

  @override
  int currentRss() => ProcessInfo.currentRss;

  @override
  int maxRss() => ProcessInfo.maxRss;
}

/// dart:io implementation of [HttpTransport] (no automatic redirects).
class IoHttpTransport implements HttpTransport {
  IoHttpTransport([HttpClient? client])
      : _client = client ??
            (HttpClient()
              ..connectionTimeout = const Duration(seconds: 20)
              ..userAgent = 'private-doc-assistant/1.0');

  final HttpClient _client;

  static const List<String> _keptHeaders = [
    'location',
    'content-range',
    'content-length',
    'etag',
  ];

  @override
  Future<TransportResponse> get(
    Uri url, {
    Map<String, String> headers = const {},
  }) async {
    final request = await _client.getUrl(url);
    request.followRedirects = false;
    for (final entry in headers.entries) {
      request.headers.set(entry.key, entry.value);
    }
    final response = await request.close();
    final kept = <String, String>{};
    for (final name in _keptHeaders) {
      final values = response.headers[name];
      if (values != null && values.isNotEmpty) {
        kept[name] = values.join(',');
      }
    }
    return TransportResponse(
      statusCode: response.statusCode,
      headers: kept,
      body: response,
    );
  }
}

/// Keeps the cloud API key in the iOS Keychain / Android Keystore-backed
/// storage, never in the SQLite database or in logs.
class SecureSecretStore implements SecretStore {
  const SecureSecretStore([this._storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage _storage;
  static const String _apiKeyKey = 'cloud_api_key';

  @override
  Future<String?> readApiKey() => _storage.read(key: _apiKeyKey);

  @override
  Future<void> writeApiKey(String? value) {
    if (value == null || value.trim().isEmpty) {
      return _storage.delete(key: _apiKeyKey);
    }
    return _storage.write(key: _apiKeyKey, value: value.trim());
  }
}
