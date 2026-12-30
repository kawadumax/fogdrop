import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/repositories/fog_api_exception.dart';
import 'package:fogdrop/repositories/fog_image_dimensions.dart';
import 'package:fogdrop/ui/components/hosted_fog_images.dart';

const _onePixelPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a9XsAAAAASUVORK5CYII=';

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

Uint8List _jpegHeader(int width, int height, {int marker = 0xc2}) =>
    Uint8List.fromList([
      0xff, 0xd8, // SOI
      0xff, 0xe1, 0, 4, 0, 0, // APP1, which we skip
      0xff, 0xff, marker, 0, 8, 8,
      height >> 8, height & 255, width >> 8, width & 255, 1,
      0xff, 0xd9, // EOI
    ]);

void main() {
  test('reads PNG IHDR and baseline/progressive JPEG dimensions', () {
    expect(fogImageDimensions(base64Decode(_onePixelPng)), (
      width: 1,
      height: 1,
    ));
    for (final marker in [0xc0, 0xc2]) {
      expect(fogImageDimensions(_jpegHeader(1536, 2048, marker: marker)), (
        width: 1536,
        height: 2048,
      ));
    }
  });

  test('rejects truncated JPEG and damaged PNG headers without throwing', () {
    final jpeg = _jpegHeader(100, 200);
    for (var length = 0; length < jpeg.length; length++) {
      expect(fogImageDimensions(jpeg.sublist(0, length)), isNull);
    }
    final png = base64Decode(_onePixelPng)..[3] = 0;
    expect(fogImageDimensions(png), isNull);
    expect(
      fogImageDimensions(Uint8List.fromList(utf8.encode('<svg/>'))),
      isNull,
    );
  });

  test(
    'hosted picker accepts and keeps original bytes without a decoder',
    () async {
      final photo = _jpegHeader(1536, 2048);
      final png = base64Decode(_onePixelPng);
      final chosen = await pickHostedFogImages([png], picker: _Picker(photo));
      expect(chosen, [png, photo]);
      expect(
        await pickHostedFogImages(chosen, picker: _Picker(null)),
        same(chosen),
      );
    },
  );

  test('hosted picker rejects zero and over-limit dimensions', () async {
    for (final width in [0, 4097]) {
      await expectLater(
        pickHostedFogImages([], picker: _Picker(_jpegHeader(width, 2048))),
        throwsA(
          isA<FogApiException>().having((e) => e.code, 'code', 'invalid_image'),
        ),
      );
    }
  });
}
