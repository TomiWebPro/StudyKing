import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/shared_providers.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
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

/// Repository whose write succeeds but whose follow-up reload (and/or
/// provider save) can fail, to exercise the degraded outcome (#2679).
class _WriteThenFailRepository extends SettingsRepository {
  _WriteThenFailRepository(this._settings);

  SettingsBox _settings;
  bool failReload = false;
  bool failProviderSave = false;

  @override
  Future<Result<SettingsBox>> getSettings() async {
    if (failReload) return Result.failure('reload failed');
    return Result.success(_settings);
  }

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    _settings = _settings.copyWith(boldText: update.boldText);
    return Result.success(null);
  }

  @override
  Future<Result<void>> saveProvider(LlmProvider provider) async {
    if (failProviderSave) return Result.failure('provider save failed');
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

    group('SettingsController load retry (#2017)', () {      test('a failed initial load is retried by the next loadSettings()',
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

    group('SettingsController update outcome (#2679)', () {
      test('a failed reload keeps the persisted value and reports the reload failure',
          () async {
        final repo = _WriteThenFailRepository(SettingsBox(boldText: false));
        final controller = SettingsController(repo);
        await controller.loadSettings();
        expect(controller.state.boldText, isFalse);

        repo.failReload = true;
        final result =
            await controller.updateSettings(const SettingsUpdate(boldText: true));

        expect(result.isSuccess, isTrue);
        expect(result.data!.reloadError, isNotNull);
        expect(result.data!.isFullyApplied, isFalse);
        // The saved value stays on screen instead of snapping back.
        expect(controller.state.boldText, isTrue);
      });

      test('a successful reload reports a fully applied outcome', () async {
        final repo = _WriteThenFailRepository(SettingsBox(boldText: false));
        final controller = SettingsController(repo);
        await controller.loadSettings();

        final result =
            await controller.updateSettings(const SettingsUpdate(boldText: true));

        expect(result.isSuccess, isTrue);
        expect(result.data!.isFullyApplied, isTrue);
        expect(controller.state.boldText, isTrue);
      });

      test('a failed provider save is surfaced in the outcome', () async {
        final repo = _WriteThenFailRepository(SettingsBox());
        final controller = SettingsController(repo);
        await controller.loadSettings();

        repo.failProviderSave = true;
        final result = await controller.updateSettings(
          const SettingsUpdate(boldText: true),
          llmProvider: LlmProvider.openAI,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data!.providerSaveError, isNotNull);
        expect(result.data!.isFullyApplied, isFalse);
      });
    });
  });
}
