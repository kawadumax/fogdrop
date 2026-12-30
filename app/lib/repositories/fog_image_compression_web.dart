import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;

const supportsFogImageCompression = true;

/// Creates a JPEG attachment in the browser; it never writes the user's file.
Future<Uint8List?> compressFogJpeg(Uint8List source, int byteBudget) async {
  final blob = web.Blob(
    <JSAny>[source.toJS].toJS,
    web.BlobPropertyBag(type: 'image/jpeg'),
  );
  final bitmap = await web.window
      .createImageBitmap(
        blob,
        web.ImageBitmapOptions(imageOrientation: 'from-image'),
      )
      .toDart;
  try {
    final canvas = web.HTMLCanvasElement();
    final longest = math.max(bitmap.width, bitmap.height);
    var previousEdge = 0;
    for (final edge in const [2560, 2048, 1536, 1024, 768]) {
      final target = math.min(edge, longest);
      if (target == previousEdge) continue;
      previousEdge = target;
      canvas.width = math.max(1, (bitmap.width * target / longest).round());
      canvas.height = math.max(1, (bitmap.height * target / longest).round());
      final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
      if (ctx == null) return null;
      ctx.imageSmoothingQuality = 'high';
      ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
      for (final quality in const [0.88, 0.75, 0.60]) {
        final encoded = Completer<web.Blob?>();
        canvas.toBlob(
          ((web.Blob? value) => encoded.complete(value)).toJS,
          'image/jpeg',
          quality.toJS,
        );
        final output = await encoded.future;
        if (output != null &&
            output.type == 'image/jpeg' &&
            output.size > 0 &&
            output.size <= byteBudget) {
          return (await output.arrayBuffer().toDart).toDart.asUint8List();
        }
      }
    }
    return null;
  } finally {
    bitmap.close();
  }
}
