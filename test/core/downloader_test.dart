import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:private_doc_assistant/src/core/download/model_catalog.dart';
import 'package:private_doc_assistant/src/core/download/model_downloader.dart';

/// In-memory HTTP server: one redirect, Range support, optional failures.
class FakeServer implements HttpTransport {
  FakeServer(this.data);

  final Uint8List data;
  final List<Map<String, String>> requests = [];

  /// Abort the body after this many bytes (once), simulating a dropped
  /// connection.
  int? dropAfter;

  /// Answer 200 with the full body even when a Range is requested.
  bool ignoreRange = false;

  /// Serve these bytes instead of [data] (checksum-mismatch test).
  Uint8List? corrupt;

  static final Uri cdn = Uri.parse('https://cdn.example/blob');

  @override
  Future<TransportResponse> get(Uri url,
      {Map<String, String> headers = const {}}) async {
    requests.add({'url': url.toString(), ...headers});
    if (url.host == 'models.example') {
      return TransportResponse(
        statusCode: 302,
        headers: {'location': cdn.toString()},
        body: const Stream.empty(),
      );
    }
    final bytes = corrupt ?? data;
    var start = 0;
    final range = headers['range'];
    if (range != null && !ignoreRange) {
      start = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)![1]!);
    }
    final payload = bytes.sublist(start);
    final drop = dropAfter;
    dropAfter = null;
    return TransportResponse(
      statusCode: start > 0 ? 206 : 200,
      headers: {
        if (start > 0) 'content-range': 'bytes $start-${bytes.length - 1}/${bytes.length}',
      },
      body: _chunks(payload, drop),
    );
  }

  static Stream<List<int>> _chunks(Uint8List payload, int? dropAfter) async* {
    const size = 1000;
    var sent = 0;
    for (var i = 0; i < payload.length; i += size) {
      final end = i + size < payload.length ? i + size : payload.length;
      if (dropAfter != null && sent >= dropAfter) {
        throw const SocketException('connection reset');
      }
      yield payload.sublist(i, end);
      sent = end;
    }
  }
}

ModelSpec specFor(Uint8List data, {String? sha}) => ModelSpec(
      id: 'test-model',
      displayName: 'Test',
      role: ModelRole.embedder,
      fileName: 'model.gguf',
      url: 'https://models.example/model.gguf',
      sizeBytes: data.length,
      sha256: sha ?? sha256.convert(data).toString(),
      license: 'test',
    );

void main() {
  late Directory dir;
  late Uint8List data;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dl_test');
    data = Uint8List.fromList([for (var i = 0; i < 10500; i++) (i * 7) % 256]);
  });

  tearDown(() => dir.delete(recursive: true));

  ModelDownloader downloader(FakeServer server) => ModelDownloader(
        directory: dir.path,
        transport: server,
        progressInterval: Duration.zero,
        hasher: sha256OfFile, // no isolate needed for 10 KB
      );

  test('downloads through a redirect, verifies and installs', () async {
    final server = FakeServer(data);
    final dl = downloader(server);
    final spec = specFor(data);
    final events = await dl.download(spec).toList();
    expect(events.map((e) => e.phase), containsAllInOrder([
      DownloadPhase.connecting,
      DownloadPhase.downloading,
      DownloadPhase.verifying,
      DownloadPhase.done,
    ]));
    expect(await File(dl.pathFor(spec)).readAsBytes(), data);
    expect(await dl.isInstalled(spec), isTrue);
    expect(await File(dl.partPathFor(spec)).exists(), isFalse);
    expect(server.requests.map((r) => r['url']),
        ['https://models.example/model.gguf', FakeServer.cdn.toString()]);

    // Second call is a no-op.
    final again = await dl.download(spec).toList();
    expect(again.single.phase, DownloadPhase.done);
    expect(server.requests, hasLength(2));
  });

  test('resumes with a Range request after a dropped connection', () async {
    final server = FakeServer(data)..dropAfter = 4000;
    final dl = downloader(server);
    final spec = specFor(data);

    await expectLater(dl.download(spec).toList(), throwsA(isA<SocketException>()));
    final partial = await dl.partialBytes(spec);
    expect(partial, 4000);

    await dl.download(spec).toList();
    expect(await dl.isInstalled(spec), isTrue);
    expect(await File(dl.pathFor(spec)).readAsBytes(), data);
    // Both hops of the resumed attempt carried the Range header.
    expect(server.requests.last['range'], 'bytes=4000-');
    expect(server.requests[server.requests.length - 2]['range'], 'bytes=4000-');
  });

  test('restarts cleanly when the server ignores Range', () async {
    final server = FakeServer(data)..dropAfter = 3000;
    final dl = downloader(server);
    final spec = specFor(data);
    await expectLater(dl.download(spec).toList(), throwsA(isA<SocketException>()));
    server.ignoreRange = true;
    await dl.download(spec).toList();
    expect(await File(dl.pathFor(spec)).readAsBytes(), data);
  });

  test('checksum mismatch deletes the file and reports it', () async {
    final server = FakeServer(data)
      ..corrupt = (Uint8List.fromList(data)..[5] = 0xFF ^ data[5]);
    final dl = downloader(server);
    final spec = specFor(data);
    await expectLater(
        dl.download(spec).toList(), throwsA(isA<ChecksumMismatchException>()));
    expect(await dl.isInstalled(spec), isFalse);
    expect(await dl.partialBytes(spec), 0);
  });

  test('pausing keeps the partial file for later', () async {
    final server = FakeServer(data);
    final dl = downloader(server);
    final spec = specFor(data);
    final token = CancelToken();
    final seen = <DownloadProgress>[];
    await expectLater(
      dl.download(spec, cancelToken: token).map((p) {
        seen.add(p);
        if (p.phase == DownloadPhase.downloading && p.received >= 2000) {
          token.cancel();
        }
        return p;
      }).toList(),
      throwsA(isA<DownloadCancelledException>()),
    );
    final partial = await dl.partialBytes(spec);
    expect(partial, greaterThanOrEqualTo(2000));
    expect(partial, lessThan(data.length));
    await dl.download(spec).toList();
    expect(await dl.isInstalled(spec), isTrue);
  });

  test('cancelling while redirecting drains response and skips next hop',
      () async {
    final token = CancelToken();
    var drained = false;
    final transport = _CallbackTransport((url) async {
      token.cancel();
      return TransportResponse(
        statusCode: 302,
        headers: {'location': FakeServer.cdn.toString()},
        body: Stream<List<int>>.fromIterable([
          [1, 2, 3],
        ]).map((chunk) {
          drained = true;
          return chunk;
        }),
      );
    });
    final dl = ModelDownloader(
      directory: dir.path,
      transport: transport,
      progressInterval: Duration.zero,
      hasher: sha256OfFile,
    );
    await expectLater(
      dl.download(specFor(data), cancelToken: token).toList(),
      throwsA(isA<DownloadCancelledException>()),
    );
    expect(transport.calls, 1);
    expect(drained, isTrue);
  });

  test('Content-Range parsing', () {
    expect(parseContentRangeStart('bytes 100-199/1000'), 100);
    expect(parseContentRangeStart(null), isNull);
    expect(parseContentRangeStart('garbage'), isNull);
  });

  test('catalog entries are well-formed', () {
    for (final spec in [...ModelCatalog.llms, ...ModelCatalog.embedders]) {
      expect(spec.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(spec.url, startsWith('https://huggingface.co/'));
      expect(spec.url, endsWith(spec.fileName));
      expect(spec.sizeBytes, greaterThan(1000000));
    }
    expect(ModelCatalog.llmById('nope'), ModelCatalog.gemma3);
  });

  test('sha256OfFileInIsolate does not capture unsendable caller state',
      () async {
    final file = File('${dir.path}/sample.bin');
    await file.writeAsBytes(data);
    final holder = _UnsendableCaller();
    try {
      expect(
        await holder.hash(file.path),
        sha256.convert(data).toString(),
      );
    } finally {
      holder.port.close();
    }
  });
}

class _UnsendableCaller {
  final ReceivePort port = ReceivePort();

  Future<String> hash(String path) => sha256OfFileInIsolate(path);
}

class _CallbackTransport implements HttpTransport {
  _CallbackTransport(this._handler);

  final Future<TransportResponse> Function(Uri url) _handler;
  int calls = 0;

  @override
  Future<TransportResponse> get(Uri url,
      {Map<String, String> headers = const {}}) {
    calls++;
    return _handler(url);
  }
}
