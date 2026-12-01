import 'dart:async';
import 'dart:io';

import 'package:agent_voice_app/features/images/data/studio_image_cache.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/video_image_fixture.dart';

void main() {
  group('Qiniu CDN variant URIs', () {
    test('builds canonical WebP imageView2 variants for Qiniu images', () {
      final original = Uri.parse(
        'https://qiniu.epipe.cn/images/qwen/8f298434-de84-418d-936c-1edd0a773d17.png',
      );
      expect(isQiniuOptimizableUri(original), isTrue);
      expect(
        studioImageVariantUri(
          original,
          ImageDisplayVariant.thumbnail,
        ).toString(),
        'https://qiniu.epipe.cn/images/qwen/8f298434-de84-418d-936c-1edd0a773d17.png'
        '?imageView2/1/w/540/h/540/format/webp/q/80',
      );
      expect(
        studioImageVariantUri(original, ImageDisplayVariant.detail).toString(),
        'https://qiniu.epipe.cn/images/qwen/8f298434-de84-418d-936c-1edd0a773d17.png'
        '?imageView2/2/w/1440/h/1440/format/webp/q/85',
      );
      expect(
        studioImageVariantUri(original, ImageDisplayVariant.original),
        original,
      );
    });

    test(
      'leaves local, non-Qiniu, GIF, credentialed, and queried URIs untouched',
      () {
        final cases = [
          Uri.parse('http://127.0.0.1:8000/art.png'),
          Uri.parse('http://localhost:8000/images/qwen/a.png'),
          Uri.parse('https://storage.example/images/qwen/a.png'),
          Uri.parse('https://qiniu.epipe.cn/images/qwen/anim.gif'),
          Uri.parse('https://qiniu.epipe.cn/images/qwen/a.png?e=123&token=abc'),
          Uri.parse('https://user@qiniu.epipe.cn/images/qwen/a.png'),
        ];
        for (final uri in cases) {
          expect(isQiniuOptimizableUri(uri), isFalse, reason: uri.toString());
          expect(
            studioImageVariantUri(uri, ImageDisplayVariant.thumbnail),
            uri,
          );
          expect(studioImageVariantUri(uri, ImageDisplayVariant.detail), uri);
        }
      },
    );
  });

  group('StudioImageCache', () {
    test('deduplicates concurrent loads, persists to disk, and evicts cleanly', () async {
      final tempDir = await Directory.systemTemp.createTemp('studio_cache_');
      addTearDown(() => tempDir.delete(recursive: true));

      var requests = 0;
      final gate = Completer<void>();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        requests++;
        expect(request.headers.value(HttpHeaders.authorizationHeader), isNull);
        if (!gate.isCompleted) await gate.future;
        request.response.add(videoTestBmp(width: 16, height: 16));
        await request.response.close();
      });

      final uri = Uri.http('127.0.0.1:${server.port}', '/tile.bmp');
      final cache1 = StudioImageCache(
        cacheDirectoryProvider: () async => tempDir,
      );
      addTearDown(cache1.resetForTest);

      // Two simultaneous loads share one in-flight HTTP request.
      final f1 = cache1.load(uri);
      final f2 = cache1.load(uri);
      gate.complete();
      final results = await Future.wait([f1, f2]);
      expect(results[0], videoTestBmp(width: 16, height: 16));
      expect(results[1], results[0]);
      expect(requests, 1);

      // Wait briefly for best-effort atomic disk write to finish.
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // A brand-new cache instance (simulating cold app restart) reads from disk
      // with zero network requests.
      final cache2 = StudioImageCache(
        cacheDirectoryProvider: () async => tempDir,
      );
      addTearDown(cache2.resetForTest);
      final fromDisk = await cache2.load(uri);
      expect(fromDisk, videoTestBmp(width: 16, height: 16));
      expect(requests, 1);

      // Evicting removes both memory and disk entries so next load re-fetches.
      await cache2.evict(uri);
      final refetched = await cache2.load(uri);
      expect(refetched, videoTestBmp(width: 16, height: 16));
      expect(requests, 2);
    });

    test('falls back to original URI when variant returns HTTP 400 and recovers from corrupt disk files', () async {
      final tempDir = await Directory.systemTemp.createTemp('studio_fallback_');
      addTearDown(() => tempDir.delete(recursive: true));

      final requested = <String>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        requested.add(request.uri.toString());
        if (request.uri.query.isNotEmpty) {
          request.response.statusCode = 400;
          request.response.write('imageView2 disabled');
        } else {
          request.response.add(videoTestBmp(width: 12, height: 12));
        }
        await request.response.close();
      });

      final original = Uri.http('127.0.0.1:${server.port}', '/photo.png');
      final variant = original.replace(
        query: 'imageView2/1/w/540/h/540/format/webp/q/80',
      );

      final cache = StudioImageCache(
        cacheDirectoryProvider: () async => tempDir,
      );
      addTearDown(cache.resetForTest);

      final bytes = await cache.load(variant, fallbackUri: original);
      expect(bytes, videoTestBmp(width: 12, height: 12));
      expect(requested, [
        '/photo.png?imageView2/1/w/540/h/540/format/webp/q/80',
        '/photo.png',
      ]);

      // Corrupt every cached file on disk and verify a fresh cache recovers.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      for (final entity in tempDir.listSync()) {
        if (entity is File) {
          await entity.writeAsString('not-an-image-anymore');
        }
      }
      final cache2 = StudioImageCache(
        cacheDirectoryProvider: () async => tempDir,
      );
      addTearDown(cache2.resetForTest);
      final recovered = await cache2.load(original);
      expect(recovered, videoTestBmp(width: 12, height: 12));
      expect(requested.length, 3);
    });

    test(
      'bounds concurrent HTTP downloads to maxConcurrentDownloads',
      () async {
        var active = 0;
        var peak = 0;
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((request) async {
          active++;
          if (active > peak) peak = active;
          await Future<void>.delayed(const Duration(milliseconds: 30));
          active--;
          request.response.add(videoTestBmp());
          await request.response.close();
        });

        final cache = StudioImageCache(
          cacheDirectoryProvider: () async => null,
          maxConcurrentDownloads: 2,
        );
        addTearDown(cache.resetForTest);

        await Future.wait([
          for (var i = 0; i < 6; i++)
            cache.load(Uri.http('127.0.0.1:${server.port}', '/img-$i.bmp')),
        ]);
        expect(peak, lessThanOrEqualTo(2));
      },
    );
  });
}
