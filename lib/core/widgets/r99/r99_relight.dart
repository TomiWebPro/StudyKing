import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/widgets/r99/r99_picture.dart'
    if (dart.library.js_interop) 'package:studyking/core/widgets/r99/r99_picture_web.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';

/// Red, green and blue of a light, where 1 is as much as the others have. Also
/// right, up and near, of a place in the room.
typedef R99Tint = (double, double, double);

/// The colours of the lamp and the moon: against the other light on the
/// object, the wall and the floor, and as they are.
typedef R99Tints = (R99Tint, R99Tint, R99Tint, R99Tint, R99Tint);

/// The plate as the lamp lights it while it hangs still.
///
/// The rain has the whole room drawn anew for every frame. The sums for the
/// light are long, and without a graphics card they take as long as all the
/// rest, so they are not done again as long as nothing moves.
class R99Print extends ChangeNotifier {
  static final Logger _logger = const Logger('R99Print');

  /// For how long the lamp has to hang still.
  static const Duration _still = Duration(milliseconds: 160);

  R99Plate? _plate;
  Offset _lamp = Offset.zero;
  Timer? _wait;
  List<R99Printed>? _parts;
  bool _closed = false;

  /// The parts of [plate] with the lamp at [lamp], if they are printed.
  List<R99Printed>? of(R99Plate plate, Offset lamp) =>
      plate == _plate && lamp == _lamp ? _parts : null;

  /// The lamp of [plate] is at [lamp] now. If it stays there, [draw] is asked
  /// for the parts it shines on.
  void follow(
    R99Plate plate,
    Offset lamp,
    List<(Rect, ui.Picture)> Function() draw,
  ) {
    if (plate == _plate && lamp == _lamp) return;
    _plate = plate;
    _lamp = lamp;
    _wait?.cancel();
    _drop();
    if (lamp == Offset.zero) return;
    _wait = Timer(_still, () => unawaited(_print(plate, lamp, draw())));
  }

  Future<void> _print(
    R99Plate plate,
    Offset lamp,
    List<(Rect, ui.Picture)> parts,
  ) async {
    final printed = <R99Printed>[];
    try {
      for (final (place, picture) in parts) {
        final image = await picture.toImage(
          place.width.round(),
          place.height.round(),
        );
        printed.add((place: place, image: image));
      }
    } catch (error, stack) {
      _logger.w('The light is drawn anew every time', error, stack);
      printed.clear();
    } finally {
      for (final (_, picture) in parts) {
        picture.dispose();
      }
    }
    if (_closed || plate != _plate || lamp != _lamp || printed.isEmpty) {
      for (final part in printed) {
        part.image.dispose();
      }
      return;
    }
    _parts = printed;
    notifyListeners();
  }

  void _drop() {
    for (final part in _parts ?? const <R99Printed>[]) {
      part.image.dispose();
    }
    _parts = null;
  }

  @override
  void dispose() {
    _closed = true;
    _wait?.cancel();
    _drop();
    super.dispose();
  }
}

/// A part of a plate, and where on its picture it was, in pixels.
typedef R99Printed = ({Rect place, ui.Image image});

/// Turns the lamp of the night, and the moon, when the phone turns: they hang
/// in the world and not in the phone.
///
/// Nothing is painted over the plate. For each of them the renderer has
/// measured how much of the light on every spot is the lamp's, and where the
/// shadows fall, with the lamp in five places (`bin/lamp.dart` in
/// `tool/r99_plates`). `shaders/r99_lamp.frag` takes that light away and puts
/// it back where it belongs.
class R99Relight {
  R99Relight._(this.shader);

  static final Logger _logger = const Logger('R99Relight');

  final ui.FragmentShader shader;

  static String assetFor(R99Plate plate) => 'assets/r99/lamp/${plate.name}.jpg';

  /// The parts of a plate in which light changes: the object and the wall
  /// around it, and the floor in the moon.
  static const Rect stage = Rect.fromLTWH(0.27, 0.05, 0.39, 0.67);
  static const Rect floor = Rect.fromLTWH(0.45, 0.72, 0.33, 0.26);

  /// The parts, drawn without a frame around them, for [R99Print]. [aim] has to
  /// be called before.
  List<(Rect, ui.Picture)> draw(ui.Image picture) => [
    for (final part in const [stage, floor])
      ...() {
        final place = Rect.fromLTRB(
          (part.left * picture.width).floorToDouble(),
          (part.top * picture.height).floorToDouble(),
          (part.right * picture.width).ceilToDouble(),
          (part.bottom * picture.height).ceilToDouble(),
        );
        final recorder = ui.PictureRecorder();
        Canvas(recorder)
          ..translate(-place.left, -place.top)
          ..drawRect(place, Paint()..shader = shader);
        return [(place, recorder.endRecording())];
      }(),
  ];

  /// The renderer prints them, in this order.
  static const Map<R99Plate, R99Tints> _tints = {
    R99Plate.home: (
      (1.166, 0.901, 0.697),
      (1.331, 0.860, 0.620),
      (0.996, 1.015, 0.950),
      (1.572, 0.834, 0.465),
      (1.130, 0.976, 0.827),
    ),
    R99Plate.subjects: (
      (1.137, 0.943, 0.627),
      (1.413, 0.839, 0.671),
      (1.082, 0.945, 1.049),
      (1.467, 0.890, 0.469),
      (1.130, 0.976, 0.827),
    ),
    R99Plate.practice: (
      (1.244, 0.871, 0.638),
      (1.296, 0.918, 0.612),
      (1.138, 1.007, 0.735),
      (1.432, 0.879, 0.578),
      (1.130, 0.976, 0.827),
    ),
    R99Plate.mentor: (
      (1.389, 0.829, 0.494),
      (1.033, 0.948, 1.162),
      (0.930, 1.037, 1.053),
      (1.608, 0.822, 0.437),
      (1.130, 0.976, 0.827),
    ),
    R99Plate.focus: (
      (1.545, 0.750, 0.439),
      (1.212, 0.898, 0.664),
      (0.839, 1.131, 1.023),
      (1.656, 0.778, 0.502),
      (1.130, 0.976, 0.827),
    ),
  };

  /// The lamp in the room of `bin/lamp.dart`, in metres: where it hangs, what
  /// it shines at, how far it goes round that, in radians, and how far its pool
  /// slides the other way.
  static const R99Tint _hangs = (-1.9, 1.35, 4.6), _aims = (-0.42, 1.42, 0.2);
  static const double _yaw = 0.279253, _pitch = 0.209440, _slides = 0.35;

  /// The way to the moon, and how much of the turn of the lamp it makes.
  static const R99Tint _moon = (0.62, 1, -0.6);
  static const double _moonGoes = 0.7;

  static R99Tint _turned(R99Tint way, Offset by) {
    final (x, y, z) = way;
    final yaw = by.dx * _yaw, pitch = by.dy * _pitch;
    final deep = z * math.cos(yaw) - x * math.sin(yaw);
    return (
      x * math.cos(yaw) + z * math.sin(yaw),
      y * math.cos(pitch) + deep * math.sin(pitch),
      deep * math.cos(pitch) - y * math.sin(pitch),
    );
  }

  static R99Tint _lampAt(Offset lamp) {
    final (x, y, z) = _turned((
      _hangs.$1 - _aims.$1,
      _hangs.$2 - _aims.$2,
      _hangs.$3 - _aims.$3,
    ), lamp);
    return (x + _aims.$1, y + _aims.$2, z + _aims.$3);
  }

  static R99Tint _wayFrom(Offset lamp) {
    final (fromX, fromY, fromZ) = _lampAt(lamp);
    final x = _aims.$1 - _slides * math.sin(lamp.dx * _yaw) - fromX;
    final y = _aims.$2 - _slides * math.sin(lamp.dy * _pitch) - fromY;
    final z = _aims.$3 - fromZ;
    final long = math.sqrt(x * x + y * y + z * z);
    return (x / long, y / long, z / long);
  }

  /// Null where there are no shaders. Then the lamp hangs still.
  static Future<R99Relight?> open() async {
    try {
      final program = await ui.FragmentProgram.fromAsset(
        'shaders/r99_lamp.frag',
      );
      return R99Relight._(program.fragmentShader());
    } catch (error, stack) {
      _logger.w('The lamp hangs still', error, stack);
      return null;
    }
  }

  /// The measures of [plate], or null if there are none.
  static Future<ui.Image?> measures(AssetBundle bundle, R99Plate plate) async {
    try {
      final data = await bundle.load(assetFor(plate));
      return await decodePicture(data.buffer.asUint8List());
    } catch (error, stack) {
      _logger.w('No measures of the light on ${plate.name}', error, stack);
      return null;
    }
  }

  /// Sets the lamp to [lamp], from -1 to 1 to the right and up, for [plate]
  /// with its [picture] and its [measures], and gives the paint for [part].
  ///
  /// What it shows lies where the part lies in the picture, in its pixels.
  void aim(R99Plate plate, ui.Image picture, ui.Image measures, Offset lamp) {
    final (onIt, onWall, onFloor, light, moon) =
        _tints[plate] ?? _tints[R99Plate.home]!;
    var i = 0;
    void put(double value) => shader.setFloat(i++, value);
    // The canvas of the shader is the whole picture.
    put(picture.width.toDouble());
    put(picture.height.toDouble());
    put(0);
    put(0);
    put(1);
    put(1);
    put(lamp.dx);
    put(lamp.dy);
    for (final (x, y, z) in [
      _lampAt(lamp),
      _wayFrom(lamp),
      _wayFrom(Offset.zero),
      _lampAt(Offset(lamp.dx.sign, 0)),
      _lampAt(Offset(0, lamp.dy.sign)),
      _turned(_moon, lamp * _moonGoes),
      onIt,
      onWall,
      onFloor,
      light,
      moon,
    ]) {
      put(x);
      put(y);
      put(z);
    }
    shader
      ..setImageSampler(0, picture, filterQuality: FilterQuality.low)
      ..setImageSampler(1, measures, filterQuality: FilterQuality.low);
  }

  void dispose() => shader.dispose();
}
