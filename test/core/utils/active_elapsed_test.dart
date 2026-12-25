import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/active_elapsed.dart';
import 'package:studyking/core/utils/clock.dart';

class _FakeClock implements Clock {
  DateTime _now;
  _FakeClock(this._now);

  @override
  DateTime now() => _now;

  void advance(Duration duration) => _now = _now.add(duration);
}

class _BackwardsClock implements Clock {
  DateTime _now = DateTime(2026, 1, 1, 10);

  @override
  DateTime now() => _now;

  void goBackwards() => _now = _now.subtract(const Duration(minutes: 5));
}

void main() {
  group('ActiveElapsed', () {
    late _FakeClock clock;
    late ActiveElapsed active;

    setUp(() {
      clock = _FakeClock(DateTime(2026, 1, 1, 10));
      active = ActiveElapsed(clock: clock);
    });

    test('accumulates only while running', () {
      active.start();
      clock.advance(const Duration(minutes: 5));
      expect(active.elapsed, const Duration(minutes: 5));

      active.pause();
      clock.advance(const Duration(minutes: 30));
      expect(
        active.elapsed,
        const Duration(minutes: 5),
        reason: 'paused time (app suspended) is not study time',
      );

      active.resume();
      clock.advance(const Duration(minutes: 5));
      expect(active.elapsed, const Duration(minutes: 10));
    });

    test('pause and resume are idempotent', () {
      active.start();
      clock.advance(const Duration(minutes: 1));
      active.pause();
      active.pause();
      clock.advance(const Duration(minutes: 1));
      active.resume();
      active.resume();
      clock.advance(const Duration(minutes: 1));
      expect(active.elapsed, const Duration(minutes: 2));
    });

    test('stop returns the final total and stops accumulating', () {
      active.start();
      clock.advance(const Duration(minutes: 3));
      expect(active.stop(), const Duration(minutes: 3));
      clock.advance(const Duration(minutes: 3));
      expect(active.elapsed, const Duration(minutes: 3));
    });

    test('start resets a previous measurement', () {
      active.start();
      clock.advance(const Duration(minutes: 3));
      active.start();
      clock.advance(const Duration(minutes: 1));
      expect(active.elapsed, const Duration(minutes: 1));
    });

    test('a backwards clock never folds a negative duration', () {
      final backwards = _BackwardsClock();
      final tracker = ActiveElapsed(clock: backwards);
      tracker.start();
      backwards.goBackwards();
      tracker.pause();
      expect(tracker.elapsed, Duration.zero);
    });

    test('credit adds known-active time and resets the tick segment', () {
      active.start();
      clock.advance(const Duration(minutes: 1));
      active.credit(const Duration(minutes: 2));
      expect(active.elapsed, const Duration(minutes: 3));
      clock.advance(const Duration(minutes: 1));
      expect(active.elapsed, const Duration(minutes: 4));
    });

    test('credit never subtracts a negative duration', () {
      active.start();
      active.credit(const Duration(minutes: 2));
      // A negative reconcile gap must be ignored, not credited (#1450).
      active.credit(const Duration(minutes: -1));
      // stop() reads the accumulated total, not the monotonic high-water
      // mark the service-facing elapsed getter returns.
      expect(active.stop(), const Duration(minutes: 2));
    });

    test('hasStarted survives pause and clears on reset', () {
      expect(active.hasStarted, isFalse);
      active.start();
      active.pause();
      expect(active.hasStarted, isTrue);
      active.reset();
      expect(active.hasStarted, isFalse);
    });
  });
}
