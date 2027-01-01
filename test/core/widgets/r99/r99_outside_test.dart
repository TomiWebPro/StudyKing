import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/sun.dart';
import 'package:studyking/core/widgets/r99/r99_dial.dart';
import 'package:studyking/core/widgets/r99/r99_gaze.dart';
import 'package:studyking/core/widgets/r99/r99_light.dart';
import 'package:studyking/core/widgets/r99/r99_outside.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';

const Size _size = Size(1920, 1080);

/// The glass of the pane that shows the tower, between its bars.
const Rect _pane = Rect.fromLTRB(1335, 250, 1470, 330);

void main() {
  late R99Gaze gaze;
  setUp(() => gaze = R99Gaze(const TestVSync()));
  tearDown(() => gaze.dispose());

  final key = GlobalKey();

  Widget window(
    R99Plate plate,
    Brightness brightness, {
    DialTime time = const DialTime.hours(6),
    Sun? sun,
  }) => Directionality(
    textDirection: TextDirection.ltr,
    child: RepaintBoundary(
      key: key,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(plate.asset(brightness), fit: BoxFit.fill),
          R99Outside(
            gaze: gaze,
            passage: ValueNotifier(R99Passage(plate)),
            brightness: brightness,
            time: time,
            sun: sun,
            fallback: const SizedBox(key: ValueKey('hands')),
          ),
        ],
      ),
    ),
  );

  /// Lets pictures and shaders load, which needs real time.
  Future<void> load(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
    }
  }

  Future<Uint8List> shoot(WidgetTester tester, Rect part) async =>
      (await tester.runAsync(() async {
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final whole = await box.toImage();
        final recorder = ui.PictureRecorder();
        Canvas(
          recorder,
        ).drawImageRect(whole, part, Offset.zero & part.size, Paint());
        final image = await recorder.endRecording().toImage(
          part.width.round(),
          part.height.round(),
        );
        final data = await image.toByteData();
        whole.dispose();
        image.dispose();
        return data!.buffer.asUint8List();
      }))!;

  double apart(Uint8List a, Uint8List b) {
    var sum = 0;
    for (var i = 0; i < a.length; i++) {
      if (i % 4 != 3) sum += (a[i] - b[i]).abs();
    }
    return sum / (a.length * 0.75);
  }

  void place(WidgetTester tester) {
    tester.view
      ..physicalSize = _size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('with the eye in the middle it is what the plate shows', (
    tester,
  ) async {
    place(tester);
    for (final (plate, brightness) in const [
      (R99Plate.practice, Brightness.dark),
      (R99Plate.focus, Brightness.dark),
      (R99Plate.home, Brightness.light),
    ]) {
      await tester.pumpWidget(window(plate, brightness));
      // The first frame has the plate only.
      expect(find.byKey(const ValueKey('hands')), findsOneWidget);
      await tester.runAsync(
        () => precacheImage(
          AssetImage(plate.asset(brightness)),
          key.currentContext!,
        ),
      );
      await tester.pump();
      final painted = await shoot(tester, R99Outside.windowIn(_size));
      await load(tester);
      expect(find.byKey(const ValueKey('hands')), findsNothing);
      final live = await shoot(tester, R99Outside.windowIn(_size));
      expect(
        apart(live, painted),
        lessThan(4),
        reason: '${plate.name} ${brightness.name}',
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('from the side other roofs are seen, in the same frame', (
    tester,
  ) async {
    place(tester);
    await tester.pumpWidget(window(R99Plate.practice, Brightness.dark));
    await load(tester);
    final middle = await shoot(tester, _pane);
    // A piece of the wall and of the bar that stands.
    const wall = Rect.fromLTRB(1160, 520, 1300, 560);
    final before = await shoot(tester, wall);

    gaze.turn(const Offset(0.3, 0));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(gaze.eye.dx, lessThan(-0.4));
    expect(apart(await shoot(tester, _pane), middle), greaterThan(5));
    expect(apart(await shoot(tester, wall), before), 0);
    gaze.rest();
    await tester.pumpAndSettle();
    expect(apart(await shoot(tester, _pane), middle), lessThan(0.5));
  });

  testWidgets('the sun over the reader lights the town, not the frame', (
    tester,
  ) async {
    place(tester);
    const sky = Rect.fromLTRB(1215, 130, 1300, 220);
    // The bar that stands, in the middle of the window.
    const bar = Rect.fromLTRB(1317, 260, 1324, 320);
    double bright(Uint8List pixels) =>
        pixels.fold(0, (sum, value) => sum + value) / pixels.length;

    await tester.pumpWidget(window(R99Plate.home, Brightness.dark));
    await load(tester);
    final plain = await shoot(tester, sky), frame = await shoot(tester, bar);
    await tester.pumpWidget(
      window(R99Plate.home, Brightness.dark, sun: const Sun(height: -40)),
    );
    // The light turns, it is not switched.
    await tester.pump(const Duration(milliseconds: 100));
    final turning = await shoot(tester, sky);
    await tester.pumpAndSettle();
    final deep = await shoot(tester, sky);
    expect(bright(deep), lessThan(bright(plain) - 10));
    expect(bright(turning), greaterThan(bright(deep) + 5));
    expect(apart(frame, await shoot(tester, bar)), lessThan(3));

    // A minute later it only goes on a little, and that at once.
    await tester.pumpWidget(
      window(R99Plate.home, Brightness.dark, sun: const Sun(height: -39.8)),
    );
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('the tower tells the time', (tester) async {
    place(tester);
    // The dial, in pixels of the plate.
    const dial = Rect.fromLTRB(1385, 297, 1426, 338);
    await tester.pumpWidget(window(R99Plate.practice, Brightness.dark));
    await load(tester);
    final six = await shoot(tester, dial);
    await tester.pumpWidget(
      window(
        R99Plate.practice,
        Brightness.dark,
        time: const DialTime.hours(9.25),
      ),
    );
    final later = await shoot(tester, dial);
    expect(apart(six, later), greaterThan(4));
    double darkness(Uint8List pixels, Rect part) {
      var sum = 0.0, n = 0;
      for (var y = part.top.toInt(); y < part.bottom; y++) {
        for (var x = part.left.toInt(); x < part.right; x++, n++) {
          sum += 255 - pixels[(y * 41 + x) * 4];
        }
      }
      return sum / n;
    }

    // At a quarter past nine both hands lie, and at six they stand.
    const lying = Rect.fromLTRB(26, 18, 34, 23),
        standing = Rect.fromLTRB(18, 26, 23, 32);
    expect(darkness(later, lying), greaterThan(darkness(six, lying) + 20));
    expect(
      darkness(six, standing),
      greaterThan(darkness(later, standing) + 20),
    );
  });
}
