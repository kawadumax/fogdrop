import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../providers/native_device_ui_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fogdrop/providers/d1_fogs_provider.dart';
import 'package:fogdrop/providers/fogs_provider.dart';
import 'package:fogdrop/repositories/fog_api_exception.dart';
import 'package:fogdrop/repositories/fog_image_dimensions.dart';
import 'package:fogdrop/repositories/fog_image_compression.dart';

import 'fog_capture_feedback.dart';

/// Decodes a thumbnail near the size it is shown, not at the photo's size.
/// A [BoxFit.cover] box needs the shorter side to fill it, so the longer side
/// may be up to 2.5x the box before an unusually wide photo looks soft.
ImageProvider fogThumbnailImage(
  BuildContext context,
  ImageProvider image,
  double size,
) {
  final pixels = (size * MediaQuery.devicePixelRatioOf(context) * 2.5).round();
  return ResizeImage(
    image,
    width: pixels,
    height: pixels,
    policy: ResizeImagePolicy.fit,
  );
}

/// Photos already downloaded on a paired device, newest last. A card that
/// scrolls back into view reuses them instead of downloading them again.
final _pairedImageBytes = <String, Uint8List>{};
const _pairedImageCacheSize = 32;

Future<Uint8List> _loadPairedImage(
  String path,
  Future<Uint8List> Function(String) load,
) async {
  final cached = _pairedImageBytes.remove(path);
  if (cached != null) return _pairedImageBytes[path] = cached;
  final bytes = await load(path);
  _pairedImageBytes[path] = bytes;
  while (_pairedImageBytes.length > _pairedImageCacheSize) {
    _pairedImageBytes.remove(_pairedImageBytes.keys.first);
  }
  return bytes;
}

const maxFogImages = 4;
const maxFogImageBytes = 4 * 1024 * 1024;
const maxFogImagesTotalBytes = 8 * 1024 * 1024;
// Bound bytes read and pixels decoded separately from the upload limits.
const _maxFogPhotoSourceBytes = 24 * 1024 * 1024;
const _maxFogPhotoSourcePixels = 50 * 1000 * 1000;

Future<List<Uint8List>> pickHostedFogImages(
  List<Uint8List> current, {
  FilePicker? picker,
}) async {
  final result = await (picker ?? FilePicker.platform).pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['png', 'jpg', 'jpeg'],
    allowMultiple: true,
    withData: false,
    withReadStream: true,
  );
  if (result == null || result.files.isEmpty) return current;
  int total = current.fold(0, (size, data) => size + data.length);
  if (result.files.length + current.length > maxFogImages) {
    throw FogApiException(413, 'image_limit');
  }
  final next = [...current];
  for (final file in result.files) {
    final budget = math.min(maxFogImageBytes, maxFogImagesTotalBytes - total);
    final mayCompress =
        supportsFogImageCompression &&
        const {'jpg', 'jpeg'}.contains(file.extension?.toLowerCase());
    final readLimit = mayCompress ? _maxFogPhotoSourceBytes : budget;
    if (budget <= 0 || file.size > readLimit) {
      throw FogApiException(413, 'image_limit');
    }
    final input = file.readStream;
    if (input == null) throw FogApiException(422, 'invalid_image');
    final builder = BytesBuilder(copy: false);
    await for (final chunk in input) {
      if (builder.length + chunk.length > readLimit) {
        throw FogApiException(413, 'image_limit');
      }
      builder.add(chunk);
    }
    var bytes = builder.takeBytes();
    final dimensions = fogImageDimensions(bytes);
    if (dimensions == null || dimensions.width < 1 || dimensions.height < 1) {
      throw FogApiException(422, 'invalid_image');
    }
    final dimensionsTooLarge =
        dimensions.width > maxFogImageDimension ||
        dimensions.height > maxFogImageDimension;
    if (bytes.length > budget || dimensionsTooLarge) {
      final jpeg = bytes[0] == 0xff && bytes[1] == 0xd8;
      if (!mayCompress || !jpeg) {
        if (bytes.length > budget) throw FogApiException(413, 'image_limit');
        throw FogApiException(422, 'invalid_image');
      }
      if (dimensions.width * dimensions.height > _maxFogPhotoSourcePixels) {
        throw FogApiException(422, 'invalid_image');
      }
      Uint8List? compressed;
      try {
        compressed = await compressFogJpeg(bytes, budget);
      } catch (_) {
        throw FogApiException(422, 'invalid_image');
      }
      if (compressed == null) throw FogApiException(413, 'image_limit');
      bytes = compressed;
    }
    total += bytes.length;
    next.add(bytes);
  }
  return List.unmodifiable(next);
}

class FogImageDraftPreviews extends StatelessWidget {
  const FogImageDraftPreviews({
    super.key,
    required this.images,
    required this.onRemove,
  });
  final List<Uint8List> images;
  final ValueChanged<int>? onRemove;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 60,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        scrollDirection: Axis.horizontal,
        itemCount: images.length,
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemBuilder: (context, index) => Stack(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(
                images[index],
                width: 72,
                height: 60,
                fit: BoxFit.cover,
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black54,
                  foregroundColor: Colors.white,
                ),
                tooltip: captureStrings(context).delete,
                onPressed: onRemove == null ? null : () => onRemove!(index),
                icon: const Icon(Icons.close, size: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

bool isHostedFogImagePath(String path) => RegExp(
  r'^/api/v1/fogs/[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}/images/[a-f0-9]{64}$',
).hasMatch(path);

class HostedFogImageGallery extends ConsumerWidget {
  const HostedFogImageGallery({super.key, required this.paths});
  final List<String> paths;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.watch(fogsProvider.notifier);
    final loader = ref.watch(nativeDeviceUiProvider)?.loadImage;
    Uint8List? postedImage(String path) =>
        notifier is D1Fogs ? notifier.justPostedImage(path) : null;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final path in paths.where(isHostedFogImagePath))
          InkWell(
            key: ValueKey(path),
            onTap: () => showDialog<void>(
              context: context,
              builder: (context) => Dialog(
                insetPadding: const EdgeInsets.all(18),
                child: Stack(
                  alignment: Alignment.topRight,
                  children: [
                    InteractiveViewer(child: _image(context, path, loader: loader)),
                    IconButton(
                      style: IconButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.surface,
                      ),
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).closeButtonTooltip,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: _thumbnail(context, path, postedImage(path), loader),
            ),
          ),
      ],
    );
  }

  Widget _thumbnail(BuildContext context, String path, Uint8List? bytes, Future<Uint8List> Function(String)? loader) {
    if (bytes == null) return _image(context, path, size: 120, loader: loader);
    return Image(
      image: fogThumbnailImage(context, MemoryImage(bytes), 120),
      width: 120,
      height: 120,
      fit: BoxFit.cover,
      frameBuilder: _firstFrame(120),
      errorBuilder: (context, _, _) => _image(context, path, size: 120, loader: loader),
    );
  }

  Widget _image(BuildContext context, String path, {double? size, Future<Uint8List> Function(String)? loader}) {
    if (loader != null) return _PairedImage(path: path, load: loader, size: size);
    final network = NetworkImage(Uri.base.resolve(path).toString());
    return Image(
        image: size == null
            ? network
            : fogThumbnailImage(context, network, size),
        width: size,
        height: size,
        fit: size == null ? BoxFit.contain : BoxFit.cover,
        frameBuilder: _firstFrame(size ?? 120),
        errorBuilder: (context, _, _) => SizedBox(
          width: size ?? 120,
          height: size ?? 120,
          child: const Icon(Icons.broken_image_outlined),
        ),
      );

  }

  // Download progress may be unavailable before the first chunk. Keep a
  // placeholder until Flutter has a decoded frame, not just received bytes.
  ImageFrameBuilder _firstFrame(double size) =>
      (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) return child;
        return SizedBox.square(
          key: const ValueKey('fog-image-loading'),
          dimension: size,
          child: ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
        );
      };
}

class _PairedImage extends StatefulWidget {
  const _PairedImage({required this.path, required this.load, this.size});
  final String path;
  final Future<Uint8List> Function(String) load;
  final double? size;

  @override
  State<_PairedImage> createState() => _PairedImageState();
}

class _PairedImageState extends State<_PairedImage> {
  late Future<Uint8List> _bytes = _loadPairedImage(widget.path, widget.load);
  @override
  void didUpdateWidget(covariant _PairedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.path != oldWidget.path) {
      _bytes = _loadPairedImage(widget.path, widget.load);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    // A photo seen before draws in the same frame, so the card keeps its size.
    initialData: _pairedImageBytes[widget.path],
    builder: (context, result) {
      if (result.data case final bytes?) {
        final size = widget.size;
        final image = MemoryImage(bytes);
        return Image(
          image: size == null ? image : fogThumbnailImage(context, image, size),
          width: widget.size, height: widget.size,
          fit: widget.size == null ? BoxFit.contain : BoxFit.cover,
          errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined));
      }
      return SizedBox.square(dimension: widget.size ?? 120, child: Center(
        child: result.hasError ? const Icon(Icons.broken_image_outlined) : const CircularProgressIndicator(),
      ));
    },
  );
}
