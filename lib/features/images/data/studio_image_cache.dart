import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/content/message_image_loader.dart';

/// Display tiers for studio images so galleries, details, and zoom fetch and
/// decode only the resolution needed.
enum ImageDisplayVariant {
  /// Square cropped thumbnail for grids and compact list rows.
  thumbnail(decodeWidth: 540, decodeHeight: 540, byteLimit: 8 * 1024 * 1024),

  /// Aspect-ratio-preserving high-resolution preview for detail pages and cards.
  detail(decodeWidth: 1440, decodeHeight: 1440, byteLimit: 32 * 1024 * 1024),

  /// Full original asset for pinch-to-zoom inspection.
  original(decodeWidth: 2880, decodeHeight: 2880, byteLimit: 32 * 1024 * 1024);

  const ImageDisplayVariant({
    required this.decodeWidth,
    required this.decodeHeight,
    required this.byteLimit,
  });

  final int decodeWidth;
  final int decodeHeight;
  final int byteLimit;
}

final _optimizableRasterExtension = RegExp(
  r'\.(?:png|jpe?g|webp|bmp)$',
  caseSensitive: false,
);

/// Whether [uri] points to a public Qiniu image that supports `imageView2`.
bool isQiniuOptimizableUri(Uri uri) {
  if ((uri.scheme != 'https' && uri.scheme != 'http') ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.query.isNotEmpty ||
      uri.fragment.isNotEmpty) {
    return false;
  }
  final host = uri.host.toLowerCase();
  if (host == 'localhost' || host == '127.0.0.1' || host == '::1') {
    return false;
  }
  final isQiniuHost =
      host.contains('qiniu') ||
      host.endsWith('.qiniucdn.com') ||
      host.endsWith('.clouddn.com') ||
      host.endsWith('.qnssl.com') ||
      host.endsWith('.qiniucs.com');
  if (!isQiniuHost) return false;
  final lowerPath = uri.path.toLowerCase();
  if (_optimizableRasterExtension.hasMatch(lowerPath)) return true;
  final lastSegment = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
  return !lastSegment.contains('.') && lowerPath.startsWith('/images/qwen/');
}

/// Returns the canonical CDN delivery URL for [uri] at [variant].
///
/// Uses a fixed parameter order so CDN edge nodes share a single cache entry
/// across all views requesting the same variant. Non-Qiniu or already-queried
/// URLs are returned unchanged.
Uri studioImageVariantUri(Uri uri, ImageDisplayVariant variant) {
  if (variant == ImageDisplayVariant.original || !isQiniuOptimizableUri(uri)) {
    return uri;
  }
  final query = switch (variant) {
    ImageDisplayVariant.thumbnail =>
      'imageView2/1/w/540/h/540/format/webp/q/80',
    ImageDisplayVariant.detail => 'imageView2/2/w/1440/h/1440/format/webp/q/85',
    ImageDisplayVariant.original => '',
  };
  return uri.replace(query: query);
}

/// Pooled HTTP + memory + persistent disk cache for studio images.
class StudioImageCache {
  StudioImageCache({
    Future<Directory?> Function()? cacheDirectoryProvider,
    this.maxConcurrentDownloads = 6,
    this.maxMemoryBytes = 16 * 1024 * 1024,
    this.maxMemoryEntries = 120,
    this.maxDiskBytes = 80 * 1024 * 1024,
    this.maxDiskFiles = 250,
    this.requestTimeout = const Duration(seconds: 20),
  }) : _cacheDirectoryProvider =
           cacheDirectoryProvider ?? _defaultCacheDirectory;

  static final StudioImageCache instance = StudioImageCache();

  static const _channel = MethodChannel('agent_voice/image_cache');

  final Future<Directory?> Function() _cacheDirectoryProvider;
  final int maxConcurrentDownloads;
  final int maxMemoryBytes;
  final int maxMemoryEntries;
  final int maxDiskBytes;
  final int maxDiskFiles;
  final Duration requestTimeout;

  final LinkedHashMap<Uri, Uint8List> _memoryBytes =
      LinkedHashMap<Uri, Uint8List>();
  int _currentMemoryBytes = 0;

  final Map<Uri, Future<Uint8List>> _inFlight = {};
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();
  int _activeDownloads = 0;

  HttpClient? _client;
  HttpOverrides? _clientOverrides;
  Future<Directory?>? _diskDirectoryFuture;
  int _diskWritesSincePrune = 0;
  int _tempWriteCounter = 0;
  bool _pruning = false;

  static Future<Directory?> _defaultCacheDirectory() async {
    try {
      final path = await _channel.invokeMethod<String>('directory');
      if (path == null || path.trim().isEmpty) return null;
      final directory = Directory(path);
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }
      return directory;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Synchronously peeks cached bytes in memory without touching disk/network.
  Uint8List? peekMemory(Uri uri) => _memoryBytes[uri];

  /// Loads image bytes for [uri], checking memory cache, disk cache, and a
  /// pooled keep-alive HTTP client with concurrency limiting and in-flight
  /// deduplication.
  ///
  /// When [fallbackUri] is provided and distinct from [uri], non-network
  /// format/HTTP failures (such as a bucket without image processing enabled)
  /// transparently fall back to [fallbackUri].
  Future<Uint8List> load(
    Uri uri, {
    Uri? fallbackUri,
    int byteLimit = 32 * 1024 * 1024,
  }) async {
    try {
      return await _loadSingle(uri, byteLimit: byteLimit);
    } on FormatException {
      if (fallbackUri != null && fallbackUri != uri) {
        return _loadSingle(fallbackUri, byteLimit: 32 * 1024 * 1024);
      }
      rethrow;
    }
  }

  Future<Uint8List> _loadSingle(Uri uri, {required int byteLimit}) {
    final memHit = _touchMemory(uri);
    if (memHit != null && memHit.length <= byteLimit) {
      return SynchronousFuture<Uint8List>(memHit);
    }
    final existing = _inFlight[uri];
    if (existing != null) return existing;

    late final Future<Uint8List> future;
    future = () async {
      try {
        return await _fetchAndCache(uri, byteLimit: byteLimit);
      } finally {
        if (identical(_inFlight[uri], future)) {
          _inFlight.remove(uri);
        }
      }
    }();
    _inFlight[uri] = future;
    return future;
  }

  Future<Uint8List> _fetchAndCache(Uri uri, {required int byteLimit}) async {
    final diskBytes = await _readDisk(uri, byteLimit: byteLimit);
    if (diskBytes != null) {
      _putMemory(uri, diskBytes);
      return diskBytes;
    }

    await _acquireDownloadSlot();
    try {
      final client = _sharedHttpClient();
      final bytes = await MessageImageLoader(byteLimit: byteLimit)
          .loadWithClient(client, uri, timeout: requestTimeout);
      _putMemory(uri, bytes);
      unawaited(_writeDisk(uri, bytes));
      return bytes;
    } finally {
      _releaseDownloadSlot();
    }
  }

  /// Removes [uri] (and optional [fallbackUri]) from both memory and disk.
  Future<void> evict(Uri uri, {Uri? fallbackUri}) async {
    _removeMemory(uri);
    await _deleteDisk(uri);
    if (fallbackUri != null && fallbackUri != uri) {
      _removeMemory(fallbackUri);
      await _deleteDisk(fallbackUri);
    }
  }

  /// Clears in-memory state and closes the pooled HTTP client (for tests).
  @visibleForTesting
  void resetForTest() {
    _memoryBytes.clear();
    _currentMemoryBytes = 0;
    _inFlight.clear();
    _client?.close(force: true);
    _client = null;
    _clientOverrides = null;
    _diskDirectoryFuture = null;
    _diskWritesSincePrune = 0;
  }

  HttpClient _sharedHttpClient() {
    final currentOverrides = HttpOverrides.current;
    if (_client == null || !identical(_clientOverrides, currentOverrides)) {
      _client?.close();
      _client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 10)
        ..idleTimeout = const Duration(seconds: 15)
        ..maxConnectionsPerHost = maxConcurrentDownloads;
      _clientOverrides = currentOverrides;
    }
    return _client!;
  }

  Future<void> _acquireDownloadSlot() async {
    if (_activeDownloads < maxConcurrentDownloads) {
      _activeDownloads++;
      return;
    }
    final waiter = Completer<void>();
    _waiters.addLast(waiter);
    await waiter.future;
  }

  void _releaseDownloadSlot() {
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete();
    } else if (_activeDownloads > 0) {
      _activeDownloads--;
    }
  }

  Uint8List? _touchMemory(Uri uri) {
    final bytes = _memoryBytes.remove(uri);
    if (bytes != null) {
      _memoryBytes[uri] = bytes;
    }
    return bytes;
  }

  void _putMemory(Uri uri, Uint8List bytes) {
    if (bytes.length > maxMemoryBytes) return;
    _removeMemory(uri);
    _memoryBytes[uri] = bytes;
    _currentMemoryBytes += bytes.length;
    while (_memoryBytes.length > maxMemoryEntries ||
        _currentMemoryBytes > maxMemoryBytes) {
      final oldestKey = _memoryBytes.keys.first;
      final removed = _memoryBytes.remove(oldestKey);
      if (removed != null) _currentMemoryBytes -= removed.length;
    }
  }

  void _removeMemory(Uri uri) {
    final removed = _memoryBytes.remove(uri);
    if (removed != null) _currentMemoryBytes -= removed.length;
  }

  Future<Directory?> _diskDirectory() =>
      _diskDirectoryFuture ??= _cacheDirectoryProvider();

  Future<File?> _diskFile(Uri uri) async {
    final dir = await _diskDirectory();
    if (dir == null) return null;
    final key = _cacheKey(uri.toString());
    return File('${dir.path}${Platform.pathSeparator}$key.img');
  }

  Future<Uint8List?> _readDisk(Uri uri, {required int byteLimit}) async {
    try {
      final file = await _diskFile(uri);
      if (file == null || !await file.exists()) return null;
      final length = await file.length();
      if (length <= 0 || length > byteLimit) {
        unawaited(_safeDelete(file));
        return null;
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > byteLimit ||
          !MessageImageLoader.isSupportedRaster(bytes)) {
        unawaited(_safeDelete(file));
        return null;
      }
      // Best-effort mtime refresh so LRU eviction keeps recently viewed tiles.
      unawaited(file.setLastModified(DateTime.now()).catchError((_) => file));
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeDisk(Uri uri, Uint8List bytes) async {
    if (bytes.length > maxDiskBytes) return;
    try {
      final file = await _diskFile(uri);
      if (file == null) return;
      final dir = file.parent;
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final temp = File('${file.path}.${++_tempWriteCounter}.tmp');
      try {
        await temp.writeAsBytes(bytes, flush: false);
        await temp.rename(file.path);
      } catch (_) {
        await _safeDelete(temp);
        return;
      }
      if (++_diskWritesSincePrune >= 20) {
        _diskWritesSincePrune = 0;
        unawaited(_pruneDisk(dir));
      }
    } catch (_) {
      // Disk caching is best-effort and must never fail image rendering.
    }
  }

  Future<void> _deleteDisk(Uri uri) async {
    try {
      final file = await _diskFile(uri);
      if (file != null) await _safeDelete(file);
    } catch (_) {
      // Ignore cleanup failures.
    }
  }

  Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Ignore deletion races.
    }
  }

  Future<void> _pruneDisk(Directory dir) async {
    if (_pruning) return;
    _pruning = true;
    try {
      final entries = <(File, int, DateTime)>[];
      var totalBytes = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final stat = await entity.stat();
        if (entity.path.endsWith('.tmp')) {
          if (DateTime.now().difference(stat.modified) >
              const Duration(minutes: 5)) {
            await _safeDelete(entity);
          }
          continue;
        }
        entries.add((entity, stat.size, stat.modified));
        totalBytes += stat.size;
      }
      if (entries.length <= maxDiskFiles && totalBytes <= maxDiskBytes) {
        return;
      }
      entries.sort((a, b) => a.$3.compareTo(b.$3));
      final targetFiles = (maxDiskFiles * 3) ~/ 4;
      final targetBytes = (maxDiskBytes * 3) ~/ 4;
      var remainingFiles = entries.length;
      for (final (file, size, _) in entries) {
        if (remainingFiles <= targetFiles && totalBytes <= targetBytes) break;
        await _safeDelete(file);
        remainingFiles--;
        totalBytes -= size;
      }
    } catch (_) {
      // Best-effort maintenance.
    } finally {
      _pruning = false;
    }
  }

  /// Deterministic 128-bit hex key (two independent 64-bit FNV-1a passes +
  /// length mix) safe for filenames without extra dependencies.
  static String _cacheKey(String input) {
    final bytes = utf8.encode(input);
    const mask64 = 0x7fffffffffffffff;
    var h1 = 0x14650fb0739d0383;
    var h2 = 0x6c62272e07bb0142;
    for (var i = 0; i < bytes.length; i++) {
      final b = bytes[i];
      h1 = ((h1 ^ b) * 0x100000001b3) & mask64;
      h2 = ((h2 ^ (b ^ (i & 0xff))) * 0x100000001b3) & mask64;
    }
    h1 = ((h1 ^ bytes.length) * 0x100000001b3) & mask64;
    h2 = ((h2 ^ (bytes.length << 7)) * 0x100000001b3) & mask64;
    return '${h1.toRadixString(16).padLeft(16, '0')}'
        '${h2.toRadixString(16).padLeft(16, '0')}';
  }
}
