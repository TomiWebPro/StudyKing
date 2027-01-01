import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_give.dart';
import 'package:studyking/core/widgets/r99/r99_landing.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';

/// What is painted around the foot of an object, over grey.
Future<Uint8List> _picture(
  R99Give give,
  Brightness brightness, [
  R99Plate plate = R99Plate.focus,
]) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawColor(const Color(0xFF808080), BlendMode.src)
    ..translate(-700, -300);
  R99Landing.paint(canvas, R99Build.of(plate), give, brightness: brightness);
  final image = await recorder.endRecording().toImage(500, 420);
  final data = await image.toByteData();
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('a landing is seen, and then nothing is left of it '
        '(${brightness.name})', (tester) async {
      final give = R99Give(tester);
      addTearDown(give.dispose);
      Future<(int, int)> seen() async {
        final pixels = (await tester.runAsync(
          () => _picture(give, brightness),
        ))!;
        var darker = 0, lighter = 0;
        for (var i = 0; i < pixels.length; i += 4) {
          if (pixels[i] < 0x80 - 3) darker++;
          if (pixels[i] > 0x80 + 3) lighter++;
        }
        return (darker, lighter);
      }

      expect(await seen(), (0, 0));
      give.land();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final (shadow, light) = await seen();
      expect(shadow, greaterThan(500), reason: 'the shadow under it');
      expect(light, greaterThan(5), reason: 'the dust');

      await tester.pump(const Duration(seconds: 2));
      expect(await seen(), (0, 0));
    });
  }

  testWidgets('a drawer that stands out hides the ground behind it', (
    tester,
  ) async {
    final give = R99Give(tester);
    addTearDown(give.dispose);
    give.land();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final pixels = (await tester.runAsync(
      () => _picture(give, Brightness.light, R99Plate.subjects),
    ))!;
    bool isTouched(int x, int y) =>
        (pixels[((y - 300) * 500 + x - 700) * 4] - 0x80).abs() > 3;
    var beside = 0;
    for (var y = 625; y < 700; y++) {
      for (var x = 740; x < 980; x++) {
        // The front of the drawer.
        if (y < 662) expect(isTouched(x, y), isFalse, reason: '$x $y');
      }
      for (var x = 1050; x < 1150; x++) {
        if (isTouched(x, y)) beside++;
      }
    }
    expect(beside, greaterThan(100), reason: 'the plinth beside the chest');
    await tester.pump(const Duration(seconds: 2));
  });
}
