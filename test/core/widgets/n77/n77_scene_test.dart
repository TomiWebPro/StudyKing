import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/n77/n77_hour.dart';
import 'package:studyking/core/widgets/n77/n77_scene.dart';

class _EmptyBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => throw StateError('no $key');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const frame = Rect.fromLTWH(0, 0, 320, 180);

  /// The colours of a small picture of the scene.
  Future<ByteData> paint(
    N77Scene scene, {
    Brightness brightness = Brightness.dark,
    (double, double, double, double) grown = (1, 1, 1, 1),
    double lamp = 1,
    double holo = 1,
    N77Step gone = (0, 0, 0),
    int? year,
    DateTime? time,
  }) async {
    final recorder = ui.PictureRecorder();
    scene.paint(
      Canvas(recorder),
      frame,
      frame,
      gaze: Offset.zero,
      seconds: 4,
      hour: N77Hour.of(brightness),
      time: time ?? DateTime(2026, 12, 22, 20, 15),
      grown: grown,
      lamp: lamp,
      holo: holo,
      gone: gone,
      year: year,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(320, 180);
    final data = await image.toByteData();
    picture.dispose();
    image.dispose();
    return data!;
  }

  double light(ByteData data, Rect part) {
    var sum = 0.0, count = 0;
    for (var y = part.top.toInt(); y < part.bottom; y++) {
      for (var x = part.left.toInt(); x < part.right; x++) {
        final i = (y * 320 + x) * 4;
        sum += data.getUint8(i) + data.getUint8(i + 1) + data.getUint8(i + 2);
        count += 3;
      }
    }
    return sum / count / 255;
  }

  int different(ByteData a, ByteData b) {
    var count = 0;
    for (var i = 0; i < a.lengthInBytes; i += 4) {
      if ((a.getUint8(i + 1) - b.getUint8(i + 1)).abs() > 8) count++;
    }
    return count;
  }

  group('with its pictures', () {
    late N77Scene scene;
    setUpAll(() async => scene = (await N77Scene.open(rootBundle))!);
    tearDownAll(() => scene.dispose());

    test('the room is dark by night and bright by day', () async {
      final night = await paint(scene);
      final day = await paint(scene, brightness: Brightness.light);
      expect(light(night, frame), lessThan(0.2));
      expect(light(day, frame), greaterThan(0.45));
    });

    test('the city grows', () async {
      final empty = await paint(scene, grown: const (0, 0, 0, 0));
      final whole = await paint(scene);
      expect(different(empty, whole), greaterThan(2000));
    });

    test('the board shows the time, or a year', () async {
      final now = await paint(scene);
      final later = await paint(scene, time: DateTime(2026, 12, 22, 11, 48));
      final year = await paint(scene, year: 2077);
      expect(different(now, later), inInclusiveRange(5, 400));
      expect(different(now, year), inInclusiveRange(5, 400));
    });

    test('the projector and the lamps give their light to the room', () async {
      final lit = await paint(scene);
      final dark = await paint(scene, lamp: 0, holo: 0);
      const wall = Rect.fromLTWH(0, 20, 90, 100);
      expect(light(lit, wall), greaterThan(light(dark, wall)));
    });

    test('one step further shows less of the room', () async {
      final here = await paint(scene, brightness: Brightness.light);
      final there = await paint(
        scene,
        brightness: Brightness.light,
        gone: N77Scene.toBoard(3),
      );
      expect(different(here, there), greaterThan(5000));
    });
  });

  test('without its pictures there is none, and nobody is stopped', () async {
    expect(await N77Scene.open(_EmptyBundle()), isNull);
  });

  test('is shared, and gone when the last one has left', () async {
    final first = await N77Scene.take(rootBundle);
    final second = await N77Scene.take(rootBundle);
    expect(second, same(first));
    N77Scene.release();
    expect(await N77Scene.take(rootBundle), same(first));
    N77Scene.release();
    N77Scene.release();
    expect(await N77Scene.take(rootBundle), isNot(same(first)));
    N77Scene.release();
  });

  test('a light wanders over the floor and back, and never goes out', () {
    double power(double seconds) {
      final ((r, g, b), _) = N77Scene.passing(seconds);
      return r + g + b;
    }

    for (var seconds = 0.0; seconds < 80; seconds += 0.1) {
      expect(power(seconds), greaterThan(0.05), reason: 'at $seconds');
      expect(
        (power(seconds + 0.1) - power(seconds)).abs(),
        lessThan(0.03),
        reason: 'it never flashes',
      );
    }
    final (_, one) = N77Scene.passing(9.5);
    final (_, other) = N77Scene.passing(28.5);
    expect(one.$1 * other.$1, lessThan(0), reason: 'from side to side');
  });

  test('the room goes on to the right of its picture', () {
    final all = N77Scene.all(frame);
    expect(all.topLeft, frame.topLeft);
    expect(all.height, frame.height);
    expect(all.width, closeTo(frame.width * 4 / 3, 1e-9));
  });

  test('what is near grows more than what is far when the eye goes in', () {
    expect(N77Scene.nearer(frame, const (0, 0, 0)), frame);
    final closer = N77Scene.nearer(frame, const (0, 0, 3));
    expect(closer.width, greaterThan(frame.width * 1.8));
    final right = N77Scene.nearer(frame, const (1, 0, 3));
    expect(right.left, lessThan(closer.left), reason: 'it moves to the left');
    expect(right.width, closeTo(closer.width, 1e-9));
  });
}
