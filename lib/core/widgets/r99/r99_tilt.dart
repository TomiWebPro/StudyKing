import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:studyking/core/utils/logger.dart';

/// How a device in the hand turns: by how much about the upright axis of the
/// screen (dx) and about the one that lies across it (dy), in radians, since
/// the event before. Both count as a right hand does.
///
/// Null where nobody holds the device. In a browser `r99_tilt_web.dart` takes
/// the place of this file. [lies] tells whether the screen is wider than high.
Stream<Offset>? phoneTurns(ValueGetter<bool> lies) =>
    switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS => R99Tilt(
        gyroscope: () => _asked(
          () =>
              gyroscopeEventStream(samplingPeriod: SensorInterval.gameInterval),
        ),
        accelerometer: () => _asked(
          () => accelerometerEventStream(
            samplingPeriod: SensorInterval.uiInterval,
          ),
        ),
        lies: lies,
      ).turns,
      _ => null,
    };

/// The plugin asks for a pace and does not wait for the answer. A refusal
/// must not end up as an error of the app: the sensor keeps its own pace then.
Stream<T> _asked<T>(Stream<T> Function() sensor) => runZonedGuarded(
  sensor,
  (error, stack) =>
      R99Tilt._logger.w('A sensor keeps its own pace', error, stack),
)!;

enum _Up { top, right, left }

/// Reads the turns off the sensors of a phone.
///
/// The gyroscope tells them directly. The accelerometer knows which side of
/// the phone is up, and stands in for the gyroscope where there is none.
class R99Tilt {
  R99Tilt({
    required this.gyroscope,
    required this.accelerometer,
    required this.lies,
  }) {
    _turns.onListen = _start;
    _turns.onCancel = _stop;
  }

  static final Logger _logger = const Logger('R99Tilt');

  /// Slower turns, in radians a second, are the noise of the sensor.
  static const double _noise = 0.012;

  final Stream<GyroscopeEvent> Function() gyroscope;
  final Stream<AccelerometerEvent> Function() accelerometer;
  final ValueGetter<bool> lies;

  final StreamController<Offset> _turns = StreamController();
  StreamSubscription<GyroscopeEvent>? _gyroscope;
  StreamSubscription<AccelerometerEvent>? _accelerometer;

  DateTime? _last;

  /// What is up while the screen lies: the right side of the phone, its left
  /// side, or its top. The top it is with a tablet that is built to lie.
  _Up _up = _Up.right;
  bool _blind = false;
  Offset? _lean;

  Stream<Offset> get turns => _turns.stream;

  void _start() {
    _gyroscope = gyroscope().listen(
      _onTurn,
      onError: (Object error, StackTrace stack) {
        _logger.w('No gyroscope, gravity has to do', error, stack);
        _blind = true;
      },
      cancelOnError: true,
    );
    _accelerometer = accelerometer().listen(
      _onWeight,
      onError: (Object error, StackTrace stack) =>
          _logger.w('No accelerometer', error, stack),
      cancelOnError: true,
    );
  }

  Future<void> _stop() async {
    await _gyroscope?.cancel();
    await _accelerometer?.cancel();
  }

  /// From the axes of the phone to those of the screen.
  (double upright, double across) _onScreen(double x, double y) =>
      switch (lies() ? _up : _Up.top) {
        _Up.top => (y, x),
        _Up.right => (x, -y),
        _Up.left => (-x, y),
      };

  void _onTurn(GyroscopeEvent event) {
    final last = _last;
    _last = event.timestamp;
    if (last == null) return;
    final seconds = event.timestamp.difference(last).inMicroseconds / 1e6;
    // After a pause nobody knows what has happened.
    if (seconds <= 0 || seconds > 0.25) return;
    final (upright, across) = _onScreen(event.x, event.y);
    if (upright.abs() < _noise && across.abs() < _noise) return;
    _turns.add(Offset(upright, across) * seconds);
  }

  void _onWeight(AccelerometerEvent event) {
    final AccelerometerEvent(:x, :y, :z) = event;
    // What pushes against the weight points up. On a table nothing does, and
    // on the way from one side to another it is not clear yet.
    if (x.abs() > 4 && x.abs() > y.abs() * 1.5) {
      _up = x > 0 ? _Up.right : _Up.left;
    } else if (y > 4 && y > x.abs() * 1.5) {
      _up = _Up.top;
    }
    if (!_blind) return;
    final (up, right) = _onScreen(x, y);
    final lean = Offset(
      math.atan2(right, math.sqrt(up * up + z * z)),
      math.atan2(z, up),
    );
    final before = _lean;
    // A shaking hand is no turn.
    final now = _lean = before == null ? lean : Offset.lerp(before, lean, 0.2)!;
    if (before == null) return;
    final by = Offset(now.dx - before.dx, before.dy - now.dy);
    // Upside down, the angle goes round once.
    if (by.distance > 1 || by.distance < 0.001) return;
    _turns.add(by);
  }
}
