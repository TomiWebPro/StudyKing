import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/database_migration.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/main.dart'
    show initializePreRunApp, runStartupWithTimeout, startupFailureFor;

void main() {
  group('initializePreRunApp (#1435)', () {
    test('a throwing Hive init becomes a failure Result, never an escape', () async {
      final result = await initializePreRunApp(
        hiveInit: () async => throw StateError('hive exploded'),
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('hive exploded'));
    });

    test('a successful Hive init reports success', () async {
      var hiveInitCalls = 0;
      final result = await initializePreRunApp(
        hiveInit: () async => hiveInitCalls++,
      );

      expect(result.isSuccess, isTrue);
      expect(hiveInitCalls, 1);
    });
  });

  group('runStartupWithTimeout (#2268)', () {
    test('successful initializer reports success', () async {
      final result = await runStartupWithTimeout(
        () async => Result<void>.success(null),
        timeout: const Duration(seconds: 5),
      );

      expect(result.isSuccess, isTrue);
    });

    test('failure Result is honored, not discarded as success', () async {
      final result = await runStartupWithTimeout(
        () async => Result<void>.failure('database init failed'),
        timeout: const Duration(seconds: 5),
      );

      expect(result.isFailure, isTrue);
      expect(result.error, 'database init failed');
    });

    test('throwing initializer becomes a failure Result', () async {
      final result = await runStartupWithTimeout(
        () async => throw StateError('hive exploded'),
        timeout: const Duration(seconds: 5),
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('hive exploded'));
    });

    test('initializer that never completes times out as a failure', () async {
      final never = Completer<Result<void>>();
      final result = await runStartupWithTimeout(
        () => never.future,
        timeout: const Duration(milliseconds: 50),
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('timed out'));
    });
  });

  group('startupFailureFor (#2417)', () {
    test('a newer database version keeps its user-facing message', () {
      final result = startupFailureFor(
        const UnsupportedDatabaseVersionException(
          storedVersion: 3,
          supportedVersion: 2,
        ),
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Downgrading is not supported'));
      expect(result.error, contains('data has not been changed'));
    });

    test('a Hive key failure keeps its user-facing message', () {
      final result = startupFailureFor(
        const HiveKeyUnavailableException.missingKey(),
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('storage key is missing'));
    });

    test('an unexpected error falls back to its string form', () {
      final result = startupFailureFor(StateError('hive exploded'));

      expect(result.isFailure, isTrue);
      expect(result.error, contains('hive exploded'));
    });
  });
}
