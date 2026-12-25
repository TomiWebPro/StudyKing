import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/in_flight_guard.dart';

void main() {
  group('InFlightGuard', () {
    test('concurrent run for one key executes once and shares the result',
        () async {
      final guard = InFlightGuard();
      var runs = 0;
      final completer = Completer<int>();

      Future<int> action() async {
        runs++;
        return completer.future;
      }

      final first = guard.run('k', action);
      final second = guard.run('k', action);

      expect(runs, 1);
      expect(guard.isInFlight('k'), isTrue);

      completer.complete(7);
      expect(await first, 7);
      expect(await second, 7);

      await Future<void>.delayed(Duration.zero);
      expect(guard.isInFlight('k'), isFalse);
      expect(runs, 1);
    });

    test('a later run after completion executes again', () async {
      final guard = InFlightGuard();
      var runs = 0;

      await guard.run('k', () async => ++runs);
      final result = await guard.run('k', () async => ++runs);

      expect(result, 2);
      expect(runs, 2);
    });

    test('a failed run releases the key', () async {
      final guard = InFlightGuard();
      final failing = Completer<int>();
      final first = guard.run('k', () => failing.future);

      failing.completeError(StateError('boom'));
      await expectLater(first, throwsStateError);
      await Future<void>.delayed(Duration.zero);

      expect(guard.isInFlight('k'), isFalse);
      expect(await guard.run('k', () async => 2), 2);
    });

    test('different keys run independently', () async {
      final guard = InFlightGuard();
      final a = Completer<int>();
      final b = Completer<int>();

      final first = guard.run('a', () => a.future);
      final second = guard.run('b', () => b.future);

      expect(guard.isInFlight('a'), isTrue);
      expect(guard.isInFlight('b'), isTrue);

      a.complete(1);
      b.complete(2);
      expect(await first, 1);
      expect(await second, 2);
    });

    test('tryEnter refuses a second entry until leave', () {
      final guard = InFlightGuard();

      expect(guard.tryEnter('k'), isTrue);
      expect(guard.tryEnter('k'), isFalse);
      expect(guard.isInFlight('k'), isTrue);

      guard.leave('k');

      expect(guard.isInFlight('k'), isFalse);
      expect(guard.tryEnter('k'), isTrue);
    });

    test('tryEnter also respects a running action', () {
      final guard = InFlightGuard();
      final completer = Completer<void>();

      unawaited(guard.run('k', () => completer.future));

      expect(guard.tryEnter('k'), isFalse);

      completer.complete();
    });
  });
}
