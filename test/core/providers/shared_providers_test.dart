import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/llm_providers.dart'
    show taskModelConfigFromSettingsJson;
import 'package:studyking/core/providers/shared_providers.dart';
import 'package:studyking/core/services/llm/model_router.dart'
    show TaskModelConfig;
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

/// Hand-written fake that actually persists settings mutations, so tests
/// can prove counters / per-task config are written through the repository
/// (not merely accepted) (#991, #1072).
class _MutatingSettingsRepository extends SettingsRepository {
  SettingsBox stored;
  int updateStatsCalls = 0;
  bool failUpdateStats = false;

  _MutatingSettingsRepository(this.stored);

  @override
  Future<Result<SettingsBox>> getSettings() async {
    return Result.success(stored);
  }

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    stored = stored.copyWith(
      apiKey: update.apiKey,
      selectedModel: update.selectedModel,
      taskModelConfigJson: update.taskModelConfig != null
          ? jsonEncode(update.taskModelConfig!.toJson())
          : null,
    );
    return Result.success(null);
  }

  @override
  Future<Result<void>> updateStats({
    int? sessionCount,
    int? studyTimeMs,
    int? questions,
  }) async {
    if (failUpdateStats) return Result.failure('stats storage error');
    updateStatsCalls++;
    stored = stored.copyWith(
      totalSessionCount: sessionCount,
      totalStudyTimeMs: studyTimeMs,
      totalQuestions: questions,
    );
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

    group('SettingsController.refreshStats (#991)', () {
      SettingsStatsSource sourceWith(
        int sessionCount,
        int studyTimeMs,
        int questions,
      ) =>
          () async => Result.success((
                sessionCount: sessionCount,
                studyTimeMs: studyTimeMs,
                questions: questions,
              ));

      test(
          'settings load writes counters aggregated from completed sessions',
          () async {
        final repo = _MutatingSettingsRepository(SettingsBox());
        final controller = SettingsController(
          repo,
          statsSource: sourceWith(3, 60000, 42),
        );

        await controller.loadSettings();

        // Behavioral: the aggregates (as produced after completing
        // sessions) are persisted through the repository and reflected
        // in controller state, instead of staying at 0.
        expect(repo.updateStatsCalls, 1);
        expect(repo.stored.totalSessionCount, 3);
        expect(repo.stored.totalStudyTimeMs, 60000);
        expect(repo.stored.totalQuestions, 42);
        expect(controller.currentState.totalSessionCount, 3);
        expect(controller.currentState.totalStudyTimeMs, 60000);
        expect(controller.currentState.totalQuestions, 42);
      });

      test('refreshStats skips the write when counters are unchanged',
          () async {
        final repo = _MutatingSettingsRepository(SettingsBox(
          totalSessionCount: 3,
          totalStudyTimeMs: 60000,
          totalQuestions: 42,
        ));
        final controller = SettingsController(
          repo,
          statsSource: sourceWith(3, 60000, 42),
        );
        await controller.loadSettings();

        final result = await controller.refreshStats();

        expect(result.isSuccess, isTrue);
        expect(repo.updateStatsCalls, 0);
      });

      test('source failure is surfaced and keeps existing counters',
          () async {
        final repo = _MutatingSettingsRepository(SettingsBox(
          totalSessionCount: 7,
          totalStudyTimeMs: 7000,
          totalQuestions: 9,
        ));
        final controller = SettingsController(
          repo,
          statsSource: () async => Result.failure('session store unavailable'),
        );

        await controller.loadSettings();
        final result = await controller.refreshStats();

        // Behavioral: failure is returned to the caller (the settings
        // screen surfaces it) and the previously stored counters are not
        // overwritten with 0.
        expect(result.isFailure, isTrue);
        expect(result.error, contains('session store unavailable'));
        expect(repo.updateStatsCalls, 0);
        expect(controller.currentState.totalSessionCount, 7);
        expect(controller.currentState.totalStudyTimeMs, 7000);
        expect(controller.currentState.totalQuestions, 9);
      });

      test('repository failure is surfaced instead of silently rendering 0',
          () async {
        final repo = _MutatingSettingsRepository(SettingsBox())
          ..failUpdateStats = true;
        final controller = SettingsController(
          repo,
          statsSource: sourceWith(5, 5000, 11),
        );

        final result = await controller.refreshStats();

        expect(result.isFailure, isTrue);
        expect(result.error, contains('stats storage error'));
        expect(controller.currentState.totalSessionCount, 0);
      });
    });

    group('SettingsController.updateTaskModelConfig (#1072)', () {
      test('persists per-task config as JSON that round-trips', () async {
        final repo = _MutatingSettingsRepository(SettingsBox());
        final controller = SettingsController(repo);
        await controller.loadSettings();

        const config = TaskModelConfig(
          tutorModelId: 'tutor-special',
          mentorModelId: 'mentor-special',
        );
        final result = await controller.updateTaskModelConfig(config);

        expect(result.isSuccess, isTrue);
        // Behavioral: the persisted JSON decodes back to the same config,
        // so a restart (re-reading SettingsBox) restores it.
        final decoded = (jsonDecode(repo.stored.taskModelConfigJson)
            as Map<String, dynamic>);
        expect(decoded['mentorModelId'], 'mentor-special');
        expect(
          taskModelConfigFromSettingsJson(repo.stored.taskModelConfigJson),
          config,
        );
        expect(
          taskModelConfigFromSettingsJson(
            controller.currentState.taskModelConfigJson,
          ),
          config,
        );
      });
    });
  });
}
