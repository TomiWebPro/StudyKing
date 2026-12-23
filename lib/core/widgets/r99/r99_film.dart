import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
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

  /// How long a film runs. It has one frame for every picture of a 60 Hz
  /// screen, and time runs evenly: all weight and rhythm is in the frames. A
  /// film that is played faster here and slower there holds some frames for
  /// one picture and others for two, and that is what a judder is.
  static const Duration length = Duration(milliseconds: 1200);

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
/// says.
///
/// The edges are soft because the corners of the outer mesh are clear, which
/// needs no layer of its own. [across] and [down] are the four lines of the
/// mesh, as fractions of the place. With [from], that part of the picture is
/// shown, and the picture goes on for ever.
void paintSoftly(
  Canvas canvas,
  ui.Image picture,
  Rect place, {
  Rect? from,
  double opacity = 1,
  List<double> across = const [0, 0.09, 0.91, 1],
  List<double> down = const [0, 0.06, 0.94, 1],
}) {
  if (opacity <= 0) return;
  final shown =
      from ??
      Rect.fromLTWH(0, 0, picture.width.toDouble(), picture.height.toDouble());
  final places = Float32List(32), pixels = Float32List(32);
  final colors = Int32List(16);
  for (var i = 0; i < 16; i++) {
    final column = i % 4, row = i ~/ 4;
    final x = across[column], y = down[row];
    places[i * 2] = place.left + x * place.width;
    places[i * 2 + 1] = place.top + y * place.height;
    pixels[i * 2] = shown.left + x * shown.width;
    pixels[i * 2 + 1] = shown.top + y * shown.height;
    final inside = column % 3 != 0 && row % 3 != 0;
    colors[i] = Color.fromRGBO(255, 255, 255, inside ? opacity : 0).toARGB32();
  }
  final mesh = ui.Vertices.raw(
    ui.VertexMode.triangles,
    places,
    textureCoordinates: pixels,
    colors: colors,
    indices: _cells,
  );
  final tiles = from == null ? TileMode.clamp : TileMode.repeated;
  final shader = ImageShader(
    picture,
    tiles,
    tiles,
    Matrix4.identity().storage,
    filterQuality: FilterQuality.low,
  );
  canvas.drawVertices(mesh, BlendMode.modulate, Paint()..shader = shader);
  mesh.dispose();
  shader.dispose();
}

final Uint16List _cells = Uint16List.fromList([
  for (var row = 0; row < 3; row++)
    for (var column = 0; column < 3; column++)
      ...() {
        final a = row * 4 + column, b = a + 1, c = a + 4, d = a + 5;
        // The diagonal of a corner runs through its clear point, or the edge
        // would show a crease.
        return row == column || row + column != 2
            ? [a, b, d, a, d, c]
            : [a, b, c, b, d, c];
      }(),
]);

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

  /// Dark specks, and light ones that lift as much as the dark ones take.
  static Uint8List _draw(Brightness brightness) {
    final (dark, light) = brightness == Brightness.dark
        ? (6.0, 1.7)
        : (1.7, 5.0);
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

  /// Frames kept ready.
  static const int ahead = 8;

  final Map<int, ui.Image> _frames = {};
  final Set<int> _busy = {};
  int _at = 0;
  bool _onward = true;
  bool _closed = false;

  int get length => film.length;

  /// Decodes the first [count] frames.
  Future<void> warm([int count = 5]) =>
      Future.wait([for (var i = 0; i < count && i < length; i++) _decode(i)]);

  /// The frame at [t], from 0 to 1, of a film with [length] frames.
  ///
  /// A frame begins a little before its time. On a screen that keeps step with
  /// the film a moment is then never half way between two frames, where a
  /// hair would decide which one is shown.
  static int frameAt(double t, int length) =>
      (t * (length - 1) + 0.25).floor().clamp(0, length - 1);

  /// How much of the film is over with the frame of the moment. The light in
  /// the room follows it, and so agrees with the light in the frame.
  double get progress => _at / (length - 1);

  /// Goes to the frame at [t], from 0 to 1.
  void seek(double t) {
    final at = frameAt(t, length);
    if (at != _at) _onward = at > _at;
    _at = at;
    final keep = _latest;
    _frames.removeWhere((i, image) {
      final behind = _onward ? at - i : i - at;
      if (i == keep || behind <= 0 && behind >= -ahead) return false;
      image.dispose();
      return true;
    });
    _fill();
  }

  /// The frame of the moment, or the last one before it that is ready. If
  /// pictures come late the film is less smooth, but it never has a hole.
  ui.Image? get current => _frames[_latest];

  int? get _latest {
    int? latest;
    for (final i in _frames.keys) {
      if (_onward ? i > _at : i < _at) continue;
      if (latest == null || (_onward ? i > latest : i < latest)) latest = i;
    }
    return latest;
  }

  void _fill() {
    for (var i = 0; i <= ahead && _busy.length < decoders; i++) {
      final k = _onward ? _at + i : _at - i;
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
