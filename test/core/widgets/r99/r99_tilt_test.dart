import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:studyking/core/widgets/r99/r99_tilt.dart';

/// A phone whose sensors say what the test wants.
class _Phone {
  final gyroscope = StreamController<GyroscopeEvent>(sync: true);
  final accelerometer = StreamController<AccelerometerEvent>(sync: true);
  bool lies = false;
  DateTime _now = DateTime(2026);
  Offset turned = Offset.zero;

  late final StreamSubscription<Offset> _hand = R99Tilt(
    gyroscope: () => gyroscope.stream,
    accelerometer: () => accelerometer.stream,
    lies: () => lies,
  ).turns.listen((by) => turned += by);

  void hold() => _hand;

  void turn(
    double x,
    double y, {
    Duration every = const Duration(milliseconds: 20),
  }) {
    _now = _now.add(every);
    gyroscope.add(GyroscopeEvent(x, y, 0, _now));
  }

  void weigh(double x, double y, double z) =>
      accelerometer.add(AccelerometerEvent(x, y, z, _now));

  Future<void> close() async {
    await _hand.cancel();
    expect(gyroscope.hasListener, isFalse);
    expect(accelerometer.hasListener, isFalse);
  }
}

void main() {
  late _Phone phone;
  setUp(() => phone = _Phone()..hold());
  tearDown(() => phone.close());

  /// Turns by one radian a second for a fifth of a second.
  Future<Offset> turn(double x, double y) async {
    phone.turned = Offset.zero;
    phone.turn(0, 0);
    for (var i = 0; i < 10; i++) {
      phone.turn(x, y);
    }
    await pumpEventQueue();
    return phone.turned;
  }

  Matcher about(double dx, double dy) => isA<Offset>()
      .having((o) => o.dx, 'dx', closeTo(dx, 1e-6))
      .having((o) => o.dy, 'dy', closeTo(dy, 1e-6));

  test('upright, the axes of the phone are those of the screen', () async {
    expect(await turn(0, 1), about(0.2, 0));
    expect(await turn(1, 0), about(0, 0.2));
  });

  test(
    'a phone that lies has them exchanged, by the side it lies on',
    () async {
      phone.lies = true;
      // The right side is up: what was up points to the left now.
      phone.weigh(9.8, 0, 0);
      expect(await turn(1, 0), about(0.2, 0));
      expect(await turn(0, 1), about(0, -0.2));
      // And the other way round.
      phone.weigh(-9.8, 0, 0);
      expect(await turn(1, 0), about(-0.2, 0));
      expect(await turn(0, 1), about(0, 0.2));
    },
  );

  test('a tablet that is built to lie keeps its axes', () async {
    phone.lies = true;
    phone.weigh(0, 8, 5);
    expect(await turn(0, 1), about(0.2, 0));
    // Flat on the table it still knows.
    phone.weigh(0.3, 0.2, 9.8);
    expect(await turn(1, 0), about(0, 0.2));
  });

  test('a phone that is held still does not creep', () async {
    for (var i = 0; i < 500; i++) {
      phone.turn(0.008, -0.009);
    }
    await pumpEventQueue();
    expect(phone.turned, Offset.zero);
  });

  test('what happened during a pause is not made up', () async {
    phone.turn(0, 1);
    phone.turn(0, 1, every: const Duration(seconds: 3));
    await pumpEventQueue();
    expect(phone.turned, Offset.zero);
  });

  test('it listens to the sensors of phones only', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final desk in const [
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    ]) {
      debugDefaultTargetPlatformOverride = desk;
      expect(phoneTurns(() => false), isNull);
    }

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = 'dev.fluttercommunity.plus/sensors';
    messenger
      ..setMockStreamHandler(
        const EventChannel('$channel/gyroscope'),
        MockStreamHandler.inline(
          onListen: (_, events) {
            for (var i = 0; i < 6; i++) {
              events.success([0.0, 1.0, 0.0, 1000000.0 + i * 20000]);
            }
          },
        ),
      )
      ..setMockStreamHandler(
        const EventChannel('$channel/accelerometer'),
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
    addTearDown(() {
      messenger
        ..setMockStreamHandler(const EventChannel('$channel/gyroscope'), null)
        ..setMockStreamHandler(
          const EventChannel('$channel/accelerometer'),
          null,
        );
    });
    // Nobody answers when it asks for a pace, and that is no error.
    var turned = Offset.zero;
    final hand = phoneTurns(() => false)!.listen((by) => turned += by);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(turned, about(0.1, 0));
    await hand.cancel();
  });

  test('without a gyroscope gravity tells it', () async {
    phone.gyroscope.addError(StateError('none'));
    void lean(double right, double back) => phone.weigh(
      9.8 * math.sin(right),
      9.8 * math.cos(right) * math.cos(back),
      9.8 * math.cos(right) * math.sin(back),
    );

    lean(0, 0.6);
    for (var i = 0; i < 60; i++) {
      lean(0.2, 0.6);
    }
    await pumpEventQueue();
    expect(phone.turned.dx, closeTo(0.2, 0.03));
    expect(phone.turned.dy.abs(), lessThan(0.03));

    phone.turned = Offset.zero;
    for (var i = 0; i < 60; i++) {
      lean(0.2, 0.3);
    }
    await pumpEventQueue();
    // The top comes towards the viewer, as the gyroscope counts it.
    expect(phone.turned.dy, closeTo(0.3, 0.04));
  });
}
