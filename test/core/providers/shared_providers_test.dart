import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/shared_providers.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';

class _FakeSettingsRepository extends SettingsRepository {
  final SettingsBox _settings = SettingsBox();
  int getSettingsCallCount = 0;

  @override
  Future<Result<SettingsBox>> getSettings() async {
    getSettingsCallCount++;
    return Result.success(_settings);
  }

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    return Result.success(null);
  }
}

/// Repository whose first [getSettings] call fails and whose later calls
/// succeed, so a memoized failure can be told apart from a retried load.
class _FlakySettingsRepository extends SettingsRepository {
  _FlakySettingsRepository(this._settings);

  final SettingsBox _settings;
  int getSettingsCallCount = 0;

  @override
  Future<Result<SettingsBox>> getSettings() async {
    getSettingsCallCount++;
    if (getSettingsCallCount == 1) {
      return Result.failure('settings box not open');
    }
    return Result.success(_settings);
  }

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    return Result.success(null);
  }
}

/// Repository whose [getSettings] only completes when the test completes
/// it, so a controller's initial load can be held in flight.
class _ControlledSettingsRepository extends SettingsRepository {
  final Completer<SettingsBox> _completer = Completer<SettingsBox>();
  int getSettingsCallCount = 0;

  @override
  Future<Result<SettingsBox>> getSettings() async {
    getSettingsCallCount++;
    return Result.success(await _completer.future);
  }

  void complete(SettingsBox settings) => _completer.complete(settings);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    return Result.success(null);
  }
}

void main() {
  group('shared_providers', () {
    group('localeProvider', () {
      test('falls back to en locale when no language code is set', () {
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        final locale = container.read(localeProvider);
        expect(locale, const Locale('en'));
      });

      test('respects initial language code when set', () {
        setInitialLanguageCode('fr');
        addTearDown(() => setInitialLanguageCode(''));
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        final locale = container.read(localeProvider);
        expect(locale, const Locale('fr'));
      });
    });

    group('l10nProvider', () {
      test('returns null initially', () {
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        final l10n = container.read(l10nProvider);
        expect(l10n, isNull);
      });
    });

    group('llmProviderProvider', () {
      test('defaults to openRouter', () {
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        final provider = container.read(llmProviderProvider);
        expect(provider.name, 'openRouter');
      });
    });

    group('settingsProvider', () {
      test('same SettingsController instance across reads', () {
        final repo = _FakeSettingsRepository();
        initSettingsRepository(repo);
        addTearDown(() => initSettingsRepository(_FakeSettingsRepository()));
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        final a = container.read(settingsProvider);
        final b = container.read(settingsProvider);
        expect(a, same(b));
      });
    });

    group('SettingsController preloaded settings (#1790)', () {
      test('explicit initialSettings apply synchronously without loading',
          () async {
        final repo = _ControlledSettingsRepository();
        final controller = SettingsController(
          repo,
          initialSettings: SettingsBox(selectedModel: 'preloaded-model'),
        );

        expect(controller.state.selectedModel, 'preloaded-model');
        expect(repo.getSettingsCallCount, 0);

        await controller.loadSettings();
        expect(repo.getSettingsCallCount, 0);
        expect(controller.state.selectedModel, 'preloaded-model');
      });

      test('applyPreloadedSettings wins when the controller was created first',
          () async {
        final repo = _ControlledSettingsRepository();
        // Controller created before the preloaded settings exist: its
        // constructor starts the asynchronous load, which stays in flight.
        final controller = SettingsController(repo);
        expect(repo.getSettingsCallCount, 1);
        expect(controller.state.selectedModel, '');

        controller.applyPreloadedSettings(
          SettingsBox(selectedModel: 'preloaded-model'),
        );
        expect(controller.state.selectedModel, 'preloaded-model');

        // The in-flight load completing later must not overwrite the
        // explicitly applied settings.
        repo.complete(SettingsBox(selectedModel: 'repo-model'));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(controller.state.selectedModel, 'preloaded-model');
      });
    });

    group('SettingsController load retry (#2017)', () {
      test('a failed initial load is retried by the next loadSettings()',
          () async {
        final repo =
            _FlakySettingsRepository(SettingsBox(selectedModel: 'recovered'));
        final controller = SettingsController(repo);

        // Joins the in-flight load started by the constructor; it fails.
        await controller.loadSettings();
        expect(repo.getSettingsCallCount, 1);
        expect(controller.state.selectedModel, '');

        // The failure must not be memoized: the next call retries.
        await controller.loadSettings();
        expect(repo.getSettingsCallCount, 2);
        expect(controller.state.selectedModel, 'recovered');
      });

      test('concurrent callers still share a single in-flight load', () async {
        final repo = _ControlledSettingsRepository();
        final controller = SettingsController(repo);

        final first = controller.loadSettings();
        final second = controller.loadSettings();
        expect(repo.getSettingsCallCount, 1);

        repo.complete(SettingsBox(selectedModel: 'loaded'));
        await Future.wait([first, second]);
        expect(controller.state.selectedModel, 'loaded');
        expect(repo.getSettingsCallCount, 1);
      });

      test('a successful load is not repeated', () async {
        final repo = _FakeSettingsRepository();
        final controller = SettingsController(repo);

        await controller.loadSettings();
        await controller.loadSettings();
        expect(repo.getSettingsCallCount, 1);
      });
    });

    group('SettingsController explicit load state (#2646)', () {
      test('starts loading and ends loaded after a successful load', () async {
        final repo = _FakeSettingsRepository();
        final controller = SettingsController(repo);
        addTearDown(controller.dispose);

        expect(controller.loadState.value.isLoading, isTrue);
        final result = await controller.loadSettings();
        expect(result.isSuccess, isTrue);
        expect(controller.loadState.value.isLoaded, isTrue);
      });

      test('a failed load is an error, never loaded, and is retried', () async {
        final repo = _FlakySettingsRepository(
          SettingsBox(selectedModel: 'recovered'),
        );
        final controller = SettingsController(repo);
        addTearDown(controller.dispose);

        final failed = await controller.loadSettings();
        expect(failed.isFailure, isTrue);
        expect(controller.loadState.value.isError, isTrue);
        expect(controller.loadState.value.isLoaded, isFalse);
        expect(controller.loadState.value.error, 'settings box not open');
        expect(
          controller.state.selectedModel,
          '',
          reason: 'defaults must not be reported as loaded settings',
        );

        // The failure must not be memoized: the next read retries and can
        // reach the loaded state.
        final retried = await controller.loadSettings();
        expect(retried.isSuccess, isTrue);
        expect(controller.loadState.value.isLoaded, isTrue);
        expect(controller.state.selectedModel, 'recovered');
      });

      test('concurrent callers share a single failed load too', () async {
        final repo = _FlakySettingsRepository(SettingsBox());
        final controller = SettingsController(repo);
        addTearDown(controller.dispose);

        final first = controller.loadSettings();
        final second = controller.loadSettings();
        final results = await Future.wait([first, second]);
        expect(results.every((result) => result.isFailure), isTrue);
        expect(repo.getSettingsCallCount, 1);
        expect(controller.loadState.value.isError, isTrue);
      });

      test('preloaded settings are loaded state and skip the repository',
          () async {
        final repo = _ControlledSettingsRepository();
        final controller = SettingsController(
          repo,
          initialSettings: SettingsBox(selectedModel: 'preloaded-model'),
        );
        addTearDown(controller.dispose);

        expect(controller.loadState.value.isLoaded, isTrue);
        await controller.loadSettings();
        expect(repo.getSettingsCallCount, 0);
      });

      test('applyPreloadedSettings supersedes a failed load', () async {
        final repo = _FlakySettingsRepository(SettingsBox());
        final controller = SettingsController(repo);
        addTearDown(controller.dispose);

        await controller.loadSettings();
        expect(controller.loadState.value.isError, isTrue);

        controller.applyPreloadedSettings(
          SettingsBox(selectedModel: 'preloaded-model'),
        );
        expect(controller.loadState.value.isLoaded, isTrue);
        expect(controller.state.selectedModel, 'preloaded-model');

        // The superseded failure is not retried afterwards.
        final result = await controller.loadSettings();
        expect(result.isSuccess, isTrue);
        expect(repo.getSettingsCallCount, 1);
      });
    });
  });
}
