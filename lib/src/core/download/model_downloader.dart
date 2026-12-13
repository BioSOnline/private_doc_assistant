import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:private_doc_assistant/src/core/download/model_catalog.dart';

/// A minimal HTTP GET abstraction so the downloader can be tested with an
/// in-memory server (see test/fakes/fake_http_transport.dart).
abstract interface class HttpTransport {
  /// Performs a GET without following redirects. Header names are lower-case.
  Future<TransportResponse> get(Uri url, {Map<String, String> headers});
}

class TransportResponse {
  const TransportResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
  });

  final int statusCode;

  /// Lower-case header names.
  final Map<String, String> headers;
  final Stream<List<int>> body;
}

enum DownloadPhase { connecting, downloading, verifying, done }

class DownloadProgress {
  const DownloadProgress(this.phase, this.received, this.total,
      [this.bytesPerSecond = 0]);

  final DownloadPhase phase;
  final int received;
  final int total;
  final double bytesPerSecond;

  double get fraction => total <= 0 ? 0 : (received / total).clamp(0.0, 1.0);
}

class DownloadException implements Exception {
  const DownloadException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ChecksumMismatchException extends DownloadException {
  const ChecksumMismatchException(this.expected, this.actual)
      : super('Checksum mismatch: the downloaded file is corrupt or was '
            'tampered with. It has been deleted; please retry.');

  final String expected;
  final String actual;
}

class DownloadCancelledException extends DownloadException {
  const DownloadCancelledException()
      : super('Download paused. Resume continues where it stopped.');
}

class CancelToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;
}

/// SHA-256 of a file as lower-case hex, streamed so memory stays flat.
Future<String> sha256OfFile(String path) async =>
    (await sha256.bind(File(path).openRead()).first).toString();

/// Runs [sha256OfFile] in a background isolate without capturing caller state.
Future<String> sha256OfFileInIsolate(String path) =>
    Isolate.run(() => sha256OfFile(path));

/// Resumable, checksum-verified model downloads.
///
/// * Bytes go to `<file>.part`. If the app is killed or the network drops,
///   the next call sends `Range: bytes=<partLength>-` and appends, provided
///   the server answers 206 with a matching Content-Range (otherwise it
///   restarts cleanly).
/// * Redirects (Hugging Face -> CDN) are followed manually so the Range
///   header is re-sent on every hop.
/// * When the size matches, the file is hashed in a background isolate and
///   compared with [ModelSpec.sha256]. Only then is it renamed into place,
///   with a `<file>.sha256` marker so later launches skip re-hashing.
class ModelDownloader {
  ModelDownloader({
    required this.directory,
    required this.transport,
    this.maxRedirects = 8,
    this.progressInterval = const Duration(milliseconds: 250),
    Future<String> Function(String path)? hasher,
  }) : _hasher = hasher ?? sha256OfFileInIsolate;

  final String directory;
  final HttpTransport transport;
  final int maxRedirects;
  final Duration progressInterval;
  final Future<String> Function(String path) _hasher;

  String pathFor(ModelSpec spec) => '$directory/${spec.fileName}';

  String partPathFor(ModelSpec spec) => '${pathFor(spec)}.part';

  Future<bool> isInstalled(ModelSpec spec) async {
    final file = File(pathFor(spec));
    final marker = File('${pathFor(spec)}.sha256');
    if (!await file.exists() || !await marker.exists()) {
      return false;
    }
    final recorded = (await marker.readAsString()).trim();
    return recorded == spec.sha256 && await file.length() == spec.sizeBytes;
  }

  /// Bytes already on disk for an unfinished download (0 if none).
  Future<int> partialBytes(ModelSpec spec) async {
    final part = File(partPathFor(spec));
    return await part.exists() ? await part.length() : 0;
  }

  Future<void> delete(ModelSpec spec) async {
    for (final path in [
      pathFor(spec),
      partPathFor(spec),
      '${pathFor(spec)}.sha256',
    ]) {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
    }
  }

  Stream<DownloadProgress> download(
    ModelSpec spec, {
    CancelToken? cancelToken,
  }) async* {
    final total = spec.sizeBytes;
    if (await isInstalled(spec)) {
      yield DownloadProgress(DownloadPhase.done, total, total);
      return;
    }
    await Directory(directory).create(recursive: true);
    final part = File(partPathFor(spec));
    var offset = await part.exists() ? await part.length() : 0;
    if (offset > total) {
      await part.delete();
      offset = 0;
    }

    if (offset < total) {
      yield DownloadProgress(DownloadPhase.connecting, offset, total);
      final response = await _open(Uri.parse(spec.url), offset,
          cancelToken: cancelToken);
      final bool append;
      switch (response.statusCode) {
        case 206:
          final start = parseContentRangeStart(response.headers['content-range']);
          if (start != offset) {
            await response.body.drain<void>();
            throw DownloadException(
                'Server resumed at byte $start instead of $offset.');
          }
          append = true;
        case 200:
          append = false; // Server ignored Range: start over.
          offset = 0;
        case 416:
          await response.body.drain<void>();
          if (await part.exists()) {
            await part.delete();
          }
          throw const DownloadException(
              'Server could not resume; the partial file was discarded. '
              'Please retry.');
        default:
          await response.body.drain<void>();
          throw DownloadException(
              'Download failed: HTTP ${response.statusCode}.');
      }

      final sink =
          part.openWrite(mode: append ? FileMode.append : FileMode.write);
      var received = offset;
      var sessionBytes = 0;
      final watch = Stopwatch()..start();
      var lastEmit = Duration.zero;
      try {
        await for (final data in response.body) {
          if (cancelToken?.isCancelled ?? false) {
            throw const DownloadCancelledException();
          }
          received += data.length;
          sessionBytes += data.length;
          if (received > total) {
            throw const DownloadException(
                'Server sent more data than expected.');
          }
          sink.add(data);
          final now = watch.elapsed;
          if (now - lastEmit >= progressInterval) {
            lastEmit = now;
            final seconds = now.inMicroseconds / 1e6;
            yield DownloadProgress(DownloadPhase.downloading, received, total,
                seconds > 0 ? sessionBytes / seconds : 0);
          }
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      if (received != total) {
        throw DownloadException('Connection closed at $received of $total '
            'bytes. Resume to continue.');
      }
    }

    yield DownloadProgress(DownloadPhase.verifying, total, total);
    final actual = await _hasher(part.path);
    if (actual != spec.sha256) {
      await part.delete();
      throw ChecksumMismatchException(spec.sha256, actual);
    }
    final finalFile = File(pathFor(spec));
    if (await finalFile.exists()) {
      await finalFile.delete();
    }
    await part.rename(finalFile.path);
    await File('${finalFile.path}.sha256').writeAsString(spec.sha256);
    yield DownloadProgress(DownloadPhase.done, total, total);
  }

  Future<TransportResponse> _open(
    Uri url,
    int offset, {
    CancelToken? cancelToken,
  }) async {
    var current = url;
    for (var hop = 0; hop <= maxRedirects; hop++) {
      if (cancelToken?.isCancelled ?? false) {
        throw const DownloadCancelledException();
      }
      final response = await transport.get(current, headers: {
        'accept-encoding': 'identity',
        if (offset > 0) 'range': 'bytes=$offset-',
      });
      if (cancelToken?.isCancelled ?? false) {
        await response.body.drain<void>();
        throw const DownloadCancelledException();
      }
      if (!_isRedirect(response.statusCode)) {
        return response;
      }
      await response.body.drain<void>();
      final location = response.headers['location'];
      if (location == null) {
        throw const DownloadException('Redirect without a Location header.');
      }
      current = current.resolve(location);
    }
    throw const DownloadException('Too many redirects.');
  }

  static bool _isRedirect(int status) =>
      status == 301 ||
      status == 302 ||
      status == 303 ||
      status == 307 ||
      status == 308;
}

/// Parses the first byte offset from "bytes 100-199/1000"; null if absent.
int? parseContentRangeStart(String? header) {
  if (header == null) {
    return null;
  }
  final match = RegExp(r'bytes\s+(\d+)-').firstMatch(header);
  return match == null ? null : int.parse(match[1]!);
}
