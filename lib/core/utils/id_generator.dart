import 'dart:math';

import 'package:flutter/foundation.dart';

/// Canonical source of entity ids in the app (#1942, class
/// `ad-hoc-entity-ids`).
///
/// Ids are `prefix_<millis>_<counter>_<process salt>`:
///  - `<millis>` is read from an injectable clock, so tests can freeze time.
///  - `<counter>` is monotonic per timestamp: a frozen or backwards clock
///    bumps the counter instead of reusing the previous pair.
///  - `<process salt>` is random per process/isolate, so ids minted by two
///    isolates (or by the same app after a restart) never collide even when
///    they share a timestamp and counter.
///
/// Prefer this over inline `DateTime.now().millisecondsSinceEpoch` id
/// construction, which collides by construction and bypasses the clock.
class IdGenerator {
  IdGenerator._();

  static final Random _random = Random.secure();

  /// Random per-process (and per-isolate) salt: two independently running
  /// generators can never mint the same id for the same millisecond.
  static final String _processSalt = _randomHex(8);

  static int _counter = 0;
  static int _lastMillis = 0;
  static DateTime Function() _clock = DateTime.now;

  /// Replaces the clock used for the timestamp component. Pass null to
  /// restore [DateTime.now]. Also resets the monotonic state so a test
  /// starts from a known point.
  @visibleForTesting
  static void debugSetClock(DateTime Function()? clock) {
    _clock = clock ?? DateTime.now;
    reset();
  }

  /// Mints a fresh id with [prefix] (e.g. `nudge`, `session`).
  static String generate(String prefix) {
    final now = _clock().millisecondsSinceEpoch;
    if (now > _lastMillis) {
      _lastMillis = now;
      _counter = 0;
    } else {
      // Frozen or backwards clock: keep the last timestamp and bump the
      // counter so the (timestamp, counter) pair stays strictly monotonic.
      _counter++;
    }
    return '${prefix}_${_lastMillis}_${_counter}_$_processSalt';
  }

  /// Resets the monotonic state. The process salt is intentionally kept:
  /// it identifies the process, not the sequence.
  @visibleForTesting
  static void reset() {
    _counter = 0;
    _lastMillis = 0;
  }

  static String _randomHex(int length) {
    const digits = '0123456789abcdef';
    final buffer = StringBuffer();
    for (var i = 0; i < length; i++) {
      buffer.write(digits[_random.nextInt(digits.length)]);
    }
    return buffer.toString();
  }
}
