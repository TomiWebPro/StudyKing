import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/shared_providers.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

final _logger = Logger('SharedProvidersTest');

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
      late String hivePath;

      setUpAll(() {
        try {
          Hive.registerAdapter(UserProfileAdapter());
        } catch (e, st) {
          _logger.w('UserProfileAdapter already registered: $e', e, st);
        }
      });

      setUp(() async {
        setInitialLanguageCode('');
        hivePath =
            (await Directory.systemTemp.createTemp('shared_providers_')).path;
        Hive.init(hivePath);
      });

      tearDown(() async {
        await Hive.close();
        if (hivePath.isNotEmpty) {
          await Directory(hivePath).delete(recursive: true);
        }
      });

      Future<void> seedProfile(String language) async {
        final box = await Hive.openBox(HiveBoxNames.profile);
        final profile =
            UserProfile(id: 'profile_1', name: 'Student', language: language);
        await box.put(profile.id, profile);
        await box.put(SettingsRepository.currentProfileKey, profile.id);
      }

      test('falls back to en locale when no language code is set', () {
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        final locale = container.read(localeProvider);
        expect(locale, const Locale('en'));
      });

      test('respects initial language code when set', () {
        setInitialLanguageCode('es');
        addTearDown(() => setInitialLanguageCode(''));
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        final locale = container.read(localeProvider);
        expect(locale, const Locale('es'));
      });

      test('ignores an unsupported initial language code', () {
        setInitialLanguageCode('fr');
        addTearDown(() => setInitialLanguageCode(''));
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        final locale = container.read(localeProvider);
        expect(locale, isNot(const Locale('fr')));
        expect(
          AppLocalizations.supportedLocales.map((l) => l.languageCode),
          contains(locale.languageCode),
        );
      });

      test('reads the persisted profile language when no initial code was set',
          () async {
        await seedProfile('es');
        final container = ProviderContainer();
        addTearDown(() => container.dispose());

        expect(container.read(localeProvider), const Locale('es'));
      });

      test('reads the current profile record, not a top-level language key',
          () async {
        await seedProfile('en');
        final box = Hive.box(HiveBoxNames.profile);
        await box.put('language', 'es');
        final container = ProviderContainer();
        addTearDown(() => container.dispose());

        expect(container.read(localeProvider), const Locale('en'));
      });

      test('ignores an unsupported persisted profile language', () async {
        await seedProfile('fr');
        final container = ProviderContainer();
        addTearDown(() => container.dispose());

        final locale = container.read(localeProvider);
        expect(locale, isNot(const Locale('fr')));
        expect(
          AppLocalizations.supportedLocales.map((l) => l.languageCode),
          contains(locale.languageCode),
        );
      });

      test('initial language code wins over the persisted profile language',
          () async {
        await seedProfile('es');
        setInitialLanguageCode('en');
        addTearDown(() => setInitialLanguageCode(''));
        final container = ProviderContainer();
        addTearDown(() => container.dispose());

        expect(container.read(localeProvider), const Locale('en'));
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
  });
}
