import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/n77/n77_body.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ByteData data;
  late N77Body body;
  setUpAll(() async {
    data = await rootBundle.load('assets/n77/objects.body');
    body = N77Body(data);
  });

  /// The colours of a picture of one thing that is there up to [level].
  Future<ByteData> paint(int index, {int? level, bool day = false}) async {
    final recorder = ui.PictureRecorder();
    body.paint(
      Canvas(recorder),
      index,
      Float32List(N77Body.levels)..fillRange(0, level ?? N77Body.levels, 1),
      eye: (
        c: 1,
        s: 0,
        x: 0,
        y: 0,
        z: 0,
        ex: 0,
        ey: 0.6,
        ez: 4,
        left: 100,
        top: 180,
        scale: 130,
      ),
      strength: 1,
      day: day,
      wide: 1,
      band: -9,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(200, 200);
    final colors = (await image.toByteData())!;
    picture.dispose();
    image.dispose();
    return colors;
  }

  int count(ByteData colors, bool Function(int r, int g, int b, int a) test) {
    var sum = 0;
    for (var i = 0; i < colors.lengthInBytes; i += 4) {
      if (test(
        colors.getUint8(i),
        colors.getUint8(i + 1),
        colors.getUint8(i + 2),
        colors.getUint8(i + 3),
      )) {
        sum++;
      }
    }
    return sum;
  }

  int seen(ByteData colors) => count(colors, (_, _, _, a) => a > 128);

  test('there is a solid for each tab', () async {
    expect(body.length, 5);
    for (var i = 0; i < body.length; i++) {
      expect(seen(await paint(i)), greaterThan(1500), reason: 'thing $i');
    }
  });

  test('it is there as far as it is said to be', () async {
    final whole = seen(await paint(0));
    final half = seen(await paint(0, level: N77Body.levels ~/ 2));
    expect(half, inExclusiveRange(whole ~/ 6, whole * 5 ~/ 6));
    expect(seen(await paint(0, level: 0)), 0);
  });

  test('it is of light by night, and pale by day, with lit windows', () async {
    bool window(int r, int g, int b, int a) => a > 128 && r > b + 60;
    final night = await paint(0), day = await paint(0, day: true);
    expect(count(night, window), greaterThan(5));
    expect(count(day, window), greaterThan(5));
    int sum(ByteData colors) =>
        count(colors, (r, g, b, a) => a > 128 && r + g + b > 420);
    expect(sum(day), greaterThan(sum(night) * 2));
  });

  test('a thing that is not there is not drawn', () async {
    expect(seen(await paint(body.length)), 0);
  });

  test('something else is not taken for solids', () {
    expect(
      () => N77Body(ByteData.sublistView(data, 0, data.lengthInBytes - 4)),
      throwsA(anything),
    );
  });
}
