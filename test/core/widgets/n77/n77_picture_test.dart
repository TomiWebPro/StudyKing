import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_hologram.dart';
import 'package:studyking/core/widgets/n77/n77_picture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const whole = Rect.fromLTWH(0, 0, 320, 180);

  Future<ByteData> draw(void Function(Canvas canvas) paint) async {
    final recorder = ui.PictureRecorder();
    paint(Canvas(recorder));
    final picture = recorder.endRecording();
    final image = await picture.toImage(320, 180);
    final data = (await image.toByteData())!;
    picture.dispose();
    image.dispose();
    return data;
  }

  int alpha(ByteData data, int x, int y) =>
      data.getUint8((y * 320 + x) * 4 + 3);

  test('the thing never turns far', () {
    for (var second = 0.0; second < 60; second += 0.5) {
      expect(N77Picture.turnAt(second), inInclusiveRange(-0.09, 0.33));
    }
  });

  test('the lens is bright long before the thing is there', () {
    expect(N77Picture.light(0), 0);
    expect(N77Picture.light(0.2), greaterThan(0.6));
    expect(N77Picture.light(0.4), 1);
    expect(N77Picture.light(1), 1);
  });

  for (final (name, style, day) in [
    ('night', N77Style.night, 0.0),
    ('day', N77Style.day, 1.0),
  ]) {
    test('the light is there before the thing by $name', () async {
      final hologram = (await N77Hologram.open(rootBundle))!;
      Future<int> amount(double rise, double day) async {
        final data = await draw(
          (canvas) => N77Picture.thing(
            canvas,
            whole,
            hologram: hologram,
            style: style,
            from: 0,
            share: rise - 1,
            rise: rise,
            gaze: Offset.zero,
            seconds: 0,
            day: day,
            pixel: 1,
          ),
        );
        var sum = 0;
        for (var i = 3; i < data.lengthInBytes; i += 4) {
          sum += data.getUint8(i);
        }
        return sum;
      }

      final none = await amount(0, day), some = await amount(0.3, day);
      final all = await amount(1, day);
      expect(some, greaterThan(none));
      expect(all, greaterThan(some));
      expect(await amount(1, 0.5), 0, reason: 'between night and day');
    });
  }

  test('the wall runs out softly where it ends before the screen', () async {
    const ground = Color(0xFF090B10);
    final data = await draw(
      (canvas) => N77Picture.ends(
        canvas,
        const Rect.fromLTWH(40, 0, 400, 180),
        whole,
        ground,
      ),
    );
    expect(alpha(data, 41, 90), greaterThan(240));
    expect(alpha(data, 110, 90), inInclusiveRange(90, 160));
    expect(alpha(data, 300, 90), 0);

    final none = await draw(
      (canvas) => N77Picture.ends(canvas, whole.inflate(10), whole, ground),
    );
    expect(alpha(none, 2, 90), 0);
  });
}
