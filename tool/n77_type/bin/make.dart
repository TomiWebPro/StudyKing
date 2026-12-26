// The display face of the 2077 interface: strokes of one weight whose corners
// are cut at 45 degrees, wide at the top left and the bottom right, as the
// panels of the interface are.
//
// dart run bin/make.dart <folder>
//
// Writes N77Cut-500.ttf and N77Cut-700.ttf. A letter is a list of the middle
// lines of its strokes; everything else follows from the weight.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

typedef P = (double, double);

const double cap = 700, small = 530, ascent = 740, descent = -190;

class Glyph {
  Glyph(this.width, this.left, this.right);

  /// The width of the ink, and the room on both sides of it.
  final double width, left, right;
  final List<List<P>> contours = [];
  double get advance => width + left + right;
}

double _area(List<P> p) {
  var a = 0.0;
  for (var i = 0; i < p.length; i++) {
    final (x, y) = p[i];
    final (u, v) = p[(i + 1) % p.length];
    a += x * v - u * y;
  }
  return a / 2;
}

List<P> _clockwise(List<P> p, [bool yes = true]) =>
    (_area(p) < 0) == yes ? p : p.reversed.toList();

/// Keeps what lies between [low] and [high].
List<P> _between(List<P> p, double low, double high) {
  List<P> cut(List<P> p, double at, bool above) {
    final out = <P>[];
    bool inside(P q) => above ? q.$2 >= at - 1e-6 : q.$2 <= at + 1e-6;
    for (var i = 0; i < p.length; i++) {
      final a = p[i], b = p[(i + 1) % p.length];
      if (inside(a)) out.add(a);
      if (inside(a) != inside(b)) {
        final t = (at - a.$2) / (b.$2 - a.$2);
        out.add((a.$1 + (b.$1 - a.$1) * t, at));
      }
    }
    return out;
  }

  return cut(cut(p, low, true), high, false);
}

class Pen {
  Pen(this.weight, this.glyph);

  final double weight;
  final Glyph glyph;
  double get h => weight / 2;

  /// Draws along [line]. What goes over [low] or [high] is cut off level.
  void line(
    List<P> line, {
    bool closed = false,
    double low = -1000,
    double high = 1000,
    double? wide,
  }) {
    final n = line.length, w = (wide ?? weight) / 2;
    P normal(P a, P b) {
      final dx = b.$1 - a.$1, dy = b.$2 - a.$2;
      final l = math.sqrt(dx * dx + dy * dy);
      return (-dy / l, dx / l);
    }

    List<P> side(double s) => [
      for (var i = 0; i < n; i++)
        () {
          final (x, y) = line[i];
          final before = i > 0
              ? normal(line[i - 1], line[i])
              : closed
              ? normal(line[n - 1], line[0])
              : null;
          final after = i < n - 1
              ? normal(line[i], line[i + 1])
              : closed
              ? normal(line[n - 1], line[0])
              : null;
          final a = before ?? after!, b = after ?? before!;
          final k = 1 + a.$1 * b.$1 + a.$2 * b.$2;
          return (
            x + (a.$1 + b.$1) / k * s * w,
            y + (a.$2 + b.$2) / k * s * w,
          );
        }(),
    ];
    final left = side(1), right = side(-1);
    if (closed) {
      final (outer, inner) = _area(left).abs() > _area(right).abs()
          ? (left, right)
          : (right, left);
      glyph.contours
        ..add(_clockwise(outer))
        ..add(_clockwise(inner, false));
      return;
    }
    glyph.contours.add(
      _clockwise(_between([...left, ...right.reversed], low, high)),
    );
  }

  /// A closed way around a box, its corners cut from the top left clockwise.
  void ring(
    double x0,
    double y0,
    double x1,
    double y1,
    double tl,
    double tr,
    double br,
    double bl,
  ) => line([
    (x0 + tl, y1), (x1 - tr, y1), (x1, y1 - tr), (x1, y0 + br), //
    (x1 - br, y0), (x0 + bl, y0), (x0, y0 + bl), (x0, y1 - tl),
  ], closed: true);

  void box(double x0, double y0, double x1, double y1, {double cut = 0}) =>
      glyph.contours.add(
        _clockwise([
          (x0 + cut, y1), (x1, y1), (x1, y0 + cut), (x1 - cut, y0), //
          (x0, y0), (x0, y1 - cut),
        ]),
      );
}

typedef Draw = void Function(Pen p, double w);

/// Ink width, room left, room right, and how it is drawn.
typedef Letter = (double, double, double, Draw);

/// How much is cut from the two corners that show it, and from the others.
const double big = 150, few = 62;

Map<String, Letter> letters(double weight) {
  final h = weight / 2;
  final t = cap - h, x = small - h, a = ascent;
  const m = 362.0;
  const s = 64.0, r = 48.0, d = 22.0;
  final map = <String, Letter>{};
  void put(String c, double w, double l, double rr, Draw draw) =>
      map[c] = (w, l, rr, draw);

  put('A', 560, 40, 40, (p, w) => p
    ..line([(h, 0), (h, t - big), (h + big, t), (w - h - few * 1.4, t), (w - h, t - few * 1.4), (w - h, 0)])
    ..line([(h, 250), (w - h, 250)]));
  put('B', 540, s, r, (p, w) => p
    ..line([(h, h), (h, t), (w - h - 30 - few, t), (w - h - 30, t - few), (w - h - 30, m + 50), (w - h - 50, m), (w - h, m - 50), (w - h, h + 110), (w - h - 110, h)], closed: true)
    ..line([(h, m), (w - h - 80, m)]));
  put('C', 520, r, 40, (p, w) => p
    ..line([(w, t), (h + big, t), (h, t - big), (h, h + few), (h + few, h), (w, h)]));
  put('D', 560, s, r, (p, w) => p
    ..line([(h, h), (h, t), (w - h - few, t), (w - h, t - few), (w - h, h + big), (w - h - big, h)], closed: true));
  put('E', 490, s, 36, (p, w) => p
    ..line([(w, t), (h, t), (h, h), (w, h)])
    ..line([(h, m), (w - 50, m)]));
  put('F', 480, s, 24, (p, w) => p
    ..line([(w, t), (h, t), (h, 0)])
    ..line([(h, m - 10), (w - 56, m - 10)]));
  put('G', 560, r, r, (p, w) => p
    ..line([(w - 20, t), (h + big, t), (h, t - big), (h, h + few), (h + few, h), (w - h, h), (w - h, 330), (w * 0.5, 330)]));
  put('H', 560, s, s, (p, w) => p
    ..line([(h, 0), (h, cap)])
    ..line([(w - h, 0), (w - h, cap)])
    ..line([(h, m), (w - h, m)]));
  put('I', weight, s, s, (p, w) => p.line([(h, 0), (h, cap)]));
  put('J', 460, 30, s, (p, w) => p
    ..line([(w - h, cap), (w - h, h + big), (w - h - big, h), (h + few, h), (h, h + few), (h, 210)]));
  put('K', 550, s, d, (p, w) => p
    ..line([(h, 0), (h, cap)])
    ..line([(h, m), (h + 130, m)])
    ..line([(w - 12, cap + 60), (h + 130 + 14, m), (w - 12, -60)], low: 0, high: cap));
  put('L', 470, s, 24, (p, w) => p.line([(h, cap), (h, h), (w, h)]));
  put('M', 700, s, s, (p, w) => p
    ..line([(h, 0), (h, cap - 4), (w / 2, 300), (w - h, cap - 4), (w - h, 0)], high: cap));
  put('N', 580, s, s, (p, w) => p
    ..line([(h, 0), (h, cap - 6), (w - h, 6), (w - h, cap)], low: 0, high: cap));
  put('O', 570, r, r, (p, w) => p.ring(h, h, w - h, t, big, few, big, few));
  put('P', 530, s, 34, (p, w) => p
    ..line([(h, 0), (h, t), (w - h - few, t), (w - h, t - few), (w - h, 300 + 120), (w - h - 120, 300), (h, 300)]));
  put('Q', 570, r, r, (p, w) => p
    ..ring(h, h, w - h, t, big, few, big, few)
    ..line([(w * 0.56, 230), (w + 40, -60)], low: -44));
  put('R', 540, s, 34, (p, w) => p
    ..line([(h, 0), (h, t), (w - h - few, t), (w - h, t - few), (w - h, 300 + few), (w - h - few, 300), (h, 300)])
    ..line([(w * 0.46, 300), (w - 34, -60)], low: 0, high: 320));
  put('S', 530, 42, 42, (p, w) => p
    ..line([(w - 16, t), (h + big, t), (h, t - big), (h, m + few), (h + few, m), (w - h - few, m), (w - h, m - few), (w - h, h + big), (w - h - big, h), (16, h)]));
  put('T', 520, d, d, (p, w) => p
    ..line([(0, t), (w, t)])
    ..line([(w / 2, t), (w / 2, 0)]));
  put('U', 560, s, s, (p, w) => p
    ..line([(h, cap), (h, h + few), (h + few, h), (w - h - big, h), (w - h, h + big), (w - h, cap)]));
  put('V', 570, d, d, (p, w) => p
    ..line([(h - 20, cap + 60), (w / 2, h * 0.7), (w - h + 20, cap + 60)], low: 0, high: cap));
  put('W', 820, d, d, (p, w) => p
    ..line([(h - 12, cap + 50), (w * 0.27, h * 0.6), (w / 2, cap - 120), (w * 0.73, h * 0.6), (w - h + 12, cap + 50)], low: 0, high: cap));
  put('X', 560, d, d, (p, w) => p
    ..line([(h - 6, cap + 50), (w - h + 6, -50)], low: 0, high: cap)
    ..line([(w - h + 6, cap + 50), (h - 6, -50)], low: 0, high: cap));
  put('Y', 560, 16, 16, (p, w) => p
    ..line([(h - 6, cap + 40), (w / 2, 296), (w - h + 6, cap + 40)], high: cap)
    ..line([(w / 2, 330), (w / 2, 0)]));
  put('Z', 520, 36, 36, (p, w) => p
    ..line([(10, t), (w - h - 16, t), (h + 16, h), (w - 6, h)]));

  // Figures, all of one width.
  const f = 500.0, fs = 42.0;
  put('0', f, fs, fs, (p, w) => p
    ..ring(h, h, w - h, t, big * 0.85, few, big * 0.85, few)
    ..box(w / 2 - h * 0.62, m - 12 - h, w / 2 + h * 0.62, m - 12 + h));
  put('1', f, fs, fs, (p, w) => p
    ..line([(w * 0.56, 0), (w * 0.56, t), (w * 0.56 - 90, t), (w * 0.56 - 210, t - 120)])
    ..line([(w * 0.22, h), (w * 0.9, h)]));
  put('2', f, fs, fs, (p, w) => p
    ..line([(14, t), (w - h - few, t), (w - h, t - few), (w - h, m + few), (w - h - few, m), (h + big * 0.85, m), (h, m - big * 0.85), (h, h), (w - 6, h)]));
  put('3', f, fs, fs, (p, w) => p
    ..line([(14, t), (w - h - few, t), (w - h, t - few), (w - h, m + 50), (w - h - 50, m), (w - h, m - 50), (w - h, h + big * 0.85), (w - h - big * 0.85, h), (14, h)])
    ..line([(110, m), (w - h - 40, m)]));
  put('4', f, fs, fs, (p, w) => p
    ..line([(h + 40, cap), (h, 210 + 60), (h, 190), (w, 190)])
    ..line([(w - h - 62, 430), (w - h - 62, 0)]));
  put('5', f, fs, fs, (p, w) => p
    ..line([(w - 20, t), (h, t), (h, m + 30), (w - h - few, m + 30), (w - h, m + 30 - few), (w - h, h + big * 0.85), (w - h - big * 0.85, h), (12, h)]));
  put('6', f, fs, fs, (p, w) => p
    ..line([(w - 30, t), (h + big * 0.85, t), (h, t - big * 0.85), (h, h + few), (h + few, h), (w - h - big * 0.6, h), (w - h, h + big * 0.6), (w - h, m + 28 - few), (w - h - few, m + 28), (h, m + 28)]));
  put('7', f, fs, fs, (p, w) => p
    ..line([(8, t), (w - h, t), (w - h, t - 90), (w * 0.36, -70)], low: 0));
  put('8', f, fs, fs, (p, w) => p
    ..line([(h + 14 + big * 0.6, t), (w - h - 14 - few, t), (w - h - 14, t - few), (w - h - 14, m + 50), (w - h - 34, m), (w - h, m - 50), (w - h, h + big * 0.7), (w - h - big * 0.7, h), (h + few, h), (h, h + few), (h, m - 50), (h + 34, m), (h + 14, m + 50), (h + 14, t - big * 0.6)], closed: true)
    ..line([(h + 30, m), (w - h - 30, m)]));
  put('9', f, fs, fs, (p, w) => p
    ..line([(30, h), (w - h - big * 0.85, h), (w - h, h + big * 0.85), (w - h, t - few), (w - h - few, t), (h + big * 0.6, t), (h, t - big * 0.6), (h, m - 28 + few), (h + few, m - 28), (w - h, m - 28)]));

  // Small letters.
  const sr = 40.0, ss = 54.0, c = 112.0, e = 50.0;
  put('a', 460, 38, ss, (p, w) => p
    ..line([(26, x), (w - h - c, x), (w - h, x - c), (w - h, 0)])
    ..line([(w - h, h), (h + e, h), (h, h + e), (h, 304 - e), (h + e, 304), (w - h, 304)]));
  put('b', 480, ss, sr, (p, w) => p
    ..line([(h, a), (h, h), (w - h - c, h), (w - h, h + c), (w - h, x - e), (w - h - e, x), (h, x)]));
  put('c', 430, sr, 30, (p, w) => p
    ..line([(w, x), (h + c, x), (h, x - c), (h, h + e), (h + e, h), (w, h)]));
  put('d', 480, sr, ss, (p, w) => p
    ..line([(w - h, a), (w - h, h), (h + e, h), (h, h + e), (h, x - c), (h + c, x), (w - h, x)]));
  put('e', 470, sr, 36, (p, w) => p
    ..line([(w - 14, h), (h + e, h), (h, h + e), (h, x - c), (h + c, x), (w - h - e, x), (w - h, x - e), (w - h, 250), (h, 250)]));
  put('f', 330, 24, 14, (p, w) => p
    ..line([(w, a - h), (h + 70 + c * 0.8, a - h), (h + 70, a - h - c * 0.8), (h + 70, 0)])
    ..line([(0, x), (w - 14, x)]));
  put('g', 480, sr, ss, (p, w) => p
    ..line([(w - h, h), (h + e, h), (h, h + e), (h, x - c), (h + c, x), (w - h, x), (w - h, descent + h + c), (w - h - c, descent + h), (30, descent + h)]));
  put('h', 470, ss, ss, (p, w) => p
    ..line([(h, a), (h, 0)])
    ..line([(h, x), (w - h - e, x), (w - h, x - e), (w - h, 0)]));
  put('i', weight, ss, ss, (p, w) => p
    ..line([(h, small), (h, 0)])
    ..box(0, 630, weight, 630 + weight * 0.95, cut: weight * 0.28));
  put('j', 210, -30, ss, (p, w) => p
    ..line([(w - h, small), (w - h, descent + h + 80), (w - h - 80, descent + h), (0, descent + h)])
    ..box(w - weight, 630, w, 630 + weight * 0.95, cut: weight * 0.28));
  put('k', 450, ss, 16, (p, w) => p
    ..line([(h, a), (h, 0)])
    ..line([(h, 272), (h + 96, 272)])
    ..line([(w - 8, small + 60), (h + 106, 272), (w - 8, -60)], low: 0, high: small));
  put('l', 210, ss, 14, (p, w) => p
    ..line([(h, a), (h, h + 80), (h + 80, h), (w, h)]));
  put('m', 740, ss, ss, (p, w) => p
    ..line([(h, small), (h, 0)])
    ..line([(h, x), (w - h - e, x), (w - h, x - e), (w - h, 0)])
    ..line([(w / 2, x), (w / 2, 0)]));
  put('n', 470, ss, ss, (p, w) => p
    ..line([(h, small), (h, 0)])
    ..line([(h, x), (w - h - e, x), (w - h, x - e), (w - h, 0)]));
  put('o', 480, sr, sr, (p, w) => p.ring(h, h, w - h, x, c, e, c, e));
  put('p', 480, ss, sr, (p, w) => p
    ..line([(h, descent), (h, x), (w - h - e, x), (w - h, x - e), (w - h, h + c), (w - h - c, h), (h, h)]));
  put('q', 480, sr, ss, (p, w) => p
    ..line([(w - h, descent), (w - h, x), (h + c, x), (h, x - c), (h, h + e), (h + e, h), (w - h, h)]));
  put('r', 320, ss, 10, (p, w) => p
    ..line([(h, small), (h, 0)])
    ..line([(h, x - 50), (h + 50, x), (w, x)]));
  put('s', 440, 34, 34, (p, w) => p
    ..line([(w - 14, x), (h + c, x), (h, x - c), (h, 270 + 34), (h + 34, 270), (w - h - 34, 270), (w - h, 270 - 34), (w - h, h + c), (w - h - c, h), (14, h)]));
  put('t', 340, 18, 18, (p, w) => p
    ..line([(h + 70, small + 150), (h + 70, h + 70), (h + 140, h), (w, h)])
    ..line([(0, x), (w - 6, x)]));
  put('u', 470, ss, ss, (p, w) => p
    ..line([(h, small), (h, h + e), (h + e, h), (w - h, h)])
    ..line([(w - h, small), (w - h, 0)]));
  put('v', 460, 14, 14, (p, w) => p
    ..line([(h - 14, small + 50), (w / 2, h * 0.7), (w - h + 14, small + 50)], low: 0, high: small));
  put('w', 680, 16, 16, (p, w) => p
    ..line([(h - 8, small + 40), (w * 0.27, h * 0.6), (w / 2, small - 90), (w * 0.73, h * 0.6), (w - h + 8, small + 40)], low: 0, high: small));
  put('x', 460, 16, 16, (p, w) => p
    ..line([(h - 6, small + 50), (w - h + 6, -50)], low: 0, high: small)
    ..line([(w - h + 6, small + 50), (h - 6, -50)], low: 0, high: small));
  put('y', 470, ss, ss, (p, w) => p
    ..line([(h, small), (h, h + e), (h + e, h), (w - h, h)])
    ..line([(w - h, small), (w - h, descent + h + c), (w - h - c, descent + h), (40, descent + h)]));
  put('z', 420, 30, 30, (p, w) => p
    ..line([(8, x), (w - h - 14, x), (h + 14, h), (w - 4, h)]));

  // Signs.
  final q = weight * 1.02;
  void dot(Pen p, double x, double y) =>
      p.box(x - q / 2, y, x + q / 2, y + q, cut: q * 0.28);
  put('.', q, 44, 44, (p, w) => dot(p, w / 2, 0));
  put('…', q * 5.4, 44, 44, (p, w) {
    for (final at in [0.5, 2.7, 4.9]) {
      dot(p, q * at, 0);
    }
  });
  put(',', q, 40, 44, (p, w) => p.glyph.contours.add(
    _clockwise([(0, q), (q, q), (q, 0), (q * 0.35, -q * 1.05), (0, -q * 1.05)]),
  ));
  put(':', q, 50, 50, (p, w) {
    dot(p, w / 2, 70);
    dot(p, w / 2, 400);
  });
  put(';', q, 50, 50, (p, w) {
    dot(p, w / 2, 400);
    p.glyph.contours.add(
      _clockwise([(0, q + 40), (q, q + 40), (q, 40), (q * 0.35, 40 - q), (0, 40 - q)]),
    );
  });
  put('!', q, 56, 56, (p, w) {
    p.line([(w / 2, cap), (w / 2, 220)]);
    dot(p, w / 2, 0);
  });
  put('¡', q, 56, 56, (p, w) {
    p.line([(w / 2, 380), (w / 2, -100)]);
    dot(p, w / 2, small - q);
  });
  put('?', 450, 34, 34, (p, w) {
    p.line([(10, t), (w - h - few, t), (w - h, t - few), (w - h, 440), (w - h - 90, 350), (w * 0.46, 350), (w * 0.46, 215)]);
    dot(p, w * 0.46, 0);
  });
  put('¿', 450, 34, 34, (p, w) {
    p.line([(w - 10, -130), (h + few, -130), (h, -130 + few), (h, 110), (h + 90, 200), (w * 0.54, 200), (w * 0.54, 330)]);
    dot(p, w * 0.54, small - q);
  });
  put("'", weight, 44, 44, (p, w) => p.line([(h, cap), (h, cap - 200)]));
  put('’', weight, 44, 44, (p, w) => p.line([(h, cap), (h, cap - 200)]));
  put('‘', weight, 44, 44, (p, w) => p.line([(h, cap), (h, cap - 200)]));
  for (final mark in ['"', '“', '”']) {
    put(mark, weight * 2.7, 44, 44, (p, w) => p
      ..line([(h, cap), (h, cap - 200)])
      ..line([(w - h, cap), (w - h, cap - 200)]));
  }
  put('„', weight * 2.7, 44, 44, (p, w) => p
    ..line([(h, 100), (h, -100)])
    ..line([(w - h, 100), (w - h, -100)]));
  put('‚', weight, 44, 44, (p, w) => p.line([(h, 100), (h, -100)]));
  put('-', 280, 44, 44, (p, w) => p.line([(0, 290), (w, 290)]));
  // The hyphen that does not break the line.
  put('\u2011', 280, 44, 44, (p, w) => p.line([(0, 290), (w, 290)]));
  put('–', 440, 40, 40, (p, w) => p.line([(0, 290), (w, 290)]));
  put('—', 760, 30, 30, (p, w) => p.line([(0, 290), (w, 290)]));
  put('_', 500, 0, 0, (p, w) => p.line([(0, -80), (w, -80)]));
  put('+', 440, 50, 50, (p, w) => p
    ..line([(0, 330), (w, 330)])
    ..line([(w / 2, 110), (w / 2, 550)]));
  put('~', 460, 44, 44, (p, w) => p
    ..line([(10, 250), (120, 360), (w - 120, 250), (w - 10, 360)]));
  put('=', 440, 50, 50, (p, w) => p
    ..line([(0, 440), (w, 440)])
    ..line([(0, 220), (w, 220)]));
  put('/', 420, 20, 20, (p, w) => p
    ..line([(h - 20, -150), (w - h + 20, cap + 90)], low: -70, high: cap + 20));
  put('|', weight * 0.8, 70, 70, (p, w) => p.line([(w / 2, -100), (w / 2, cap + 40)], wide: w));
  put('(', 250, 50, 24, (p, w) => p
    ..line([(w, a), (h + 130, a - 30), (h, a - 190), (h, 20), (h + 130, -140), (w, -170)], low: -160, high: a));
  put(')', 250, 24, 50, (p, w) => p
    ..line([(0, a), (w - h - 130, a - 30), (w - h, a - 190), (w - h, 20), (w - h - 130, -140), (0, -170)], low: -160, high: a));
  put('[', 240, 56, 24, (p, w) => p.line([(w, a - h), (h, a - h), (h, -150), (w, -150)]));
  put(']', 240, 24, 56, (p, w) => p.line([(0, a - h), (w - h, a - h), (w - h, -150), (0, -150)]));
  put('<', 400, 40, 50, (p, w) => p.line([(w, 580), (h * 1.5, 330), (w, 80)]));
  put('>', 400, 50, 40, (p, w) => p.line([(0, 580), (w - h * 1.5, 330), (0, 80)]));
  put('«', 480, 36, 36, (p, w) => p
    ..line([(220, 470), (h * 1.5, 270), (220, 70)])
    ..line([(w, 470), (260 + h * 1.5, 270), (w, 70)]));
  put('»', 480, 36, 36, (p, w) => p
    ..line([(0, 470), (220 - h * 1.5, 270), (0, 70)])
    ..line([(260, 470), (w - h * 1.5, 270), (260, 70)]));
  put('*', 320, 36, 36, (p, w) => p
    ..line([(w / 2, cap), (w / 2, cap - 300)], wide: weight * 0.8)
    ..line([(20, cap - 75), (w - 20, cap - 225)], wide: weight * 0.8)
    ..line([(20, cap - 225), (w - 20, cap - 75)], wide: weight * 0.8));
  put('·', q, 60, 60, (p, w) => dot(p, w / 2, 290));
  put('•', q * 1.3, 60, 60, (p, w) => p.box(0, 270, w, 270 + w, cut: w * 0.28));
  put('°', 250, 36, 36, (p, w) => p.line([
    (w * 0.4, cap - h * 0.7), (w - h * 0.7, cap - h * 0.7), (w - h * 0.7, cap - w * 0.6), //
    (w * 0.6, cap - w + h * 0.7), (h * 0.7, cap - w + h * 0.7), (h * 0.7, cap - w * 0.4),
  ], closed: true, wide: weight * 0.7));
  put('%', 740, 40, 40, (p, w) {
    final k = weight * 0.86, g = k / 2;
    void ring(double x0, double y0) => p.line([
      (x0 + g + 74, y0 + 300 - g), (x0 + 270 - g - 30, y0 + 300 - g), //
      (x0 + 270 - g, y0 + 300 - g - 30), (x0 + 270 - g, y0 + g + 74),
      (x0 + 270 - g - 74, y0 + g), (x0 + g + 30, y0 + g),
      (x0 + g, y0 + g + 30), (x0 + g, y0 + 300 - g - 74),
    ], closed: true, wide: k);
    ring(0, cap - 300);
    ring(w - 270, 0);
    p.line([(140, -60), (w - 140, cap + 60)], low: 0, high: cap, wide: k);
  });
  put('&', 620, 40, 20, (p, w) => p
    ..line([(w, -40), (h + 70, 480), (h + 70, t - 60), (h + 130, t), (w - 260, t), (w - 210, t - 50), (w - 210, 480), (h, 260), (h, h + few), (h + few, h), (w - 220, h), (w - 50, 170), (w - 50, 300)], low: 0));
  put('#', 600, 30, 30, (p, w) => p
    ..line([(170, 0), (230, cap)])
    ..line([(w - 230, 0), (w - 170, cap)])
    ..line([(20, 230), (w - 30, 230)])
    ..line([(30, 470), (w - 20, 470)]));
  put('@', 760, 44, 44, (p, w) => p
    ..line([(w - 60, -60), (h + big, -60), (h, -60 + big), (h, 560 - big * 0.6), (h + big * 0.6, 560), (w - h - few, 560), (w - h, 560 - few), (w - h, 130), (w - h - 160, 130)])
    ..line([(w - h - 160, 420), (260, 420), (220, 380), (220, 170), (260, 130), (w - h - 160, 130), (w - h - 160, 420)]));
  put(r'$', 530, 42, 42, (p, w) {
    map['S']!.$4(p, w);
    p
      ..line([(w / 2, cap + 90), (w / 2, cap - 40)])
      ..line([(w / 2, 40), (w / 2, -90)]);
  });
  put('€', 560, 20, 40, (p, w) => p
    ..line([(w, t), (h + 80 + big, t), (h + 80, t - big), (h + 80, h + few), (h + 80 + few, h), (w, h)])
    ..line([(0, 430), (w - 110, 430)], wide: weight * 0.85)
    ..line([(0, 275), (w - 140, 275)], wide: weight * 0.85));
  put('→', 620, 40, 40, (p, w) => p
    ..line([(0, 300), (w - h, 300)])
    ..line([(w - 230, 500), (w - h * 1.4, 300), (w - 230, 100)]));
  put('←', 620, 40, 40, (p, w) => p
    ..line([(h, 300), (w, 300)])
    ..line([(230, 500), (h * 1.4, 300), (230, 100)]));
  put('×', 400, 50, 50, (p, w) => p
    ..line([(20, 510), (w - 20, 150)])
    ..line([(20, 150), (w - 20, 510)]));
  put('ß', 500, ss, sr, (p, w) => p
    ..line([(h, 0), (h, a - h - c), (h + c, a - h), (w - h - 40 - e, a - h), (w - h - 40, a - h - e), (w - h - 40, 470), (w - h - 100, 410), (w - h - e, 410), (w - h, 410 - e), (w - h, h + c), (w - h - c, h), (h + 110, h)]));
  put(' ', 230, 0, 0, (p, w) {});
  // The spaces that do not break the line.
  put('\u00a0', 230, 0, 0, (p, w) {});
  put('\u202f', 130, 0, 0, (p, w) {});

  for (final (slashed, plain) in [('Ø', 'O'), ('ø', 'o')]) {
    final (w, l, r, draw) = map[plain]!;
    final top = plain == 'O' ? cap : small;
    put(slashed, w, l, r, (p, w) {
      draw(p, w);
      p.line([(34, -26), (w - 34, top + 26)], wide: weight * 0.6);
    });
  }

  // Letters with marks: the mark sits in the middle of the letter.
  void acute(Pen p, double x, double y) => p.line(
    [(x - 52, y), (x + 62, y + 118)],
    wide: weight * 0.92,
    low: y + 4,
    high: y + 130,
  );
  void grave(Pen p, double x, double y) => p.line(
    [(x + 52, y), (x - 62, y + 118)],
    wide: weight * 0.92,
    low: y + 4,
    high: y + 130,
  );
  void roof(Pen p, double x, double y) => p.line(
    [(x - 120, y - 10), (x, y + 108), (x + 120, y - 10)],
    wide: weight * 0.84,
    low: y + 4,
  );
  void points(Pen p, double x, double y) {
    final k = weight * 0.9;
    for (final s in [-1.0, 1.0]) {
      p.box(x + s * 92 - k / 2, y + 14, x + s * 92 + k / 2, y + 14 + k, cut: k * 0.28);
    }
  }

  void wave(Pen p, double x, double y) => p.line([
    (x - 140, y + 30), (x - 80, y + 90), (x + 10, y + 40), (x + 74, y + 40), (x + 140, y + 104), //
  ], wide: weight * 0.8);
  void circle(Pen p, double x, double y) {
    final k = weight * 0.6;
    p.line([
      (x - 20, y + 140), (x + 60, y + 140), (x + 60, y + 60), //
      (x + 20, y + 20), (x - 60, y + 20), (x - 60, y + 100),
    ], closed: true, wide: k);
  }

  void tail(Pen p, double x, double y) => p.line([
    (x + 10, 20), (x + 10, -50), (x + 60, -50), (x + 60, -150), (x - 60, -150), //
  ], wide: weight * 0.7);

  // An i or a j gives its dot for the mark.
  put('ı', weight, ss, ss, (p, w) => p.line([(h, small), (h, 0)]));
  void marked(String all, void Function(Pen, double, double) mark) {
    for (var i = 0; i < all.length; i += 2) {
      final from = map[all[i + 1]]!;
      final upper = all[i + 1] == all[i + 1].toUpperCase() && all[i + 1] != 'ı';
      map[all[i]] = (
        from.$1,
        from.$2,
        from.$3,
        (p, w) {
          from.$4(p, w);
          mark(p, w / 2, upper ? cap + 34 : small + 74);
        },
      );
    }
  }

  marked('áaéeíıóoúuýyÁAÉEÍIÓOÚUÝYńnŃN', acute);
  marked('àaèeìıòoùuÀAÈEÌIÒOÙU', grave);
  marked('âaêeîıôoûuÂAÊEÎIÔOÛU', roof);
  marked('äaëeïıöoüuÿyÄAËEÏIÖOÜU', points);
  marked('ñnãaõoÑNÃAÕO', wave);
  marked('åaÅA', circle);
  marked('çcÇC', tail);
  return map;
}

class Bytes {
  final BytesBuilder _out = BytesBuilder();
  void u8(int v) => _out.addByte(v & 255);
  void u16(int v) => _out.add([v >> 8 & 255, v & 255]);
  void u32(int v) => _out.add([v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255]);
  void text(String s) => _out.add(s.codeUnits);
  void all(List<int> b) => _out.add(b);
  int get length => _out.length;
  Uint8List done() => _out.toBytes();
}

Uint8List font(double weight, int heavy) {
  final map = letters(weight);
  final codes = [for (final c in map.keys) c.runes.single]..sort();
  // A bold letter is a little wider than a normal one.
  final wider = (weight - 88) * 0.42;
  final glyphs = <Glyph>[
    Glyph(480, 50, 50)..contours.addAll([
      [(50.0, 0.0), (50.0, 700.0), (530.0, 700.0), (530.0, 0.0)],
      [(110.0, 60.0), (470.0, 60.0), (470.0, 640.0), (110.0, 640.0)],
    ]),
  ];
  for (final code in codes) {
    final (w, l, r, draw) = map[String.fromCharCode(code)]!;
    final wide = w == weight || const {0x20, 0xa0, 0x202f}.contains(code) ? w : w + wider;
    final glyph = Glyph(wide, l, r);
    draw(Pen(weight, glyph), wide);
    for (final (i, c) in glyph.contours.indexed) {
      glyph.contours[i] = [for (final (x, y) in c) (x + l, y)];
    }
    glyphs.add(glyph);
  }

  final glyf = Bytes(), loca = <int>[], hmtx = Bytes();
  var x0 = 1000, y0 = 1000, x1 = -1000, y1 = -1000, points = 0, contours = 0, widest = 0;
  for (final glyph in glyphs) {
    loca.add(glyf.length);
    // Points that lie on each other after rounding would be a hole of nothing.
    final all = <List<(int, int)>>[];
    for (final c in glyph.contours) {
      final out = <(int, int)>[];
      for (final (x, y) in c) {
        final p = (x.round(), y.round());
        if (out.isEmpty || out.last != p) out.add(p);
      }
      while (out.length > 1 && out.first == out.last) {
        out.removeLast();
      }
      if (out.length > 2) all.add(out);
    }
    final flat = [for (final c in all) ...c];
    final left = flat.isEmpty ? 0 : flat.map((p) => p.$1).reduce(math.min);
    hmtx
      ..u16(glyph.advance.round())
      ..u16(left);
    widest = math.max(widest, glyph.advance.round());
    if (flat.isEmpty) continue;
    final right = flat.map((p) => p.$1).reduce(math.max);
    final low = flat.map((p) => p.$2).reduce(math.min);
    final high = flat.map((p) => p.$2).reduce(math.max);
    x0 = math.min(x0, left);
    x1 = math.max(x1, right);
    y0 = math.min(y0, low);
    y1 = math.max(y1, high);
    points = math.max(points, flat.length);
    contours = math.max(contours, all.length);
    glyf
      ..u16(all.length)
      ..u16(left)
      ..u16(low)
      ..u16(right)
      ..u16(high);
    var end = -1;
    for (final c in all) {
      glyf.u16(end += c.length);
    }
    glyf.u16(0);
    // On the curve, both ways as whole words; the first says that they overlap.
    for (var i = 0; i < flat.length; i++) {
      glyf.u8(i == 0 ? 0x41 : 0x01);
    }
    var last = 0;
    for (final (x, _) in flat) {
      glyf.u16(x - last);
      last = x;
    }
    last = 0;
    for (final (_, y) in flat) {
      glyf.u16(y - last);
      last = y;
    }
    while (glyf.length % 4 != 0) {
      glyf.u8(0);
    }
  }
  loca.add(glyf.length);

  // Runs of codes that follow each other.
  final runs = <(int, int, int)>[];
  for (final (i, code) in codes.indexed) {
    if (runs.isNotEmpty && runs.last.$2 == code - 1) {
      runs.last = (runs.last.$1, code, runs.last.$3);
    } else {
      runs.add((code, code, i + 1));
    }
  }
  final n = runs.length + 1;
  final two = math.pow(2, (math.log(n) / math.ln2).floor()).toInt();
  final cmap = Bytes()
    ..u16(0)
    ..u16(1)
    ..u16(3)
    ..u16(1)
    ..u32(12)
    ..u16(4)
    ..u16(16 + n * 8)
    ..u16(0)
    ..u16(n * 2)
    ..u16(two * 2)
    ..u16((math.log(two) / math.ln2).round())
    ..u16((n - two) * 2);
  for (final run in runs) {
    cmap.u16(run.$2);
  }
  cmap
    ..u16(0xFFFF)
    ..u16(0);
  for (final run in runs) {
    cmap.u16(run.$1);
  }
  cmap.u16(0xFFFF);
  for (final run in runs) {
    cmap.u16(run.$3 - run.$1);
  }
  cmap.u16(1);
  for (var i = 0; i < n; i++) {
    cmap.u16(0);
  }

  const up = 900, down = -240;
  final style = heavy >= 700 ? 'Bold' : 'Medium';
  final names = {
    0: 'Drawn for StudyKing.',
    1: 'N77 Cut',
    2: heavy >= 700 ? 'Bold' : 'Regular',
    3: 'N77Cut-$style',
    4: 'N77 Cut $style',
    5: 'Version 1.0',
    6: 'N77Cut-$style',
  };
  final strings = Bytes(), name = Bytes();
  name
    ..u16(0)
    ..u16(names.length)
    ..u16(6 + names.length * 12);
  names.forEach((id, text) {
    name
      ..u16(3)
      ..u16(1)
      ..u16(0x409)
      ..u16(id)
      ..u16(text.length * 2)
      ..u16(strings.length);
    for (final c in text.codeUnits) {
      strings.u16(c);
    }
  });
  name.all(strings.done());

  final head = Bytes()
    ..u32(0x10000)
    ..u32(0x10000)
    ..u32(0)
    ..u32(0x5F0F3CF5)
    ..u16(0x000B)
    ..u16(1000)
    ..u32(0)
    ..u32(0xE0000000)
    ..u32(0)
    ..u32(0xE0000000)
    ..u16(x0)
    ..u16(y0)
    ..u16(x1)
    ..u16(y1)
    ..u16(heavy >= 700 ? 1 : 0)
    ..u16(8)
    ..u16(2)
    ..u16(1)
    ..u16(0);
  final hhea = Bytes()
    ..u32(0x10000)
    ..u16(up)
    ..u16(down)
    ..u16(0)
    ..u16(widest)
    ..u16(x0)
    ..u16(0)
    ..u16(x1)
    ..u16(1);
  for (var i = 0; i < 7; i++) {
    hhea.u16(0);
  }
  hhea.u16(glyphs.length);
  final maxp = Bytes()
    ..u32(0x10000)
    ..u16(glyphs.length)
    ..u16(points)
    ..u16(contours)
    ..u16(0)
    ..u16(0)
    ..u16(2);
  for (var i = 0; i < 8; i++) {
    maxp.u16(0);
  }
  final os2 = Bytes()
    ..u16(4)
    ..u16(500)
    ..u16(heavy)
    ..u16(5)
    ..u16(0);
  for (final v in [650, 600, 0, 75, 650, 600, 0, 350, 88, 260, 0]) {
    os2.u16(v);
  }
  os2.all(List.filled(10, 0));
  for (var i = 0; i < 4; i++) {
    os2.u32(i == 0 ? 3 : 0);
  }
  os2
    ..text('N77 ')
    ..u16(heavy >= 700 ? 0x20 : 0x40)
    ..u16(codes.first)
    ..u16(codes.last)
    ..u16(up)
    ..u16(down)
    ..u16(0)
    ..u16(up)
    ..u16(-down)
    ..u32(1)
    ..u32(0)
    ..u16(small.round())
    ..u16(cap.round())
    ..u16(0)
    ..u16(32)
    ..u16(0);
  final post = Bytes()
    ..u32(0x30000)
    ..u32(0)
    ..u16(-100)
    ..u16(80);
  for (var i = 0; i < 5; i++) {
    post.u32(0);
  }
  final place = Bytes();
  loca.forEach(place.u32);
  final tables = {
    'OS/2': os2.done(),
    'cmap': cmap.done(),
    'glyf': glyf.done(),
    'head': head.done(),
    'hhea': hhea.done(),
    'hmtx': hmtx.done(),
    'loca': place.done(),
    'maxp': maxp.done(),
    'name': name.done(),
    'post': post.done(),
  };
  int sum(Uint8List b) {
    var s = 0;
    for (var i = 0; i < b.length; i += 4) {
      for (var k = 0; k < 4; k++) {
        s += (i + k < b.length ? b[i + k] : 0) << (24 - 8 * k);
      }
      s &= 0xFFFFFFFF;
    }
    return s;
  }

  final out = Bytes()
    ..u32(0x10000)
    ..u16(tables.length)
    ..u16(128)
    ..u16(3)
    ..u16(tables.length * 16 - 128);
  var at = 12 + tables.length * 16;
  tables.forEach((tag, data) {
    out
      ..text(tag)
      ..u32(sum(data))
      ..u32(at)
      ..u32(data.length);
    at += (data.length + 3) ~/ 4 * 4;
  });
  var headAt = 0;
  tables.forEach((tag, data) {
    if (tag == 'head') headAt = out.length;
    out.all(data);
    while (out.length % 4 != 0) {
      out.u8(0);
    }
  });
  final file = out.done();
  final check = (0xB1B0AFBA - sum(file)) & 0xFFFFFFFF;
  ByteData.sublistView(file).setUint32(headAt + 8, check);
  return file;
}

void main(List<String> args) {
  for (final (weight, heavy) in const [(86.0, 500), (126.0, 700)]) {
    final file = font(weight, heavy);
    File('${args[0]}/N77Cut-$heavy.ttf').writeAsBytesSync(file);
    stdout.writeln('N77Cut-$heavy.ttf ${file.length} bytes');
  }
}
