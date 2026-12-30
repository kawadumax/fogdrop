import 'dart:typed_data';

const maxFogImageDimension = 4096;

typedef FogImageDimensions = ({int width, int height});

/// Reads only a PNG IHDR or JPEG Start Of Frame. This is not a full decoder.
/// The Worker independently validates the same bounds before storing bytes.
/// Reading the headers avoids decoding an unchecked frame and works on Web,
/// where ImageDescriptor.encoded does not expose width or height.
FogImageDimensions? fogImageDimensions(Uint8List bytes) =>
    _pngDimensions(bytes) ?? _jpegDimensions(bytes);

const _pngStart = [
  0x89,
  0x50,
  0x4e,
  0x47,
  0x0d,
  0x0a,
  0x1a,
  0x0a,
  0x00,
  0x00,
  0x00,
  0x0d,
  0x49,
  0x48,
  0x44,
  0x52,
];
const _pngEnd = [
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4e,
  0x44,
  0xae,
  0x42,
  0x60,
  0x82,
];

bool _matches(Uint8List bytes, List<int> expected, int offset) {
  if (offset < 0 || offset + expected.length > bytes.length) return false;
  for (var i = 0; i < expected.length; i++) {
    if (bytes[offset + i] != expected[i]) return false;
  }
  return true;
}

FogImageDimensions? _pngDimensions(Uint8List bytes) {
  if (bytes.length < 24 + _pngEnd.length ||
      !_matches(bytes, _pngStart, 0) ||
      !_matches(bytes, _pngEnd, bytes.length - _pngEnd.length)) {
    return null;
  }
  final data = ByteData.sublistView(bytes);
  return (width: data.getUint32(16), height: data.getUint32(20));
}

const _jpegFrameMarkers = {
  0xc0,
  0xc1,
  0xc2,
  0xc3,
  0xc5,
  0xc6,
  0xc7,
  0xc9,
  0xca,
  0xcb,
  0xcd,
  0xce,
  0xcf,
};

FogImageDimensions? _jpegDimensions(Uint8List bytes) {
  if (bytes.length < 4 ||
      !_matches(bytes, const [0xff, 0xd8], 0) ||
      !_matches(bytes, const [0xff, 0xd9], bytes.length - 2)) {
    return null;
  }
  final data = ByteData.sublistView(bytes);
  var offset = 2;
  while (offset < bytes.length && bytes[offset] == 0xff) {
    while (offset < bytes.length && bytes[offset] == 0xff) {
      offset++;
    }
    if (offset + 2 >= bytes.length) return null;
    final marker = bytes[offset++];
    if (marker == 0xda || marker == 0xd9 || marker == 0x00) return null;
    final length = data.getUint16(offset);
    if (length < 2 || length > bytes.length - offset) return null;
    if (_jpegFrameMarkers.contains(marker)) {
      if (length < 8) return null;
      return (
        width: data.getUint16(offset + 5),
        height: data.getUint16(offset + 3),
      );
    }
    offset += length;
  }
  return null;
}
