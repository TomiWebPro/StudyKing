import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/widgets/r99/r99_picture.dart'
    if (dart.library.js_interop) 'package:studyking/core/widgets/r99/r99_picture_web.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';

/// The film between two plates: every part of one object grows into a part of
/// the other. Traced by `bin/morph.dart` in `tool/r99_plates`, whose numbers
/// these are.
@immutable
class R99Reel {
  const R99Reel(this.from, this.to, this.brightness);

  final R99Plate from;
  final R99Plate to;
  final Brightness brightness;

  /// How large a plate is, in pixels.
  static const Size plate = Size(1920, 1080);

  /// The part of the plate in which anything moves.
  static const Rect stage = Rect.fromLTWH(0.33, 0.05, 0.33, 0.67);

  /// Each pair is stored once. The way back is the same film run backwards,
  /// which is how time goes in this room.
  bool get backwards => from.index > to.index;

  String get asset {
    final (a, b) = backwards ? (to, from) : (from, to);
    final light = brightness == Brightness.dark ? 'night' : 'day';
    return 'assets/r99/morph/${a.name}_${b.name}_$light.r99';
  }

  /// The frame, as a fraction of the film, that shows [change] of the whole
  /// change between the two plates.
  ///
  /// Little changes in the first frames and the last ones, when only a few
  /// things are on the move. A spring that pulled the film by its frames would
  /// seem to start late and to end early.
  static double placeOf(double change) {
    final x = change.clamp(0.0, 1.0) * (_places.length - 1);
    final i = math.min(x.floor(), _places.length - 2);
    return _places[i] + (_places[i + 1] - _places[i]) * (x - i);
  }

  /// How much has changed after [t] of the film, measured in all of them.
  static double _changed(double t) {
    final x = math.min(1.0, t / 0.85);
    return 0.2 * t + 0.8 * x * x * (3 - 2 * x);
  }

  static final List<double> _places = () {
    const steps = 256;
    final places = <double>[0];
    for (var i = 1; i < steps; i++) {
      var low = places.last, high = 1.0;
      for (var k = 0; k < 30; k++) {
        final middle = (low + high) / 2;
        _changed(middle) < i / steps ? low = middle : high = middle;
      }
      places.add((low + high) / 2);
    }
    return places..add(1);
  }();

  /// How far the light of the second plate has come, on the way from [from].
  /// The frames were lit by the same curve, so the room beside them agrees.
  static double light(double t) {
    final x = ((t - 0.1) / 0.8).clamp(0.0, 1.0);
    return x * x * x * (x * (x * 6 - 15) + 10);
  }

  @override
  bool operator ==(Object other) =>
      other is R99Reel &&
      other.from == from &&
      other.to == to &&
      other.brightness == brightness;

  @override
  int get hashCode => Object.hash(from, to, brightness);
}

/// The pictures of a film as they lie in its file: `R99F`, how many there are,
/// how long each one is, and then one after the other.
class R99Film {
  R99Film._(this._data, this._starts);

  factory R99Film.parse(ByteData data) {
    if (data.lengthInBytes < 6 || data.getUint32(0, Endian.little) != _mark) {
      throw const FormatException('Not a film');
    }
    final count = data.getUint16(4, Endian.little);
    var at = 6 + 4 * count;
    final starts = [
      at,
      for (var i = 0; i < count; i++)
        at += data.getUint32(6 + 4 * i, Endian.little),
    ];
    if (count == 0 || at != data.lengthInBytes) {
      throw const FormatException('A film with a piece missing');
    }
    return R99Film._(data, starts);
  }

  static const int _mark = 0x46393952;

  final ByteData _data;
  final List<int> _starts;

  int get length => _starts.length - 1;

  Uint8List picture(int index) =>
      Uint8List.sublistView(_data, _starts[index], _starts[index + 1]);

  Future<ui.Image> decode(int index) => decodePicture(picture(index));
}

/// Paints [picture] into [place], with soft edges and as clear as [opacity]
/// says. With [from], that part of the picture is shown, and the picture goes
/// on for ever.
void paintSoftly(
  Canvas canvas,
  ui.Image picture,
  Rect place, {
  Rect? from,
  double opacity = 1,
}) => R99Mesh(place).paint(canvas, picture, from: from, opacity: opacity);

/// A net over a part of the canvas on which pictures are stretched.
///
/// Its edges are soft because the outermost points are clear, which needs no
/// layer of its own.
class R99Mesh {
  /// [across] and [down] are the lines of the net, as fractions of [place].
  /// [warp] says how far a point of the net is moved, in the canvas.
  R99Mesh(
    this.place, {
    this.across = const [0, 0.09, 0.91, 1],
    this.down = const [0, 0.06, 0.94, 1],
    this.soft = true,
    Offset Function(Offset point)? warp,
  }) : _points = Float32List(across.length * down.length * 2) {
    var i = 0;
    for (final y in down) {
      for (final x in across) {
        var point = Offset(
          place.left + x * place.width,
          place.top + y * place.height,
        );
        if (warp != null) point += warp(point);
        _points[i++] = point.dx;
        _points[i++] = point.dy;
      }
    }
  }

  /// The lines of a net that is fine enough to be bent.
  static final List<double> fineAcross = _fine(0.09, 16),
      fineDown = _fine(0.06, 22);

  static List<double> _fine(double edge, int cells) => [
    0,
    for (var i = 0; i <= cells; i++) edge + (1 - 2 * edge) * i / cells,
    1,
  ];

  final Rect place;
  final List<double> across, down;

  /// Whether it runs out into nothing at its edges.
  final bool soft;
  final Float32List _points;

  void paint(
    Canvas canvas,
    ui.Image picture, {
    Rect? from,
    double opacity = 1,
    FilterQuality quality = FilterQuality.low,
    Color? light,
  }) {
    if (opacity <= 0) return;
    final tiles = from == null ? TileMode.clamp : TileMode.repeated;
    final shader = ImageShader(
      picture,
      tiles,
      tiles,
      Matrix4.identity().storage,
      filterQuality: quality,
    );
    shade(
      canvas,
      shader,
      from ??
          Rect.fromLTWH(
            0,
            0,
            picture.width.toDouble(),
            picture.height.toDouble(),
          ),
      opacity: opacity,
      light: light,
    );
    shader.dispose();
  }

  /// Lays the part [shown] of what [shader] draws on the net. It can stand in
  /// another [light] than white.
  void shade(
    Canvas canvas,
    ui.Shader shader,
    Rect shown, {
    double opacity = 1,
    Color? light,
  }) {
    final pixels = Float32List(_points.length);
    // Without colours nothing shines through it, and it is drawn faster.
    final colors = soft || opacity < 1 || light != null
        ? Int32List(_points.length ~/ 2)
        : null;
    final whole = (light ?? const Color(0xFFFFFFFF))
        .withValues(alpha: opacity)
        .toARGB32();
    const clear = 0x00FFFFFF;
    var i = 0;
    for (final (row, y) in down.indexed) {
      final inside = !soft || row > 0 && row < down.length - 1;
      for (final (column, x) in across.indexed) {
        pixels[i * 2] = shown.left + x * shown.width;
        pixels[i * 2 + 1] = shown.top + y * shown.height;
        final within = !soft || column > 0 && column < across.length - 1;
        colors?[i] = inside && within ? whole : clear;
        i++;
      }
    }
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      _points,
      textureCoordinates: pixels,
      colors: colors,
      indices: _cellsOf(across.length, down.length),
    );
    canvas.drawVertices(mesh, BlendMode.modulate, Paint()..shader = shader);
    mesh.dispose();
  }

  static final Map<(int, int), Uint16List> _cells = {};

  static Uint16List _cellsOf(int columns, int rows) =>
      _cells[(columns, rows)] ??= Uint16List.fromList([
        for (var row = 0; row < rows - 1; row++)
          for (var column = 0; column < columns - 1; column++)
            ...() {
              final a = row * columns + column, b = a + 1;
              final c = a + columns, d = c + 1;
              // The diagonal of a corner runs through its clear point, or the
              // edge would show a crease.
              final falls =
                  (row == 0) == (column == 0) &&
                  (row == rows - 2) == (column == columns - 2);
              return falls ? [a, b, d, a, d, c] : [a, b, c, b, d, c];
            }(),
      ]);
}

/// The grain of the plates. The frames of a film are too small to keep it, and
/// without it a thing would look as if it went out of focus when it moves.
abstract final class R99Grain {
  /// Sides of the tile, in pixels of the plate.
  static const int _side = 256;

  static final Map<Brightness, ui.Image> _tiles = {};

  static ui.Image? of(Brightness brightness) => _tiles[brightness];

  static Future<void> prepare(Brightness brightness) async {
    if (_tiles.containsKey(brightness)) return;
    final buffer = await ui.ImmutableBuffer.fromUint8List(_draw(brightness));
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: _side,
      height: _side,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec();
    final tile = (await codec.getNextFrame()).image;
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
    if (_tiles.containsKey(brightness)) return tile.dispose();
    _tiles[brightness] = tile;
  }

  /// Dark specks, and a few light ones.
  static Uint8List _draw(Brightness brightness) {
    final (dark, light) = brightness == Brightness.dark
        ? (5.2, 1.4)
        : (3.4, 4.0);
    final random = math.Random(99);
    final pixels = Uint8List(_side * _side * 4);
    for (var i = 0; i < pixels.length; i += 4) {
      final n =
          math.sqrt(-2 * math.log(1 - random.nextDouble())) *
          math.cos(2 * math.pi * random.nextDouble());
      // Between two steps of a byte, chance decides.
      final alpha = (n.abs() * (n < 0 ? dark : light) + random.nextDouble())
          .floor();
      // White comes already multiplied by its alpha.
      if (n > 0) pixels.fillRange(i, i + 3, alpha);
      pixels[i + 3] = alpha;
    }
    return pixels;
  }
}

/// A film in the projector. Only the next few frames are decoded, so it takes
/// little memory and nothing has to be waited for.
class R99Strip {
  R99Strip(this.film, {this.backwards = false});

  final R99Film film;
  final bool backwards;

  static final Logger _logger = const Logger('R99Strip');

  /// Frames kept ready. A spring takes up to five of them for one picture of
  /// the screen.
  static const int ahead = 14;

  final Map<int, ui.Image> _frames = {};
  final Set<int> _busy = {};

  /// The part of the film that belongs to the moment, in frames.
  double _from = 0, _to = 0;
  bool _onward = true;
  bool _closed = false;

  int get length => film.length;

  /// Decodes the first [count] frames.
  Future<void> warm([int count = 7]) =>
      Future.wait([for (var i = 0; i < count && i < length; i++) _decode(i)]);

  /// How much each frame has to do with the time between [from] and [to], both
  /// counted in frames. The film runs at the pace of a spring, not at that of
  /// the screen, so a picture shows all that went by since the one before, as
  /// an open shutter would, and never less than the time of one frame. Then no
  /// frame is held and none is skipped, and nothing judders.
  static Map<int, double> sharesOf(double from, double to, int length) {
    var low = math.min(from, to), high = math.max(from, to);
    if (high - low < 1) {
      final middle = (low + high) / 2;
      low = middle - 0.5;
      high = middle + 0.5;
    }
    final shares = <int, double>{};
    for (var i = (low + 0.5).floor(); i - 0.5 < high; i++) {
      final time = math.min(high, i + 0.5) - math.max(low, i - 0.5);
      if (time < 1e-6) continue;
      final frame = i.clamp(0, length - 1);
      shares[frame] = (shares[frame] ?? 0) + time / (high - low);
    }
    return shares;
  }

  /// How much of the film is over. The light in the room follows it, and so
  /// agrees with the light in the frames.
  double get progress => (_from + _to) / 2 / (length - 1);

  /// Goes on to [t], from 0 to 1. The picture shows the time from [since] to
  /// there.
  void seek(double t, {double? since}) {
    final to = t * (length - 1), from = (since ?? t) * (length - 1);
    if (to != from) _onward = to > from;
    _from = from;
    _to = to;
    final keep = _latest;
    final first = math.min(from, to).floor() - 1,
        last = math.max(from, to).ceil() + 1;
    _frames.removeWhere((i, image) {
      if (i == keep ||
          i >= first - (_onward ? 0 : ahead) &&
              i <= last + (_onward ? ahead : 0)) {
        return false;
      }
      image.dispose();
      return true;
    });
    _fill();
  }

  /// The frames of the moment and the share of each. If pictures come late the
  /// film is less smooth, but it never has a hole.
  List<(ui.Image, double)> get pictures {
    final shares = sharesOf(_from, _to, length);
    final ready = [
      for (final MapEntry(key: i, value: share) in shares.entries)
        if (_frames[i] case final image?) (image, share),
    ];
    if (ready.isEmpty) {
      return [if (_frames[_latest] case final image?) (image, 1)];
    }
    final sum = ready.fold(0.0, (sum, it) => sum + it.$2);
    return [for (final (image, share) in ready) (image, share / sum)];
  }

  /// The last frame that is ready and not still to come.
  int? get _latest {
    final at = _to.round();
    int? latest;
    for (final i in _frames.keys) {
      if (_onward ? i > at : i < at) continue;
      if (latest == null || (_onward ? i > latest : i < latest)) latest = i;
    }
    return latest;
  }

  void _fill() {
    final at = _onward ? _from.floor() : _from.ceil();
    for (var i = 0; i <= ahead && _busy.length < decoders; i++) {
      final k = _onward ? at + i : at - i;
      if (k < 0 || k >= length) return;
      if (_frames.containsKey(k) || _busy.contains(k)) continue;
      unawaited(_decode(k).then((_) => _closed ? null : _fill()));
    }
  }

  Future<void> _decode(int k) async {
    if (!_busy.add(k)) return;
    try {
      final image = await film.decode(backwards ? length - 1 - k : k);
      if (_closed || _frames.containsKey(k)) {
        image.dispose();
      } else {
        _frames[k] = image;
      }
    } catch (error, stack) {
      _logger.w('Could not decode frame $k', error, stack);
    } finally {
      _busy.remove(k);
    }
  }

  void dispose() {
    _closed = true;
    for (final image in _frames.values) {
      image.dispose();
    }
    _frames.clear();
  }
}

/// Films that may be wanted next, opened ahead of time, so that a change
/// starts with the tap that asks for it.
class R99Films {
  R99Films();

  static final Logger _logger = const Logger('R99Films');

  final Map<R99Reel, Future<R99Strip?>> _opening = {};

  /// Opens [reels], one after the other, and closes all others.
  Future<void> expect(AssetBundle bundle, List<R99Reel> reels) async {
    for (final reel in {..._opening.keys}.difference(reels.toSet())) {
      _close(reel);
    }
    for (final reel in reels) {
      await open(bundle, reel);
    }
  }

  /// Hands over the film, which then belongs to the caller. Null if there is
  /// none.
  Future<R99Strip?> take(AssetBundle bundle, R99Reel reel) {
    final strip = open(bundle, reel);
    unawaited(_opening.remove(reel));
    return strip;
  }

  /// Opens [reel] and keeps it until it is taken.
  Future<R99Strip?> open(AssetBundle bundle, R99Reel reel) =>
      _opening[reel] ??= () async {
        try {
          final data = await bundle.load(reel.asset);
          final strip = R99Strip(
            R99Film.parse(data),
            backwards: reel.backwards,
          );
          await strip.warm();
          await R99Grain.prepare(reel.brightness);
          return strip;
        } catch (error, stack) {
          _logger.w('Could not open ${reel.asset}', error, stack);
          return null;
        }
      }();

  void _close(R99Reel reel) {
    unawaited(_opening.remove(reel)?.then((strip) => strip?.dispose()));
  }

  void dispose() {
    for (final reel in [..._opening.keys]) {
      _close(reel);
    }
  }
}
