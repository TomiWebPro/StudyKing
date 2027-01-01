import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_rain.dart';

const _size = Size(100, 200);
const _pane = RainPane(
  spring: 0.3,
  across: [(0.5, 0.55)],
  down: [(0.48, 0.52)],
);

/// Whether a point is seen through the glass, asked point by point.
bool _seen(double x, double y) {
  final u = x / _size.width, v = y / _size.height;
  if (u < 0 || u > 1 || v < 0 || v > 1) return false;
  if (u > 0.48 && u < 0.52 || v > 0.5 && v < 0.55) return false;
  if (v >= 0.3) return true;
  final w = u * 2 - 1, h = (v - 0.3) / 0.3;
  return w * w + h * h <= 1;
}

List<(double, double)> _cut(double x, double y, double u, double v) {
  final parts = <(double, double)>[];
  _pane.cut(_size, x, y, u, v, (from, to) => parts.add((from, to)));
  return parts;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a drop is cut exactly where the glass ends', () {
    final random = math.Random(7);
    for (var i = 0; i < 400; i++) {
      final x = random.nextDouble() * 140 - 20;
      final y = random.nextDouble() * 280 - 40;
      final u = x + random.nextDouble() * 80 - 40;
      final v = y + random.nextDouble() * 120 - 60;
      final parts = _cut(x, y, u, v);
      for (var k = 0; k <= 200; k++) {
        final t = k / 200;
        // On an edge both answers are right.
        final near = parts.any(
          (p) => (t - p.$1).abs() < 1e-3 || (t - p.$2).abs() < 1e-3,
        );
        if (near) continue;
        final px = x + (u - x) * t, py = y + (v - y) * t;
        final edge = [
          for (final d in const [-1e-6, 1e-6]) _seen(px + d, py + d),
        ];
        if (edge.first != edge.last) continue;
        expect(
          parts.any((p) => t > p.$1 && t < p.$2),
          _seen(px, py),
          reason: 'line $i ($x, $y)-($u, $v) at $t',
        );
      }
    }
  });

  test('a drop that crosses a bar goes on behind it', () {
    final parts = _cut(20, 80, 20, 130);
    expect(parts, hasLength(2));
    expect(parts.first.$2, closeTo(0.4, 1e-9));
    expect(parts.last.$1, closeTo(0.6, 1e-9));
  });

  test('nothing is drawn beside the arch', () {
    expect(_cut(1, 1, 3, 12), isEmpty);
    expect(_cut(-10, 100, -2, 150), isEmpty);
  });

  test('no rain falls on the bars or the wall', () async {
    final recorder = ui.PictureRecorder();
    RainField(seed: 3, density: 3).paint(
      Canvas(recorder),
      _size,
      color: const Color(0xFFFFFFFF),
      travel: 0.37,
      stretch: 0.6,
      pane: _pane,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(100, 200);
    final Uint8List pixels = (await image.toByteData())!.buffer.asUint8List();
    double alpha(int x, int y) => pixels[(y * 100 + x) * 4 + 3] / 255;
    var on = 0.0;
    for (var y = 0; y < 200; y++) {
      for (var x = 0; x < 100; x++) {
        // A line is as wide as a pixel or two, so it may reach over an edge.
        final far = [
          for (final (dx, dy) in const [(-2, 0), (2, 0), (0, -2), (0, 2)])
            _seen(x + 0.5 + dx, y + 0.5 + dy),
        ].every((seen) => !seen);
        if (far && !_seen(x + 0.5, y + 0.5)) {
          expect(alpha(x, y), 0, reason: '($x, $y)');
        }
        on += alpha(x, y);
      }
    }
    expect(on, greaterThan(20), reason: 'it does rain');
    image.dispose();
    picture.dispose();
  });
}
