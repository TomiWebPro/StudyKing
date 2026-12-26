import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/database_migration.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/shared_providers.dart'
    show databaseProvider, settingsRepositoryProvider;
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/main.dart'
    show
        StartupRepositories,
        StartupRepositoryPair,
        initializePreRunApp,
        runStartupWithTimeout,
        startupFailureFor;

void main() {
  test('retry shares repository initialization and installs only once (#3841)',
      () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final database = container.read(databaseProvider);
    final settings = SettingsRepository();
    final pending = Completer<Result<StartupRepositoryPair>>();
    final repositories = StartupRepositories();
    var starts = 0;
    var installs = 0;
    var generation = 1;
    container.listen(settingsRepositoryProvider, (_, __) => installs++);
    Future<Result<SettingsRepository>> launch(int run) =>
        repositories.initialize(
          isCurrent: () => generation == run,
          prepare: () {
            starts++;
            return pending.future;
          },
        );

    final first = launch(1);
    generation++;
    final retry = launch(2);
    expect(starts, 1);
    pending.complete(Result.success((database: database, settings: settings)));
    expect((await first).isFailure, isTrue);
    expect((await retry).data, same(settings));
    expect((await launch(2)).data, same(settings));
    expect(starts, 1);
    await container.pump();
    expect(installs, 1);
  });

  test('failed repository initialization can be retried (#3841)', () async {
    final repositories = StartupRepositories();
    var starts = 0;
    Future<Result<SettingsRepository>> launch() => repositories.initialize(
          isCurrent: () => true,
          prepare: () async {
            starts++;
            return Result.failure('database unavailable');
          },
        );
    expect((await launch()).isFailure, isTrue);
    expect((await launch()).isFailure, isTrue);
    expect(starts, 2);
  });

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
