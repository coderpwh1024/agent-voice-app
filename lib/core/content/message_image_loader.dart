import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'message_content.dart';

class MessageImageLoader {
  MessageImageLoader({this.byteLimit = maxBytes});

  static const maxBytes = 8 * 1024 * 1024;
  final int byteLimit;
  HttpClient? _client;

  static bool isSupportedRaster(Uint8List bytes) =>
      bytes.length >= 12 &&
      ((bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) ||
          (bytes[0] == 0x89 &&
              bytes[1] == 0x50 &&
              bytes[2] == 0x4e &&
              bytes[3] == 0x47) ||
          (bytes[0] == 0x47 &&
              bytes[1] == 0x49 &&
              bytes[2] == 0x46 &&
              bytes[3] == 0x38 &&
              (bytes[4] == 0x37 || bytes[4] == 0x39) &&
              bytes[5] == 0x61) ||
          (bytes[0] == 0x52 &&
              bytes[1] == 0x49 &&
              bytes[2] == 0x46 &&
              bytes[3] == 0x46 &&
              bytes[8] == 0x57 &&
              bytes[9] == 0x45 &&
              bytes[10] == 0x42 &&
              bytes[11] == 0x50) ||
          (bytes[0] == 0x42 && bytes[1] == 0x4d));

  Future<Uint8List> load(Uri uri) async {
    if (messageUri(uri.toString(), baseUrl: uri.toString()) == null) {
      throw const FormatException('图片地址不可用');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    _client = client;
    try {
      return await _read(client, uri).timeout(const Duration(seconds: 15));
    } finally {
      client.close(force: true);
      if (identical(_client, client)) _client = null;
    }
  }

  /// Loads and validates a raster image using a caller-owned pooled [client].
  Future<Uint8List> loadWithClient(
    HttpClient client,
    Uri uri, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (messageUri(uri.toString(), baseUrl: uri.toString()) == null) {
      throw const FormatException('图片地址不可用');
    }
    HttpClientRequest? activeRequest;
    var timedOut = false;
    try {
      return await _read(
        client,
        uri,
        discardUnusedBody: true,
        onRequest: (request) {
          activeRequest = request;
          if (timedOut) {
            request.abort();
            throw TimeoutException('图片加载超时', timeout);
          }
        },
      ).timeout(
        timeout,
        onTimeout: () {
          timedOut = true;
          activeRequest?.abort();
          throw TimeoutException('图片加载超时', timeout);
        },
      );
    } finally {
      activeRequest = null;
    }
  }

  Future<Uint8List> _read(
    HttpClient client,
    Uri uri, {
    bool discardUnusedBody = false,
    void Function(HttpClientRequest request)? onRequest,
  }) async {
    for (var redirects = 0; redirects <= 3; redirects++) {
      final request = await client.getUrl(uri);
      onRequest?.call(request);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'image/webp,image/*');
      final response = await request.close();
      if (response.isRedirect) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        final next = location == null
            ? null
            : messageUri(uri.resolve(location).toString(), baseUrl: uri.origin);
        if (next == null) {
          if (discardUnusedBody) unawaited(_discardResponse(response));
          throw const FormatException('图片地址不可用');
        }
        await _discardResponse(response);
        uri = next;
        continue;
      }
      if (response.statusCode != 200) {
        if (discardUnusedBody) unawaited(_discardResponse(response));
        throw const FormatException('图片暂不可用');
      }
      if (response.contentLength > byteLimit) {
        if (discardUnusedBody) unawaited(_discardResponse(response));
        throw const FormatException('图片超过大小限制');
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (builder.length + chunk.length > byteLimit) {
          throw const FormatException('图片超过大小限制');
        }
        builder.add(chunk);
      }
      final bytes = builder.takeBytes();
      if (!isSupportedRaster(bytes)) {
        throw const FormatException('此资源可通过链接查看');
      }
      return bytes;
    }
    throw const FormatException('图片跳转次数过多');
  }

  Future<void> _discardResponse(HttpClientResponse response) async {
    try {
      await response.listen((_) {}).cancel();
    } catch (_) {
      // Ignore transport errors while discarding unused error/redirect bodies.
    }
  }

  void close() => _client?.close(force: true);
}
