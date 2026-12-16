import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/in_flight_guard.dart';

void main() {
  group('InFlightGuard', () {
    test('drops a second run with the same key while the first is pending',
        () async {
      final guard = InFlightGuard();
      final gate = Completer<int>();
      var calls = 0;

      final first = guard.run('action', () {
        calls++;
        return gate.future;
      });
      final second = await guard.run('action', () async {
        calls++;
        return 2;
      });

      expect(second, isNull);
      expect(calls, 1);
      expect(guard.isInFlight('action'), isTrue);
      expect(guard.inFlightKeys, {'action'});

      gate.complete(1);
      expect(await first, 1);
      expect(guard.isInFlight('action'), isFalse);
      expect(guard.inFlightKeys, isEmpty);
    });

    test('runs different keys concurrently', () async {
      final guard = InFlightGuard();
      final firstGate = Completer<String>();
      final secondGate = Completer<String>();

      final first = guard.run('a', () => firstGate.future);
      final second = guard.run('b', () => secondGate.future);

      expect(guard.isInFlight('a'), isTrue);
      expect(guard.isInFlight('b'), isTrue);

      secondGate.complete('b done');
      expect(await second, 'b done');
      expect(guard.isInFlight('b'), isFalse);
      expect(guard.isInFlight('a'), isTrue);

      firstGate.complete('a done');
      expect(await first, 'a done');
      expect(guard.isInFlight('a'), isFalse);
    });

    test('releases the key when the action throws', () async {
      final guard = InFlightGuard();

      await expectLater(
        guard.run('action', () async => throw StateError('boom')),
        throwsStateError,
      );

      expect(guard.isInFlight('action'), isFalse);
      expect(await guard.run('action', () async => 42), 42);
    });

    test('uses singleKey when no key is given', () async {
      final guard = InFlightGuard();
      final gate = Completer<void>();

      final first = guard.run(InFlightGuard.singleKey, () => gate.future);
      expect(guard.isInFlight(), isTrue);
      expect(await guard.run(InFlightGuard.singleKey, () async => 1), isNull);

      gate.complete();
      await first;
      expect(guard.isInFlight(), isFalse);
    });

    test('notifies listeners when a run starts and finishes', () async {
      final guard = InFlightGuard();
      final gate = Completer<void>();
      var notifications = 0;
      guard.addListener(() => notifications++);

      final run = guard.run('action', () => gate.future);
      expect(notifications, 1);

      gate.complete();
      await run;
      expect(notifications, 2);
    });

    test('does not notify after dispose while a run completes', () async {
      final guard = InFlightGuard();
      final gate = Completer<void>();

      final run = guard.run('action', () => gate.future);
      guard.dispose();
      gate.complete();

      await run;
      // No notifyListeners() after dispose (ChangeNotifier asserts in debug).
      expect(guard.isInFlight('action'), isFalse);
    });
  });
}
