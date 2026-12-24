import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_cloth.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
}

/// The colours of a block of cloth, [scale] pixels to a logical one.
Future<List<Color>> _swatch(
  R99Style style, {
  double scale = 3,
  Size size = const Size(100, 48),
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale);
  final rect = Offset.zero & size;
  paintCloth(
    canvas,
    Path()..addRect(rect),
    rect,
    style.accent,
    pixelRatio: scale,
    dark: style.isDark,
  );
  final image = await recorder.endRecording().toImage(
    (size.width * scale).round(),
    (size.height * scale).round(),
  );
  final bytes = (await image.toByteData())!;
  return [
    for (var i = 0; i < bytes.lengthInBytes; i += 4)
      Color.fromARGB(
        255,
        bytes.getUint8(i),
        bytes.getUint8(i + 1),
        bytes.getUint8(i + 2),
      ),
  ];
}

void main() {
  setUpAll(() => R99Weave.load(3));

  test('a thread is at least two pixels wide', () {
    expect(R99Weave.pitchAt(1), 2);
    expect(R99Weave.pitchAt(2), 3);
    expect(R99Weave.pitchAt(3), 5);
  });

  test('the cloth is plain until its weave is ready, and says when', () async {
    var told = 0;
    void tell() => told++;
    R99Weave.ready.addListener(tell);
    addTearDown(() => R99Weave.ready.removeListener(tell));
    expect(R99Weave.shader(2, Offset.zero), isNull);
    await R99Weave.load(2);
    expect(told, 1);
    expect(R99Weave.shader(2, Offset.zero), isNotNull);
    // It is made once.
    await R99Weave.load(2);
    expect(told, 1);
  });

  for (final style in [R99Style.night, R99Style.paperDay]) {
    final name = style.isDark ? 'at night' : 'by day';

    testWidgets('a label can be read on every thread $name', (tester) async {
      final colors = (await tester.runAsync(() => _swatch(style)))!;
      final worst = colors
          .toSet()
          .map((color) => _contrast(style.onAccent, color))
          .reduce((a, b) => a < b ? a : b);
      expect(worst, greaterThanOrEqualTo(4.5));
    });

    testWidgets('small things are too small for threads $name', (tester) async {
      final (large, small) = (await tester.runAsync(
        () async => (
          await _swatch(style),
          await _swatch(style, size: const Size(100, 30)),
        ),
      ))!;
      // Without threads there is nothing but the fall of the light.
      expect(small.toSet().length, lessThan(large.toSet().length / 2));
    });
  }

  testWidgets('light and shade come from the upper left', (tester) async {
    final colors = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      paintLitEdge(
        canvas,
        const Rect.fromLTWH(0, 0, 60, 40),
        const Color(0xFFFFFFFF),
        width: 1,
      );
      final image = await recorder.endRecording().toImage(60, 40);
      return (await image.toByteData())!;
    }))!;
    int alpha(int x, int y) => colors.getUint8((y * 60 + x) * 4 + 3);
    expect(alpha(3, 0), greaterThan(200));
    expect(alpha(0, 3), greaterThan(200));
    expect(alpha(57, 0), lessThan(40));
    expect(alpha(0, 38), lessThan(40));
    expect(alpha(59, 20), 0);
    expect(alpha(30, 39), 0);
  });
}
