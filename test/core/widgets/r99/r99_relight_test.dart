import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_picture.dart';
import 'package:studyking/core/widgets/r99/r99_relight.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ui.Image> plateOf(R99Plate plate) async => decodePicture(
    (await rootBundle.load(plate.asset(Brightness.dark))).buffer.asUint8List(),
  );

  Future<Uint8List> pixels(void Function(Canvas canvas) draw, Rect part) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..translate(-part.left, -part.top);
    draw(canvas);
    final image = await recorder.endRecording().toImage(
      part.width.round(),
      part.height.round(),
    );
    final data = await image.toByteData();
    image.dispose();
    return data!.buffer.asUint8List();
  }

  double apart(Uint8List a, Uint8List b) {
    var sum = 0;
    for (var i = 0; i < a.length; i++) {
      if (i % 4 != 3) sum += (a[i] - b[i]).abs();
    }
    return sum / (a.length * 0.75);
  }

  double bright(Uint8List pixels) {
    var sum = 0;
    for (var i = 0; i < pixels.length; i += 4) {
      sum += pixels[i] + pixels[i + 1] + pixels[i + 2];
    }
    return sum / (pixels.length * 0.75);
  }

  test(
    'every plate has its light measured, and it turns with the lamp',
    () async {
      final relight = (await R99Relight.open())!;
      addTearDown(relight.dispose);
      for (final plate in R99Plate.values) {
        final picture = await plateOf(plate);
        final measures = (await R99Relight.measures(rootBundle, plate))!;
        expect((measures.width, measures.height), (1280, 1830));

        // The wall and the object above the plinth.
        const part = Rect.fromLTRB(560, 120, 1130, 760);
        Future<Uint8List> lit(Offset lamp, [Rect at = part]) =>
            pixels((canvas) {
              relight.aim(plate, picture, measures, lamp);
              canvas.drawRect(at, Paint()..shader = relight.shader);
            }, at);
        Future<Uint8List> plain([Rect at = part]) => pixels(
          (canvas) => canvas.drawImage(picture, Offset.zero, Paint()),
          at,
        );

        // Hanging where the renderer hung it, it changes nothing.
        expect(
          apart(await lit(Offset.zero), await plain()),
          lessThan(1),
          reason: plate.name,
        );

        final left = await lit(const Offset(-0.8, 0)),
            right = await lit(const Offset(0.8, 0));
        expect(apart(left, right), greaterThan(4), reason: plate.name);
        // It is the same lamp: there is not more or less light in the room.
        expect(bright(left) / bright(right), inInclusiveRange(0.75, 1.33));

        // The pool goes to the other side, away from the lamp.
        const rim = Rect.fromLTRB(630, 260, 700, 420);
        expect(
          bright(await lit(const Offset(0.9, 0), rim)),
          greaterThan(bright(await lit(const Offset(-0.9, 0), rim))),
          reason: plate.name,
        );

        // The moon on the floor turns too.
        const floor = Rect.fromLTRB(1000, 800, 1400, 1000);
        expect(
          apart(await lit(Offset.zero, floor), await plain(floor)),
          lessThan(1),
        );
        expect(
          apart(await lit(const Offset(0.9, 0), floor), await plain(floor)),
          greaterThan(1),
          reason: plate.name,
        );
        picture.dispose();
        measures.dispose();
      }
    },
  );

  test('what hangs still is drawn once and looks the same', () async {
    const plate = R99Plate.practice, lamp = Offset(0.6, -0.3);
    final relight = (await R99Relight.open())!;
    final picture = await plateOf(plate);
    final measures = (await R99Relight.measures(rootBundle, plate))!;
    final print = R99Print();
    addTearDown(() {
      print.dispose();
      relight.dispose();
      picture.dispose();
      measures.dispose();
    });
    var drawn = 0;
    void follow(Offset lamp) => print.follow(plate, lamp, () {
      drawn++;
      return (relight..aim(plate, picture, measures, lamp)).draw(picture);
    });

    final done = Completer<void>();
    print.addListener(done.complete);
    follow(const Offset(0.5, -0.3));
    follow(lamp);
    expect(print.of(plate, lamp), isNull);
    await done.future;
    follow(lamp);
    expect(drawn, 1);

    final parts = print.of(plate, lamp)!;
    expect(parts, hasLength(2));
    for (final (:place, :image) in parts) {
      final kept = (await image.toByteData())!.buffer.asUint8List();
      final anew = await pixels((canvas) {
        relight.aim(plate, picture, measures, lamp);
        canvas.drawRect(place, Paint()..shader = relight.shader);
      }, place);
      expect(apart(kept, anew), lessThan(0.1));
    }

    // For any other lamp it is worth nothing.
    expect(print.of(plate, const Offset(0.61, -0.3)), isNull);
    expect(print.of(R99Plate.home, lamp), isNull);
    follow(Offset.zero);
    expect(print.of(plate, lamp), isNull);
    // In the middle the plate itself is right.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(drawn, 1);
  });

  test('a plate without measures keeps its light', () async {
    expect(await R99Relight.measures(_Empty(), R99Plate.home), isNull);
  });
}

class _Empty extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => throw FlutterError('no $key');
}
