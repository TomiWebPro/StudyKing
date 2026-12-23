// The wall and the plinth do not move, and yet most of the time of a film went
// into their grain, which was worked out anew for every ray. So a film works
// it out once, on a grid of a millimetre, and looks it up from then on. A pixel
// of a film is four times as wide. Plates do without.
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'tracer.dart';

/// One flat piece: which cells of the store it has, and where it lies.
class _Sheet {
  const _Sheet(this.first, this.left, this.low, this.wide, this.high);
  final int first;
  final double left, low;
  final int wide, high;

  int get end => first + wide * high;
}

/// Surfaces that are known in advance.
abstract final class Baked {
  static const double _step = 0.001;
  static const _wall = _Sheet(0, -1.70, -0.01, 2800, 3060);

  /// The front, the top, the right and the left of the plinth, from its middle.
  static final _front = _Sheet(_wall.end, -0.522, -0.432, 1045, 865);
  static final _top = _Sheet(_front.end, -0.522, -0.402, 1045, 805);
  static final _right = _Sheet(_top.end, -0.402, -0.432, 805, 865);
  static final _left = _Sheet(_right.end, -0.402, -0.432, 805, 865);

  /// Memory that all isolates see: red, green, blue and dullness of each cell.
  static Pointer<Uint16> _store = nullptr;
  static const double _one = 32768;

  static Pointer<Uint16> _room(int cells) {
    final c = Platform.isWindows
        ? DynamicLibrary.open('ucrtbase.dll')
        : DynamicLibrary.process();
    final get = c
        .lookupFunction<
          Pointer<Uint16> Function(Size, Size),
          Pointer<Uint16> Function(int, int)
        >('calloc');
    final p = get(cells * 4, 2);
    return p == nullptr ? throw StateError('no memory') : p;
  }

  /// Works everything out and tells where it is, for [use].
  static Future<int> bake(Tex wall, Tex plinth) async {
    final at = _room(_left.end).address;
    final jobs = Platform.numberOfProcessors;
    await Future.wait([
      for (var i = 0; i < jobs; i++)
        Isolate.run(() => _fill(at, wall, plinth, i, jobs)),
    ]);
    return at;
  }

  /// Takes what [bake] has made, in this isolate.
  static void use(int address) => _store = Pointer.fromAddress(address);

  static void _fill(int at, Tex wall, Tex plinth, int job, int jobs) {
    final store = Pointer<Uint16>.fromAddress(at);
    final o = Surf();
    void sheet(_Sheet s, void Function(double u, double v) tex) {
      for (var y = job; y < s.high; y += jobs) {
        for (var x = 0; x < s.wide; x++) {
          tex(s.left + x * _step, s.low + y * _step);
          final k = (s.first + y * s.wide + x) * 4;
          store[k] = (o.r * _one).round();
          store[k + 1] = (o.g * _one).round();
          store[k + 2] = (o.b * _one).round();
          store[k + 3] = (o.rough * _one).round();
        }
      }
    }

    sheet(_wall, (u, v) => wall(u, v, 0, 0, o));
    sheet(_front, (u, v) => plinth(u, v, 0.40, 4, o));
    sheet(_top, (u, v) => plinth(u, 0.43, v, 2, o));
    sheet(_right, (u, v) => plinth(0.52, v, u, 0, o));
    sheet(_left, (u, v) => plinth(-0.52, v, u, 1, o));
  }

  static bool _read(_Sheet s, double u, double v, Surf o) {
    if (_store == nullptr) return false;
    final a = (u - s.left) * (1 / _step), b = (v - s.low) * (1 / _step);
    if (a < 0 || b < 0 || a >= s.wide - 1 || b >= s.high - 1) return false;
    final i = a.toInt(), j = b.toInt();
    final fa = a - i.toDouble(), fb = b - j.toDouble();
    final p = _store, k = (s.first + j * s.wide + i) * 4, n = k + s.wide * 4;
    final k0 = (1 - fa) * (1 - fb) / _one, k1 = fa * (1 - fb) / _one;
    final k2 = (1 - fa) * fb / _one, k3 = fa * fb / _one;
    o
      ..rgb(
        p[k] * k0 + p[k + 4] * k1 + p[n] * k2 + p[n + 4] * k3,
        p[k + 1] * k0 + p[k + 5] * k1 + p[n + 1] * k2 + p[n + 5] * k3,
        p[k + 2] * k0 + p[k + 6] * k1 + p[n + 2] * k2 + p[n + 6] * k3,
      )
      ..shine(
        p[k + 3] * k0 + p[k + 7] * k1 + p[n + 3] * k2 + p[n + 7] * k3,
        spec: 0.03,
      );
    return true;
  }

  /// [tex] of the wall, or what is known of it.
  static Tex wall(Tex tex) => (x, y, z, f, o) {
    if (!_read(_wall, x, y, o)) tex(x, y, z, f, o);
  };

  /// The same for the plinth.
  static Tex plinth(Tex tex) => (x, y, z, f, o) {
    final known = switch (f) {
      4 => _read(_front, x, y, o),
      2 => _read(_top, x, z, o),
      0 => _read(_right, z, y, o),
      1 => _read(_left, z, y, o),
      _ => false,
    };
    if (!known) tex(x, y, z, f, o);
  };
}
