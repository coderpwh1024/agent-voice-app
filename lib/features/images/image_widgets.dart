import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/editorial_widgets.dart';
import 'data/image_models.dart';
import 'data/studio_image_cache.dart';

export 'data/studio_image_cache.dart' show ImageDisplayVariant;

String imageStudioDate(DateTime value) {
  final date = value.toLocal();
  return '${date.year}年${date.month}月${date.day}日';
}

Future<void> openImageOriginal(
  BuildContext context,
  ImageTask image, {
  Uri? previewUri,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (context) => Scaffold(
      appBar: AppBar(title: const Text('查看原图')),
      body: SafeArea(
        top: false,
        child: InteractiveViewer(
          maxScale: 4,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: EditorialLayout(
                child: _OriginalImageViewer(
                  uri: previewUri ?? image.resultUri,
                  label: image.displayTitle,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

/// Shows the already-cached detail preview immediately when available, then
/// seamlessly upgrades in place to the full-resolution original for zooming.
class _OriginalImageViewer extends StatefulWidget {
  const _OriginalImageViewer({required this.uri, required this.label});

  final Uri? uri;
  final String label;

  @override
  State<_OriginalImageViewer> createState() => _OriginalImageViewerState();
}

class _OriginalImageViewerState extends State<_OriginalImageViewer> {
  late bool _originalReady;

  @override
  void initState() {
    super.initState();
    _originalReady = _shouldLoadDirectly(widget.uri);
    if (!_originalReady && widget.uri != null) {
      unawaited(_prefetchOriginal(widget.uri!));
    }
  }

  @override
  void didUpdateWidget(_OriginalImageViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uri != widget.uri) {
      _originalReady = _shouldLoadDirectly(widget.uri);
      if (!_originalReady && widget.uri != null) {
        unawaited(_prefetchOriginal(widget.uri!));
      }
    }
  }

  bool _shouldLoadDirectly(Uri? uri) {
    if (uri == null) return true;
    final detailUri = studioImageVariantUri(uri, ImageDisplayVariant.detail);
    if (detailUri == uri) return true;
    return StudioImageCache.instance.peekMemory(uri) != null;
  }

  Future<void> _prefetchOriginal(Uri uri) async {
    try {
      await StudioImageCache.instance.load(
        uri,
        byteLimit: ImageDisplayVariant.original.byteLimit,
      );
      if (mounted && widget.uri == uri && !_originalReady) {
        setState(() => _originalReady = true);
      }
    } catch (_) {
      // Keep the crisp detail preview visible if the raw original fails.
    }
  }

  @override
  Widget build(BuildContext context) => ImagePreview(
    uri: widget.uri,
    label: widget.label,
    variant: _originalReady
        ? ImageDisplayVariant.original
        : ImageDisplayVariant.detail,
    fit: BoxFit.contain,
    showFeedback: true,
  );
}

class ImageArtwork extends StatelessWidget {
  const ImageArtwork({super.key, required this.image, this.previewUri});

  final ImageTask image;
  final Uri? previewUri;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: math.min(520, MediaQuery.sizeOf(context).height * .60),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: ImagePreview(
          uri: previewUri ?? image.resultUri,
          label: image.displayTitle,
          variant: ImageDisplayVariant.detail,
          fit: BoxFit.contain,
          showFeedback: true,
          onOpen: () =>
              openImageOriginal(context, image, previewUri: previewUri),
        ),
      ),
    ),
  );
}

class ImageGalleryTile extends StatelessWidget {
  const ImageGalleryTile({
    super.key,
    required this.title,
    required this.uri,
    required this.metadata,
    required this.onTap,
  });

  final String title;
  final Uri? uri;
  final Widget metadata;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette(context);
    return RepaintBoundary(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: palette.blush,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: palette.border),
              ),
              child: Padding(
                padding: const EdgeInsets.all(1),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: ImagePreview(
                      uri: uri,
                      label: title,
                      variant: ImageDisplayVariant.thumbnail,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            DefaultTextStyle.merge(
              style: Theme.of(context).textTheme.bodySmall!
                  .copyWith(color: palette.muted),
              child: metadata,
            ),
          ],
        ),
      ),
    );
  }
}

class ImagePreview extends StatefulWidget {
  const ImagePreview({
    super.key,
    required this.uri,
    required this.label,
    this.fit = BoxFit.cover,
    this.cacheWidth,
    this.variant = ImageDisplayVariant.detail,
    this.showFeedback = false,
    this.onOpen,
  });

  final Uri? uri;
  final String label;
  final BoxFit fit;
  final int? cacheWidth;
  final ImageDisplayVariant variant;
  final bool showFeedback;
  final VoidCallback? onOpen;

  @override
  State<ImagePreview> createState() => _ImagePreviewState();
}

class _ImagePreviewState extends State<ImagePreview> {
  int _attempt = 0;

  Future<void> _retry(ImageProvider provider) async {
    final uri = widget.uri;
    await provider.evict();
    if (uri != null && widget.cacheWidth == null) {
      final fetchUri = studioImageVariantUri(uri, widget.variant);
      await StudioImageCache.instance.evict(fetchUri, fallbackUri: uri);
    }
    if (mounted && widget.uri == uri) setState(() => _attempt++);
  }

  @override
  Widget build(BuildContext context) {
    final uri = widget.uri;
    final palette = AppPalette(context);
    if (uri == null) {
      return ColoredBox(
        color: palette.blush,
        child: Center(
          child: Icon(Icons.image_outlined, size: 30, color: palette.muted),
        ),
      );
    }
    // Uploads with explicit cacheWidth use the platform decoder so reference
    // formats such as TIFF still work. Studio works use pooled HTTP, disk
    // caching, and sized Qiniu CDN variants when available; non-CDN hosts
    // reuse one 1440px decoded cache entry across gallery, detail, and zoom.
    final width = widget.cacheWidth;
    final fetchUri = studioImageVariantUri(uri, widget.variant);
    final optimized = isQiniuOptimizableUri(uri);
    final decodeWidth = optimized ? widget.variant.decodeWidth : 1440;
    final decodeHeight = optimized ? widget.variant.decodeHeight : 1440;
    final byteLimit = optimized
        ? widget.variant.byteLimit
        : ImageDisplayVariant.original.byteLimit;
    final imageProvider = width != null
        ? ResizeImage(NetworkImage(uri.toString()), width: width)
        : ResizeImage(
            _StudioImage(fetchUri, fallbackUri: uri, byteLimit: byteLimit),
            width: decodeWidth,
            height: decodeHeight,
            policy: ResizeImagePolicy.fit,
          );
    return Image(
      key: ValueKey((uri, _attempt)),
      image: imageProvider,
      fit: widget.fit,
      gaplessPlayback: true,
      semanticLabel: widget.label,
      frameBuilder: (context, image, frame, synchronous) {
        if (!synchronous && frame == null) {
          return _loading(context);
        }
        final open = widget.onOpen;
        final content = open == null
            ? image
            : Tooltip(
                message: '放大图片',
                child: InkWell(onTap: open, child: image),
              );
        if (synchronous || MediaQuery.disableAnimationsOf(context)) {
          return content;
        }
        return _SmoothFadeIn(child: content);
      },
      errorBuilder: (context, error, _) => _feedback(
        context,
        error is TimeoutException ? '图片加载超时' : '图片暂时无法加载',
        onRetry: () => _retry(imageProvider),
      ),
    );
  }

  Widget _loading(BuildContext context) {
    if (widget.showFeedback) {
      return _feedback(context, '正在加载图片…');
    }
    return const _BreathingPlaceholder(label: '正在加载图片…');
  }

  Widget _feedback(
    BuildContext context,
    String label, {
    VoidCallback? onRetry,
  }) {
    final palette = AppPalette(context);
    final icon = Icon(
      onRetry == null ? Icons.image_outlined : Icons.broken_image_outlined,
      size: 24,
      color: palette.accentInk,
    );
    final detailed = widget.showFeedback;
    return ColoredBox(
      color: palette.blush,
      child: detailed
          ? SizedBox(
              width: double.infinity,
              height: 176,
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (onRetry != null ||
                          MediaQuery.disableAnimationsOf(context))
                        icon
                      else
                        const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      const SizedBox(height: 8),
                      Semantics(
                        liveRegion: true,
                        child: Text(label, textAlign: TextAlign.center),
                      ),
                      if (onRetry != null)
                        TextButton(
                          onPressed: onRetry,
                          child: const Text('重新加载图片'),
                        ),
                    ],
                  ),
                ),
              ),
            )
          : Center(
              child: onRetry == null
                  ? Semantics(label: label, child: icon)
                  : IconButton(
                      tooltip: '$label，重新加载图片',
                      onPressed: onRetry,
                      icon: icon,
                    ),
            ),
    );
  }
}

class _SmoothFadeIn extends StatelessWidget {
  const _SmoothFadeIn({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 180),
    curve: Curves.easeOut,
    builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
    child: child,
  );
}

class _BreathingPlaceholder extends StatefulWidget {
  const _BreathingPlaceholder({required this.label});

  final String label;

  @override
  State<_BreathingPlaceholder> createState() => _BreathingPlaceholderState();
}

class _BreathingPlaceholderState extends State<_BreathingPlaceholder>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _controller?.dispose();
      _controller = null;
    } else {
      _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1100),
      )..repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette(context);
    final base = palette.blush;
    final deeper = Color.lerp(palette.blush, palette.border, 0.72)!;
    final controller = _controller;
    if (controller == null) {
      return Semantics(
        label: widget.label,
        child: ColoredBox(
          color: base,
          child: Center(
            child: Icon(Icons.image_outlined, size: 24, color: palette.muted),
          ),
        ),
      );
    }
    return Semantics(
      label: widget.label,
      child: AnimatedBuilder(
        animation: controller,
        builder: (_, child) => ColoredBox(
          color: Color.lerp(
            base,
            deeper,
            Curves.easeInOut.transform(controller.value),
          )!,
          child: child,
        ),
        child: Center(
          child: SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
              strokeWidth: 1.6,
              color: palette.accentInk.withValues(alpha: 0.72),
            ),
          ),
        ),
      ),
    );
  }
}

@immutable
class _StudioImage extends ImageProvider<Uri> {
  const _StudioImage(
    this.fetchUri, {
    required this.fallbackUri,
    required this.byteLimit,
  });

  final Uri fetchUri;
  final Uri fallbackUri;
  final int byteLimit;

  @override
  Future<Uri> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(fetchUri);

  @override
  ImageStreamCompleter loadImage(Uri key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(key, decode), scale: 1);

  Future<ui.Codec> _load(Uri key, ImageDecoderCallback decode) async {
    final bytes = await StudioImageCache.instance.load(
      key,
      fallbackUri: fallbackUri,
      byteLimit: byteLimit,
    );
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is _StudioImage &&
      other.fetchUri == fetchUri &&
      other.fallbackUri == fallbackUri &&
      other.byteLimit == byteLimit;

  @override
  int get hashCode => Object.hash(fetchUri, fallbackUri, byteLimit);
}

class ImageStatusLine extends StatelessWidget {
  const ImageStatusLine({super.key, required this.status});

  final ImageTaskStatus status;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette(context);
    final color = status == ImageTaskStatus.failed
        ? Theme.of(context).colorScheme.error
        : palette.accentInk;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (status.isActive) ...[
          SizedBox.square(
            dimension: 12,
            child: MediaQuery.disableAnimationsOf(context)
                ? Icon(Icons.timelapse, size: 12, color: color)
                : CircularProgressIndicator(strokeWidth: 1.5, color: color),
          ),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            status.label,
            style: TextStyle(color: color, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}

class ImageNotice extends StatelessWidget {
  const ImageNotice({super.key, required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        text,
        style: TextStyle(
          color: Theme.of(context).colorScheme.error,
          height: 1.6,
        ),
      ),
      if (onRetry != null)
        TextButton(onPressed: onRetry, child: const Text('重试')),
    ],
  );
}
