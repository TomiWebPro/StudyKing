import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/n77/n77_hologram.dart';

class _EmptyBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => throw StateError('no $key');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const frame = Rect.fromLTWH(0, 0, 640, 360);
  late N77Hologram hologram;
  setUpAll(() async => hologram = (await N77Hologram.open(rootBundle))!);

  /// How much is drawn in each of [rows] bands, from the top.
  Future<List<int>> paint({
    required int from,
    int? to,
    double share = 0,
    double strength = 1,
    double day = 0,
    int rows = 4,
  }) async {
    final recorder = ui.PictureRecorder();
    hologram.paint(
      Canvas(recorder),
      frame,
      from: from,
      to: to,
      share: share,
      strength: strength,
      day: day,
      gaze: Offset.zero,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(640, 360);
    final data = (await image.toByteData())!;
    picture.dispose();
    image.dispose();
    final sums = List.filled(rows, 0);
    for (var y = 0; y < 360; y++) {
      for (var x = 0; x < 640; x++) {
        if (data.getUint8((y * 640 + x) * 4 + 3) > 24) sums[y * rows ~/ 360]++;
      }
    }
    return sums;
  }

  int all(List<int> rows) => rows.fold(0, (a, b) => a + b);

  test('there is one thing for each tab, and each is seen', () async {
    expect(hologram.objects, 5);
    for (var i = 0; i < 5; i++) {
      expect(all(await paint(from: i)), greaterThan(800), reason: 'thing $i');
    }
  });

  test('by day it is drawn with ink', () async {
    expect(all(await paint(from: 2, day: 1)), greaterThan(800));
  });

  test('between night and day there is nothing', () async {
    expect(all(await paint(from: 0, strength: 0)), 0);
  });

  test('a change begins with one thing and ends with the other', () async {
    final from = await paint(from: 0), to = await paint(from: 2);
    expect(await paint(from: 0, to: 2), from);
    expect(await paint(from: 0, to: 2, share: 1), to);
    final half = await paint(from: 0, to: 2, share: 0.5);
    expect(half, isNot(from));
    expect(half, isNot(to));
  });

  test('it rises from the lens', () async {
    final low = await paint(from: 2, share: -0.85);
    final up = await paint(from: 2);
    expect(low.first + low[1], lessThan(up.first + up[1]));

    final lens = await paint(from: 2, share: -1);
    expect(all(lens), lessThan(all(up) / 2));
    expect(lens.first + lens[1], 0);
  });

  test('a change that is given up goes on from where it is', () async {
    final half = await paint(from: 0, to: 2, share: 0.5);
    final kept = hologram.keep();
    expect(kept, greaterThanOrEqualTo(hologram.objects));
    // Loose lines are a little brighter, so only the place is the same.
    final now = await paint(from: kept);
    for (var i = 0; i < half.length; i++) {
      expect(now[i], closeTo(half[i], 400), reason: 'band $i');
    }
    expect(await paint(from: kept, to: 3, share: 1), await paint(from: 3));
    expect(hologram.keep(), isNot(kept));
  });

  test('the place of a part moves with the eye and with the thing', () {
    const at = (0.2, 0.5, -0.2);
    final here = N77Hologram.project(at, frame, Offset.zero);
    expect(frame.contains(here), isTrue);
    expect(
      N77Hologram.project(at, frame, const Offset(1, 0)).dx,
      isNot(closeTo(here.dx, 0.5)),
    );
    expect(
      N77Hologram.project(at, frame, Offset.zero, turn: 0.6).dx,
      isNot(closeTo(here.dx, 0.5)),
    );
    expect(
      N77Hologram.project(at, frame.shift(const Offset(30, 0)), Offset.zero),
      here + const Offset(30, 0),
    );
  });

  test('a file that is no scan is refused', () async {
    expect(() => N77Hologram(ByteData(100)), throwsFormatException);
    expect(await N77Hologram.open(_EmptyBundle()), isNull);
  });
}
