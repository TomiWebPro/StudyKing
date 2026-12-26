import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_gaze.dart';

void main() {
  late R99Gaze gaze;
  late StreamController<Offset> phone;

  setUp(() {
    gaze = R99Gaze(const TestVSync());
    phone = StreamController.broadcast(sync: true);
  });
  tearDown(() => gaze.dispose());

  Widget eyes({bool lit = true, bool still = false, bool shown = true}) =>
      MediaQuery(
        data: MediaQueryData(
          size: const Size(800, 600),
          disableAnimations: still,
        ),
        child: TickerMode(
          enabled: shown,
          child: R99Eyes(
            gaze: gaze,
            lit: lit,
            turns: (_) => phone.stream,
            child: const SizedBox.expand(),
          ),
        ),
      );

  Future<void> wait(WidgetTester tester, Duration time) async {
    for (var t = Duration.zero; t < time; t += _frame) {
      await tester.pump(_frame);
    }
  }

  /// Lets it come to rest before the test ends.
  Future<void> settle(WidgetTester tester) async {
    gaze.rest();
    await wait(tester, const Duration(seconds: 3));
    expect(tester.hasRunningAnimations, isFalse);
  }

  testWidgets('the eye goes round the phone the other way', (tester) async {
    await tester.pumpWidget(eyes());
    // Its right side goes away from the viewer.
    phone.add(const Offset(0.1, 0));
    await wait(tester, const Duration(milliseconds: 300));
    expect(gaze.eye.dx, lessThan(-0.15));
    expect(gaze.eye.dy, 0);
    await settle(tester);
  });

  testWidgets('it never goes too far, and forgets where it was', (
    tester,
  ) async {
    await tester.pumpWidget(eyes());
    for (var i = 0; i < 40; i++) {
      phone.add(const Offset(0.1, 0.1));
      await tester.pump(_frame);
      expect(gaze.eye.distance, lessThan(1.05));
    }
    expect(gaze.eye.distance, greaterThan(0.8));
    // Held like this, it becomes the new straight ahead, and nothing wakes the
    // screen any more.
    await wait(tester, const Duration(seconds: 40));
    expect(gaze.eye, Offset.zero);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('it moves without a jerk', (tester) async {
    await tester.pumpWidget(eyes());
    phone.add(const Offset(0.4, 0));
    var last = 0.0, step = 0.0;
    for (var i = 0; i < 60; i++) {
      await tester.pump(_frame);
      final next = gaze.eye.dx - last;
      expect((next - step).abs(), lessThan(0.05), reason: 'frame $i');
      step = next;
      last = gaze.eye.dx;
    }
    await settle(tester);
  });

  testWidgets('a mouse holds it, a finger does not', (tester) async {
    await tester.pumpWidget(eyes());
    final finger = await tester.startGesture(const Offset(700, 300));
    await wait(tester, const Duration(milliseconds: 500));
    expect(gaze.eye, Offset.zero);
    await finger.up();

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 300));
    await mouse.moveTo(const Offset(800, 300));
    await wait(tester, const Duration(seconds: 3));
    expect(gaze.eye.dx, closeTo(0.85, 0.01));
    expect(gaze.eye.dy, closeTo(0, 0.01));
    expect(tester.hasRunningAnimations, isFalse);
    await mouse.removePointer();
  });

  testWidgets('nobody listens when nothing may move', (tester) async {
    await tester.pumpWidget(eyes());
    expect(phone.hasListener, isTrue);
    phone.add(const Offset(0.2, 0));
    await wait(tester, const Duration(milliseconds: 200));
    expect(gaze.eye, isNot(Offset.zero));

    for (final hidden in [
      eyes(lit: false),
      eyes(still: true),
      eyes(shown: false),
    ]) {
      await tester.pumpWidget(eyes());
      expect(phone.hasListener, isTrue);
      await tester.pumpWidget(hidden);
      expect(phone.hasListener, isFalse);
    }
    await wait(tester, const Duration(seconds: 3));
    expect(gaze.eye, Offset.zero);

    await tester.pumpWidget(eyes());
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(phone.hasListener, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(phone.hasListener, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(phone.hasListener, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(phone.hasListener, isFalse);
  });
}

const Duration _frame = Duration(milliseconds: 16);
