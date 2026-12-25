import 'dart:typed_data';
import 'dart:ui' as ui;

/// Decodes one JPEG [picture] of a film. In a browser `r99_picture_web.dart`
/// takes the place of this file.
Future<ui.Image> decodePicture(Uint8List picture) async {
  final codec = await ui.instantiateImageCodec(picture);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// How many pictures are decoded at a time.
const int decoders = 3;
