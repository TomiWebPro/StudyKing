import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

/// Encodes a [ui.Image] to PNG bytes. Injectable as a test seam so tests
/// can simulate an encoding failure; defaults to the real PNG encoder.
typedef ImagePngEncoder = Future<ByteData?> Function(ui.Image image);

/// Disposes a [ui.Image]. Injectable as a test seam so tests can verify
/// disposal happens on every path; defaults to [ui.Image.dispose].
typedef ImageDisposer = void Function(ui.Image image);

/// Captures [boundary] as PNG bytes.
///
/// The [ui.Image] produced by [RenderRepaintBoundary.toImage] holds
/// native memory and must be disposed by the caller, so it is disposed
/// in a `finally` block: disposal runs after a successful encode and
/// also when encoding throws (#875).
Future<Uint8List> captureRepaintBoundaryPng(
  RenderRepaintBoundary boundary, {
  double pixelRatio = 2,
  ImagePngEncoder? encodeImage,
  ImageDisposer? disposeImage,
}) async {
  final image = await boundary.toImage(pixelRatio: pixelRatio);
  try {
    final encode = encodeImage ??
        (img) => img.toByteData(format: ui.ImageByteFormat.png);
    final byteData = await encode(image);
    return byteData?.buffer.asUint8List() ?? Uint8List(0);
  } finally {
    if (disposeImage != null) {
      disposeImage(image);
    } else {
      image.dispose();
    }
  }
}
