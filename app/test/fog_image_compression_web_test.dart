@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/repositories/fog_image_dimensions.dart';
import 'package:fogdrop/ui/components/hosted_fog_images.dart';
import 'package:web/web.dart' as web;

class _Picker extends FilePicker {
  _Picker(this.bytes);
  final Uint8List? bytes;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    expect(withReadStream, isTrue);
    final data = bytes;
    if (data == null) return null;
    return FilePickerResult([
      PlatformFile(
        name: 'camera-image.jpg', // Select based on bytes, not file name.
        size: data.length,
        readStream: Stream.fromIterable([data.sublist(0, 8), data.sublist(8)]),
      ),
    ]);
  }
}

Future<Uint8List> _noisyPhoto() async {
  final canvas = web.HTMLCanvasElement()
    ..width = 4000
    ..height = 3000;
  final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
  final pixels = ctx.createImageData(canvas.width.toJS, canvas.height);
  final data = pixels.data.toDart;
  var state = 13701;
  for (var i = 0; i < data.length; i += 4) {
    state = (1664525 * state + 1013904223) & 0xffffffff;
    data[i] = state & 255;
    data[i + 1] = (state >>> 11) & 255;
    data[i + 2] = (state >>> 24) & 255;
    data[i + 3] = 255;
  }
  ctx.putImageData(pixels, 0, 0);
  final result = Completer<web.Blob?>();
  canvas.toBlob(
    ((web.Blob? blob) => result.complete(blob)).toJS,
    'image/jpeg',
    0.97.toJS,
  );
  final blob = (await result.future)!;
  return (await blob.arrayBuffer().toDart).toDart.asUint8List();
}

void main() {
  test('compresses a real over-limit camera JPEG before upload', () async {
    final source = await _noisyPhoto();
    expect(source.length, greaterThan(maxFogImageBytes));
    expect(source.length, lessThan(24 * 1024 * 1024));
    expect(fogImageDimensions(source), (width: 4000, height: 3000));
    final picked = (await pickHostedFogImages(
      [],
      picker: _Picker(source),
    )).single;
    expect(picked.length, lessThanOrEqualTo(maxFogImageBytes));
    expect(fogImageDimensions(picked), (width: 2560, height: 1920));
    expect(fogImageDimensions(source), (width: 4000, height: 3000));
    final unchanged = (await pickHostedFogImages(
      [],
      picker: _Picker(picked),
    )).single;
    expect(unchanged, orderedEquals(picked));
  });
}
