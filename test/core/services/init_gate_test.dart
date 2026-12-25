import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/init_gate.dart';
import 'package:studyking/core/utils/logger.dart';

/// Hand-written host for the mixin: counts bodies run and lets each test
/// control how the init body behaves (block, throw).
class _GateHost with InitGate {
  @override
  final Logger initLogger = const Logger('InitGateTest');

  @override
  String get initLabel => 'GateHost';

  int bodiesRun = 0;
  Completer<void>? block;
  Object? error;

  Future<void> start() => initOnce(() async {
        bodiesRun++;
        final pending = block;
        if (pending != null) await pending.future;
        final failure = error;
        if (failure != null) throw failure;
      });
}

void main() {
  group('InitGate', () {
    test('ready completes immediately before init is ever called', () async {
      final host = _GateHost();
      expect(host.initStarted, isFalse);
      expect(host.initFailed, isFalse);
      await host.ready; // must not hang
      expect(host.bodiesRun, 0);
    });

    test('initOnce runs the body exactly once and shares the future', () async {
      final host = _GateHost()..block = Completer<void>();
      final first = host.start();
      final second = host.start();
      expect(identical(first, second), isTrue);
      expect(host.initStarted, isTrue);

      host.block!.complete();
      await first;
      await second;
      expect(host.bodiesRun, 1);

      // Later calls keep the settled future and never rerun the body.
      await host.start();
      expect(host.bodiesRun, 1);
      expect(host.initFailed, isFalse);
    });

    test('a throwing body is recorded and does not fail ready', () async {
      final host = _GateHost()..error = StateError('box unavailable');
      await host.start(); // must never throw at the caller

      expect(host.initFailed, isTrue);
      await host.ready; // completes normally, no unhandled error
      expect(host.initFailureMessage, contains('GateHost'));
    });

    test('resetInitForRetry lets the next initOnce run again', () async {
      final host = _GateHost()..error = StateError('box unavailable');
      await host.start();
      expect(host.bodiesRun, 1);
      expect(host.initFailed, isTrue);

      // Without a reset the gate keeps the failed attempt (never retries).
      await host.start();
      expect(host.bodiesRun, 1);

      host.error = null;
      host.resetInitForRetry();
      expect(host.initStarted, isFalse);
      expect(host.initFailed, isFalse);

      await host.start();
      expect(host.bodiesRun, 2, reason: 'the retry must run the body again');
      expect(host.initFailed, isFalse);
    });
  });
}
