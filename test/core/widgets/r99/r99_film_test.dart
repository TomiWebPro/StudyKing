import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_film.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/core/widgets/r99/r99_sand.dart';

const _night = R99Reel(R99Plate.home, R99Plate.subjects, Brightness.dark);

R99Film _film([R99Reel reel = _night]) =>
    R99Film.parse(ByteData.sublistView(File(reel.asset).readAsBytesSync()));

/// Lets the decoder finish what has been asked of it.
Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 150));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every two plates have a film between them, by night and by day', () {
    for (final from in R99Plate.values) {
      for (final to in R99Plate.values) {
        if (from == to) continue;
        for (final brightness in Brightness.values) {
          final reel = R99Reel(from, to, brightness);
          final file = File(reel.asset);
          expect(file.existsSync(), isTrue, reason: file.path);
          expect(
            file.lengthSync(),
            lessThan(960 * 1024),
            reason: '${file.path} is shipped to every phone',
          );
          expect(_film(reel).length, greaterThan(40), reason: file.path);
        }
      }
    }
  });

  test('no moment of a film is lost and none is shown twice', () {
    final length = _film().length;
    final random = math.Random(1);
    final shown = List.filled(length, 0.0);
    var at = 0.0;
    while (at < length - 1) {
      final next = math.min(length - 1.0, at + 1 + 4 * random.nextDouble());
      final shares = R99Strip.sharesOf(at, next, length);
      expect(shares.values.reduce((a, b) => a + b), closeTo(1, 1e-9));
      shares.forEach((frame, share) => shown[frame] += share * (next - at));
      at = next;
    }
    // Half of the first and of the last frame lie outside of the film.
    for (var i = 2; i < length - 2; i++) {
      expect(shown[i], closeTo(1, 1e-9), reason: 'frame $i');
    }
  });

  test('a film that runs slowly goes from frame to frame without a step', () {
    double middle(double from, double to) {
      var sum = 0.0;
      R99Strip.sharesOf(from, to, 73).forEach((i, share) => sum += i * share);
      return sum;
    }

    for (var at = 10.0; at < 12; at += 0.1) {
      expect(middle(at, at + 0.1), closeTo(at + 0.05, 1e-6));
    }
    expect(R99Strip.sharesOf(72, 72, 73), {72: closeTo(1, 1e-9)});
    expect(R99Strip.sharesOf(0, 0, 73), {0: closeTo(1, 1e-9)});
  });

  test('a spring pulls the change along, not the frames', () {
    expect(R99Reel.placeOf(0), 0);
    expect(R99Reel.placeOf(1), 1);
    // Little happens in the first frames, so they are over quickly.
    expect(R99Reel.placeOf(0.05), greaterThan(0.09));
    var before = 0.0;
    for (var x = 0.01; x <= 1; x += 0.01) {
      final place = R99Reel.placeOf(x);
      expect(place, greaterThan(before));
      expect(place - before, lessThan(0.06));
      before = place;
    }
  });

  test('the glass has a level for every part of a session', () {
    for (final brightness in Brightness.values) {
      final file = File(R99Sand.assetFor(brightness));
      expect(file.existsSync(), isTrue, reason: file.path);
      final film = R99Film.parse(ByteData.sublistView(file.readAsBytesSync()));
      expect(film.length, 25, reason: file.path);
      expect(file.lengthSync(), lessThan(720 * 1024), reason: file.path);
    }
  });

  test(
    'the grain is as fine as that of a plate, and changes no light',
    () async {
      for (final brightness in Brightness.values) {
        await R99Grain.prepare(brightness);
        final tile = R99Grain.of(brightness)!;
        final pixels = (await tile.toByteData())!.buffer.asUint8List();
        // What it does to the wall of the room.
        final wall = brightness == Brightness.dark ? 40.0 : 155.0;
        var sum = 0.0, squares = 0.0;
        for (var i = 0; i < pixels.length; i += 4) {
          final change = pixels[i] - wall * pixels[i + 3] / 255;
          sum += change;
          squares += change * change;
        }
        final count = pixels.length / 4;
        expect((sum / count).abs(), lessThan(0.6), reason: '$brightness');
        expect(math.sqrt(squares / count), inInclusiveRange(0.5, 4));
      }
    },
  );

  test('the way back is the same film, run backwards', () {
    const back = R99Reel(R99Plate.subjects, R99Plate.home, Brightness.dark);
    expect(back.asset, _night.asset);
    expect(_night.backwards, isFalse);
    expect(back.backwards, isTrue);
  });

  test('the light of the room changes inside the film', () {
    expect(R99Reel.light(0), 0);
    expect(R99Reel.light(0.5), closeTo(0.5, 1e-9));
    expect(R99Reel.light(1), 1);
    for (var t = 0.0; t < 1; t += 0.05) {
      expect(R99Reel.light(t + 0.05), greaterThanOrEqualTo(R99Reel.light(t)));
    }
  });

  test('something that is not a whole film is refused', () {
    final bytes = File(_night.asset).readAsBytesSync();
    final broken = Uint8List.fromList(bytes)..[0] = 0;
    for (final data in [
      Uint8List(3),
      broken,
      bytes.sublist(0, bytes.length - 1),
    ]) {
      expect(
        () => R99Film.parse(ByteData.sublistView(data)),
        throwsFormatException,
      );
    }
  });

  test('its pictures fit the part of the plate they cover', () async {
    final film = _film();
    for (final i in [0, film.length ~/ 2, film.length - 1]) {
      final picture = await film.decode(i);
      const stage = R99Reel.stage;
      expect(
        picture.width / picture.height,
        closeTo(stage.width / stage.height * 16 / 9, 0.01),
      );
      picture.dispose();
    }
  });

  group('a strip', () {
    test('has the first picture before it runs, and never a hole', () async {
      final strip = R99Strip(_film());
      addTearDown(strip.dispose);
      expect(strip.pictures, isEmpty);
      await strip.warm();
      final (first, share) = strip.pictures.single;
      expect(share, 1);

      // The moment is ahead of the decoder: the last picture stays.
      strip.seek(0.5);
      expect(strip.pictures, isNotEmpty);
      await _settle();
      expect(strip.pictures, isNotEmpty);
      expect(first.debugDisposed, isTrue, reason: 'it is long over');
    });

    test('runs from the last picture to the first on the way back', () async {
      final film = _film();
      final strip = R99Strip(film, backwards: true);
      addTearDown(strip.dispose);
      await strip.warm(1);
      final last = await film.decode(film.length - 1);
      addTearDown(last.dispose);
      final shown = (await strip.pictures.single.$1.toByteData())!.buffer
          .asUint8List();
      expect(shown, (await last.toByteData())!.buffer.asUint8List());
    });

    test('lets go of everything when it is closed', () async {
      final strip = R99Strip(_film());
      await strip.warm();
      final (picture, _) = strip.pictures.single;
      strip
        ..seek(0.2)
        ..dispose();
      await _settle();
      expect(picture.debugDisposed, isTrue);
      expect(strip.pictures, isEmpty);
    });
  });
}
