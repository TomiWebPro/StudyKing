import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/ocr_provider.dart';
import 'package:studyking/core/providers/shared_providers.dart' show settingsProvider, SettingsController;
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';

class _FakeSettingsRepository extends SettingsRepository {
  SettingsBox settings;
  bool failUpdate = false;

  _FakeSettingsRepository(this.settings);

  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(settings);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    if (failUpdate) return Result.failure('Simulated persistence failure');
    settings = settings.copyWith(ocrMode: update.ocrMode);
    return Result.success(null);
  }
}

class _FixedSettingsController extends SettingsController {
  _FixedSettingsController(super.repo, SettingsBox initial) {
    state = initial;
  }
}

void main() {
  group('ocrModeProvider', () {
    test('defaults to hybrid from default settings', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(ocrModeProvider), OcrMode.hybrid);
    });

    test('reflects the persisted OCR mode from settings', () {
      final repo = _FakeSettingsRepository(SettingsBox(ocrMode: 'fast'));
      final container = ProviderContainer(overrides: [
        settingsProvider.overrideWith(
          (ref) => _FixedSettingsController(repo, repo.settings),
        ),
      ]);
      addTearDown(container.dispose);

      expect(container.read(ocrModeProvider), OcrMode.fast);
    });

    test('normalizes persisted mode values', () {
      final repo = _FakeSettingsRepository(SettingsBox(ocrMode: ' ACCURATE '));
      final container = ProviderContainer(overrides: [
        settingsProvider.overrideWith(
          (ref) => _FixedSettingsController(repo, repo.settings),
        ),
      ]);
      addTearDown(container.dispose);

      expect(container.read(ocrModeProvider), OcrMode.accurate);
    });

    test('updates when the persisted setting changes', () async {
      final repo = _FakeSettingsRepository(SettingsBox(ocrMode: 'hybrid'));
      final container = ProviderContainer(overrides: [
        settingsProvider.overrideWith(
          (ref) => _FixedSettingsController(repo, repo.settings),
        ),
      ]);
      addTearDown(container.dispose);

      final result = await container
          .read(settingsProvider.notifier)
          .updateSettings(const SettingsUpdate(ocrMode: 'fast'));

      expect(result.isSuccess, isTrue);
      expect(container.read(ocrModeProvider), OcrMode.fast);
      expect(repo.settings.ocrMode, 'fast');
    });

    test('failed persistence leaves the previous mode in place', () async {
      final repo = _FakeSettingsRepository(SettingsBox(ocrMode: 'hybrid'))
        ..failUpdate = true;
      final container = ProviderContainer(overrides: [
        settingsProvider.overrideWith(
          (ref) => _FixedSettingsController(repo, repo.settings),
        ),
      ]);
      addTearDown(container.dispose);

      final result = await container
          .read(settingsProvider.notifier)
          .updateSettings(const SettingsUpdate(ocrMode: 'accurate'));

      expect(result.isFailure, isTrue);
      expect(container.read(ocrModeProvider), OcrMode.hybrid);
    });
  });
}
