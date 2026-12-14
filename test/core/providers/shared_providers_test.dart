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
  SettingsBox _settings = SettingsBox();
  bool failUpdate = false;
  bool failGet = false;
  bool failProvider = false;
  bool failSaveKey = false;

  @override
  Future<Result<SettingsBox>> getSettings() async {
    if (failGet) return Result.failure('Simulated load failure');
    return Result.success(_settings);
  }

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    if (failUpdate) return Result.failure('Simulated update failure');
    _settings = _settings.copyWith(
      apiKey: update.apiKey,
      apiBaseUrl: update.apiBaseUrl,
      selectedModel: update.selectedModel,
    );
    return Result.success(null);
  }

  @override
  Future<Result<void>> saveProvider(LlmProvider provider) async {
    if (failProvider) return Result.failure('Simulated provider failure');
    return Result.success(null);
  }

  @override
  Future<Result<void>> saveApiKey({required String service, required String key}) async {
    if (failSaveKey) return Result.failure('Simulated key failure');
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

      test('updateSettings returns success and applies state on happy path', () async {
        final repo = _FakeSettingsRepository();
        final controller = SettingsController(repo);
        final result = await controller.updateSettings(
          SettingsUpdate(apiKey: 'new-key'),
        );
        expect(result.isSuccess, isTrue);
        expect(controller.currentState.apiKey, 'new-key');
      });

      test('updateSettings propagates repository failure', () async {
        final repo = _FakeSettingsRepository()..failUpdate = true;
        final controller = SettingsController(repo);
        final result = await controller.updateSettings(
          SettingsUpdate(apiKey: 'key'),
        );
        expect(result.isFailure, isTrue);
      });

      test('saveApiKey propagates secure-storage failure', () async {
        final repo = _FakeSettingsRepository()..failSaveKey = true;
        final controller = SettingsController(repo);
        final result = await controller.saveApiKey('key');
        expect(result.isFailure, isTrue);
      });
    });
  });
}
