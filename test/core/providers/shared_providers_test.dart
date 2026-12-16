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

  @override
  Future<Result<SettingsBox>> getSettings() async {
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
      setUp(() => setInitialLanguageCode(''));
      tearDown(() => setInitialLanguageCode(''));

      test('falls back to en locale when no language code is set', () {
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        final locale = container.read(localeProvider);
        expect(locale, const Locale('en'));
      });

      test('respects a supported initial language code', () {
        setInitialLanguageCode('es');
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        final locale = container.read(localeProvider);
        expect(locale, const Locale('es'));
      });

      test(
          'persisted unsupported language resolves to a supported locale (#1921)',
          () {
        // main.dart feeds localeProvider from the persisted profile language.
        setInitialLanguageCode('fr');
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        expect(container.read(localeProvider), const Locale('en'));
      });

      test('persisted region variant resolves to its base language (#1921)',
          () {
        setInitialLanguageCode('es-MX');
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        expect(container.read(localeProvider), const Locale('es'));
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
  });
}
