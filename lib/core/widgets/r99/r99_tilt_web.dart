import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:studyking/core/utils/logger.dart';

/// How a phone that shows the page in its browser turns; see `r99_tilt.dart`.
///
/// Browsers tell it only to a page that came over a safe connection, and one
/// of them only after the reader has agreed. It wants to be asked in answer to
/// a touch, so the first one asks.
///
/// The page knows how its picture is turned and does not ask [lies].
Stream<Offset>? phoneTurns(ValueGetter<bool> lies) {
  // A mouse is no hand that holds the screen.
  final coarse = _window
      .callMethod<JSObject>('matchMedia'.toJS, '(pointer: coarse)'.toJS)
      .getProperty<JSBoolean>('matches'.toJS)
      .toDart;
  if (!coarse || !_window.has('DeviceMotionEvent')) return null;
  return _Turns().stream;
}

@JS('window')
external JSObject get _window;

class _Turns {
  _Turns() {
    _turns.onListen = _start;
    _turns.onCancel = _stop;
  }

  static final Logger _logger = const Logger('R99Tilt');
  static const double _noise = 0.012;

  final StreamController<Offset> _turns = StreamController();
  late final JSFunction _onMotion = _move.toJS, _onTouch = _ask.toJS;

  /// Asked once for as long as the page is open.
  static bool _asked = false;

  Stream<Offset> get stream => _turns.stream;

  JSObject get _motion => _window.getProperty('DeviceMotionEvent'.toJS);

  void _start() {
    if (!_asked && _motion.has('requestPermission')) {
      _window.callMethod<JSAny?>(
        'addEventListener'.toJS,
        'click'.toJS,
        _onTouch,
      );
    }
    _window.callMethod<JSAny?>(
      'addEventListener'.toJS,
      'devicemotion'.toJS,
      _onMotion,
    );
  }

  void _stop() {
    _window
      ..callMethod<JSAny?>('removeEventListener'.toJS, 'click'.toJS, _onTouch)
      ..callMethod<JSAny?>(
        'removeEventListener'.toJS,
        'devicemotion'.toJS,
        _onMotion,
      );
  }

  void _ask(JSObject event) {
    _asked = true;
    _window.callMethod<JSAny?>(
      'removeEventListener'.toJS,
      'click'.toJS,
      _onTouch,
    );
    unawaited(
      _motion
          .callMethod<JSPromise<JSAny?>>('requestPermission'.toJS)
          .toDart
          .then<void>(
            (_) {},
            onError: (Object error, StackTrace stack) =>
                _logger.w('The room stays still', error, stack),
          ),
    );
  }

  double _read(JSObject from, String name) =>
      from.getProperty<JSNumber?>(name.toJS)?.toDartDouble ?? 0;

  /// By how much the picture is turned against the phone. The weight would
  /// tell it too, but not every browser counts it from the same side.
  int get _angle {
    final turned = _window
        .getProperty<JSObject>('screen'.toJS)
        .getProperty<JSObject?>('orientation'.toJS);
    final angle = turned == null
        ? _read(_window, 'orientation')
        : _read(turned, 'angle');
    return angle.round() % 360;
  }

  void _move(JSObject event) {
    final rate = event.getProperty<JSObject?>('rotationRate'.toJS);
    if (rate == null) return;
    // Degrees a second about the axes of the phone, and milliseconds.
    final x = _read(rate, 'alpha'), y = _read(rate, 'beta');
    final time = _read(event, 'interval');
    final seconds = (time > 1 ? time / 1000 : time).clamp(0.0, 0.1);
    final (upright, across) = switch (_angle) {
      90 => (x, -y),
      180 => (-y, -x),
      270 => (-x, y),
      _ => (y, x),
    };
    final by = Offset(upright, across) * (math.pi / 180);
    if (by.distance < _noise) return;
    _turns.add(by * seconds);
  }
}
