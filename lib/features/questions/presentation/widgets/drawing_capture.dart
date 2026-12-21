import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Captures the painted content of the [RepaintBoundary] identified by
/// [paintKey] as PNG bytes.
///
/// Returns `null` when the boundary is not mounted or the rasterizer produced
/// no byte data, so callers can distinguish "capture failed" from a real
/// drawing instead of reporting an empty payload as saved. The intermediate
/// [ui.Image] is always disposed.
Future<Uint8List?> captureDrawingPng(
  GlobalKey paintKey, {
  double pixelRatio = 2,
}) async {
  final renderObject = paintKey.currentContext?.findRenderObject();
  if (renderObject is! RenderRepaintBoundary) return null;
  final image = await renderObject.toImage(pixelRatio: pixelRatio);
  try {
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}
