import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/llm_providers.dart'
    show llmTaskManagerProvider, llmUsageMeterProvider, taskModelConfigProvider;
import 'package:studyking/core/providers/prep_budget_providers.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/settings/presentation/settings_screen.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart'
    show subjectListProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';

import 'settings_screen_test_helpers.dart'
    show FakeLlmTaskManager, FakeLlmUsageMeter, FakePrepBudgetRepository;

/// Hand-written fake that persists mutations so widget tests can prove the
/// counters / per-task config are written through the repository (#991,
/// #1072), mirroring the real Hive-backed repository's behavior.
class _MutatingSettingsRepository extends SettingsRepository {
  SettingsBox stored;
  int updateStatsCalls = 0;

  _MutatingSettingsRepository(this.stored);

  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(stored);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    stored = stored.copyWith(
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
    updateStatsCalls++;
    stored = stored.copyWith(
      totalSessionCount: sessionCount,
      totalStudyTimeMs: studyTimeMs,
      totalQuestions: questions,
    );
    return Result.success(null);
  }
}

class _SyncingSettingsNotifier extends SettingsController {
  _SyncingSettingsNotifier(
    _MutatingSettingsRepository repo, {
    super.statsSource,
  }) : super(repo) {
    state = repo.stored;
  }
}

Widget _buildScreen(
  _MutatingSettingsRepository repo, {
  SettingsStatsSource? statsSource,
}) {
  final taskManager = FakeLlmTaskManager();
  final usageMeter = FakeLlmUsageMeter();
  final prepRepo = FakePrepBudgetRepository();
  final prepService = PrepBudgetService(
    meter: usageMeter,
    budget: prepRepo.current,
  );
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
        (ref) => _SyncingSettingsNotifier(repo, statsSource: statsSource),
      ),
      apiKeyProvider.overrideWith((ref) => const ApiCredential('')),
      selectedModelProvider.overrideWith((ref) => ''),
      llmTaskManagerProvider.overrideWith((ref) => taskManager),
      llmUsageMeterProvider.overrideWith((ref) => usageMeter),
      prepBudgetRepositoryProvider.overrideWith((ref) => prepRepo),
      prepBudgetSettingsProvider.overrideWith(
        (ref) => PrepBudgetSettingsController(prepRepo),
      ),
      prepBudgetServiceProvider.overrideWithValue(prepService),
      subjectListProvider.overrideWith((ref) async => []),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: const SettingsScreen(),
    ),
  );
}

Future<void> _pumpScreen(
  WidgetTester tester,
  _MutatingSettingsRepository repo, {
  SettingsStatsSource? statsSource,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(800, 3500);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_buildScreen(repo, statsSource: statsSource));
  await tester.pumpAndSettle();
}

void main() {
  group('SettingsScreen study analytics (#991)', () {
    testWidgets(
        'counters are written from session aggregates and shown on tiles',
        (tester) async {
      final repo = _MutatingSettingsRepository(SettingsBox());
      await _pumpScreen(
        tester,
        repo,
        statsSource: () async => Result.success((
          sessionCount: 3,
          studyTimeMs: 3661000,
          questions: 42,
        )),
      );

      // Behavioral: opening Settings synced the counters through the
      // repository and the tile now displays the real session count
      // instead of the initial 0.
      expect(repo.updateStatsCalls, greaterThanOrEqualTo(1));
      expect(repo.stored.totalSessionCount, 3);
      expect(repo.stored.totalStudyTimeMs, 3661000);
      expect(repo.stored.totalQuestions, 42);
      expect(find.text('3 sessions'), findsOneWidget);
    });

    testWidgets('aggregation failure is surfaced instead of rendering 0',
        (tester) async {
      final repo = _MutatingSettingsRepository(SettingsBox());
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 3500);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_buildScreen(
        repo,
        statsSource: () async => Result.failure('session store unavailable'),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Behavioral: the failure surfaces as a snackbar and no counter
      // write overwrote the stored values.
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(repo.updateStatsCalls, 0);
      expect(repo.stored.totalSessionCount, 0);
    });
  });

  group('SettingsScreen per-task models (#1072)', () {
    testWidgets('saving the dialog persists config and syncs the provider',
        (tester) async {
      final repo = _MutatingSettingsRepository(SettingsBox());
      await _pumpScreen(tester, repo);

      await tester.tap(find.text('Per-Task Models'));
      await tester.pumpAndSettle();

      expect(find.text('Mentor model'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Mentor model'),
        'mentor-special',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      // Behavioral: the value reached the repository (survives restart via
      // the persisted JSON) and the live router provider was synced.
      final decoded = jsonDecode(repo.stored.taskModelConfigJson)
          as Map<String, dynamic>;
      expect(decoded['mentorModelId'], 'mentor-special');
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      expect(
        container.read(taskModelConfigProvider).mentorModelId,
        'mentor-special',
      );
      // Dialog closed after a successful save.
      expect(find.byType(TextField), findsNothing);
    });
  });
}
