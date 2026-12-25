import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';

/// The room behind the object on a plate, and the shape of the object.
///
/// When a camera moves, the thing in front and the wall behind it go different
/// ways, and more of the wall comes out. A plate has nothing there, and would
/// have to stretch. `tool/r99_plates/bin/behind.dart` has traced it: the same
/// wall in the same light, with the shadow of the object but not the object.
class R99Behind {
  R99Behind._(this.room, this._shape);

  static final Logger _logger = const Logger('R99Behind');

  /// What these pictures show, in pixels of the plate. The tool has the same
  /// numbers.
  static const Rect part = Rect.fromLTWH(704, 360, 416, 576);

  /// The room without the object.
  final ui.Image room;
  final ui.Image _shape;

  static String roomOf(R99Plate plate, ui.Brightness brightness) =>
      'assets/r99/behind/${plate.name}_'
      '${brightness == ui.Brightness.light ? 'day' : 'night'}.jpg';

  static String shapeOf(R99Plate plate) =>
      'assets/r99/behind/${plate.name}.png';

  /// Null where it cannot be had: then the object has to go with its wall.
  static Future<R99Behind?> open(
    AssetBundle bundle,
    R99Plate plate,
    ui.Brightness brightness,
  ) async {
    Future<ui.Image> read(String asset) async {
      final codec = await ui.instantiateImageCodec(
        (await bundle.load(asset)).buffer.asUint8List(),
      );
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    }

    try {
      final (room, shape) = await (
        read(roomOf(plate, brightness)),
        read(shapeOf(plate)),
      ).wait;
      return R99Behind._(room, shape);
    } catch (error, stack) {
      _logger.w('Nothing is behind the object of ${plate.name}', error, stack);
      return null;
    }
  }

  /// The object cut out of its [plate], which has 1920 pixels in a row or a
  /// part of them. The picture shows [part].
  ui.Image cut(ui.Image plate) {
    final scale = plate.width / 1920;
    final to = Offset.zero & part.size;
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawImageRect(
        plate,
        Rect.fromLTWH(
          part.left * scale,
          part.top * scale,
          part.width * scale,
          part.height * scale,
        ),
        to,
        Paint()..filterQuality = FilterQuality.medium,
      )
      ..drawImageRect(
        _shape,
        Offset.zero & Size(_shape.width.toDouble(), _shape.height.toDouble()),
        to,
        Paint()..blendMode = BlendMode.dstIn,
      );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(part.width.toInt(), part.height.toInt());
    picture.dispose();
    return image;
  }

  void dispose() {
    room.dispose();
    _shape.dispose();
  }
}
