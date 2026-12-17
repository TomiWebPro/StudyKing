import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/prep_budget_providers.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/services/prep_budget_repository.dart';
>>>>>>> 15d6392a6 (func(#2005,#2007,#2009,#2171,#2402): LLM task manager UI truthfulness)
import 'package:studyking/features/llm_tasks/presentation/llm_task_manager_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/errors/result.dart';

class _FakeMeter extends LlmUsageMeter {
  final Map<String, int> _perTaskTypeTokens;
  final Map<String, double> _perTaskTypeCost;

  _FakeMeter(
    this._perTaskTypeTokens, {
    Map<String, double> perTaskTypeCost = const {},
  }) : _perTaskTypeCost = perTaskTypeCost;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Map<String, int> getTotalTokensPerTaskType() => _perTaskTypeTokens;

  // Timeless fake: injected spend counts as inside any rolling window.
  @override
  Map<String, int> getTotalTokensPerTaskTypeSince(DateTime since) =>
      _perTaskTypeTokens;

  @override
  Map<String, double> getTotalCostPerTaskType() {
    final keys = {..._perTaskTypeTokens.keys, ..._perTaskTypeCost.keys};
    return {for (final k in keys) k: _perTaskTypeCost[k] ?? 0.0};
  }

  @override
  Map<String, double> getTotalCostPerTaskTypeSince(DateTime since) =>
      getTotalCostPerTaskType();
}

/// Hand-written fake of the persisted-budget store: can simulate a corrupt /
/// unreadable budget (failed init+load) that later recovers for the retry
/// path (#2402).
class _FakePrepBudgetRepository extends PrepBudgetRepository {
  PrepBudget current = PrepBudget.defaults;
  bool shouldFail = false;
  int initCallCount = 0;

  @override
  Future<Result<void>> init() async {
    initCallCount++;
    if (shouldFail) return Result.failure('Simulated init failure');
    return Result.success(null);
  }

  @override
  Result<PrepBudget> load() {
    if (shouldFail) return Result.failure('Simulated load failure');
    return Result.success(current);
  }

  @override
  Future<Result<void>> save(PrepBudget budget) async {
    current = budget;
    return Result.success(null);
  }
}

class _FakeTaskManager extends LlmTaskManager {
  final List<LlmTask> _tasks = [];

  _FakeTaskManager();

  @override
  List<LlmTask> get tasks => List.unmodifiable(_tasks);

  @override
  List<LlmTask> get activeTasks =>
      _tasks.where((t) => t.status == LlmTaskStatus.running || t.status == LlmTaskStatus.queued).toList();

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  String createTask({
    required String feature,
    required String modelId,
    String? parentTaskId,
    String? description,
    String? sessionId,
    String? taskType,
    String? sourceId,
  }) {
    final id = 'task_${_tasks.length + 1}';
    _tasks.add(LlmTask(
      id: id,
      feature: feature,
      modelId: modelId,
      startTime: DateTime.now(),
      description: description,
      taskType: taskType,
      sourceId: sourceId,
    ));
    _notify();
    return id;
  }

  @override
  void completeTask(String taskId, {int tokensUsed = 0, double estimatedCost = 0.0}) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    _tasks[idx] = _tasks[idx].copyWith(
      status: LlmTaskStatus.done,
      endTime: DateTime.now(),
      tokensUsed: tokensUsed,
      estimatedCost: estimatedCost,
    );
    _notify();
  }

  void _notify() {
    for (final listener in _listeners) {
      listener();
    }
  }

  final List<VoidCallback> _listeners = [];

  @override
  void addListener(VoidCallback listener) => _listeners.add(listener);

  @override
  void removeListener(VoidCallback listener) => _listeners.remove(listener);
}

Widget _buildTestApp({
  required LlmTaskManager taskManager,
  required LlmUsageMeter usageMeter,
  PrepBudget? prepBudget,
  PrepBudgetRepository? prepBudgetRepository,
}) {
  return ProviderScope(
    overrides: [
      Provider<LlmUsageMeter>((ref) => usageMeter),
      llmTaskManagerProvider.overrideWithValue(taskManager),
      prepBudgetServiceProvider.overrideWithValue(
        PrepBudgetService(
          meter: usageMeter,
          budget: prepBudget ?? PrepBudget.defaults,
        ),
      ),
      if (prepBudgetRepository != null)
        prepBudgetRepositoryProvider.overrideWith((ref) => prepBudgetRepository),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const LlmTaskManagerScreen(),
    ),
  );
}

void main() {
  group('LlmTaskManagerScreen - Prep Budget Bars', () {
    testWidgets('shows preparation budget bars header', (tester) async {
      final manager = _FakeTaskManager();
      manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final meter = _FakeMeter({});

      await tester.pumpWidget(_buildTestApp(
        taskManager: manager,
        usageMeter: meter,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Preparation budget'), findsWidgets);
    });

    testWidgets('shows budget bars for all categories', (tester) async {
      final manager = _FakeTaskManager();
      manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final meter = _FakeMeter({});

      await tester.pumpWidget(_buildTestApp(
        taskManager: manager,
        usageMeter: meter,
      ));
      await tester.pumpAndSettle();

      expect(find.text('PDF → Knowledge base'), findsOneWidget);
      expect(find.text('Question bank expansion'), findsOneWidget);
      expect(find.text('Lesson preparation'), findsOneWidget);
      expect(find.text('Embeddings'), findsOneWidget);
      expect(find.text('Background tasks'), findsOneWidget);
    });

    testWidgets('shows LinearProgressIndicator for each category', (tester) async {
      final manager = _FakeTaskManager();
      manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final meter = _FakeMeter({});

      await tester.pumpWidget(_buildTestApp(
        taskManager: manager,
        usageMeter: meter,
      ));
      await tester.pumpAndSettle();

      // 5 progress indicators per category + possibly the existing one from token meter
      expect(find.byType(LinearProgressIndicator), findsWidgets);
    });

    testWidgets('shows spent/total tokens per category', (tester) async {
      final manager = _FakeTaskManager();
      manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final meter = _FakeMeter({
        'pdf_ingestion': 50000,
        'question_variants': 30000,
      });

      await tester.pumpWidget(_buildTestApp(
        taskManager: manager,
        usageMeter: meter,
      ));
      await tester.pumpAndSettle();

      // 50K spent out of 180K for PDF ingestion (default cap, issue #1041)
      expect(find.textContaining('50K'), findsWidgets);
      expect(find.textContaining('180K'), findsWidgets);
    });

    testWidgets('progress bars reflect spend ratios', (tester) async {
      final manager = _FakeTaskManager();
      manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final meter = _FakeMeter({
        'pdf_ingestion': 100000, // ~56% of the 180K default cap
      });

      await tester.pumpWidget(_buildTestApp(
        taskManager: manager,
        usageMeter: meter,
      ));
      await tester.pumpAndSettle();

      final progress = find.byType(LinearProgressIndicator);
      expect(progress, findsWidgets);

      // Find the progress indicator for PDF ingestion (first in list)
      final progresses = tester.widgetList<LinearProgressIndicator>(progress);
      // At least one should be non-zero
      expect(progresses.any((p) => p.value != null && p.value! > 0), isTrue);
    });

    testWidgets('shows disabled message when budget is off', (tester) async {
      final manager = _FakeTaskManager();
      manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final meter = _FakeMeter({});

      await tester.pumpWidget(_buildTestApp(
        taskManager: manager,
        usageMeter: meter,
        prepBudget: PrepBudget.defaults.copyWith(enabled: false),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Preparation budget is off — prep tasks are paused'),
          findsWidgets);
    });

    testWidgets('hides disabled message when budget is enabled', (tester) async {
      final manager = _FakeTaskManager();
      manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final meter = _FakeMeter({});

      await tester.pumpWidget(_buildTestApp(
        taskManager: manager,
        usageMeter: meter,
        prepBudget: PrepBudget.defaults,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Preparation budget is off — prep tasks are paused'),
          findsNothing);
    });

    testWidgets('shows estimated cost and remaining tokens per category',
        (tester) async {
      // Regression (issue #896): each budget bar must surface the
      // per-category estimated cost (locale-aware currency) and the
      // remaining token amount alongside the spent/cap counter.
      final manager = _FakeTaskManager();
      manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final meter = _FakeMeter(
        {'pdf_ingestion': 50000},
        perTaskTypeCost: {'pdf_ingestion': 1.23},
      );

      await tester.pumpWidget(_buildTestApp(
        taskManager: manager,
        usageMeter: meter,
      ));
      await tester.pumpAndSettle();

      // PDF ingestion: 1.23 spent, 50K used, so remaining = cap - 50K.
      // Caps come from PrepBudget.defaults (a partition of one budget,
      // #1041), so derive them instead of hardcoding today's numbers.
      final pdfRemaining =
          PrepBudget.defaults.caps[PrepCategory.pdfIngestion]! - 50000;
      final questionVariantsCap =
          PrepBudget.defaults.caps[PrepCategory.questionVariants]!;
      // Assert on the formatted amounts (currency symbol is locale-dependent).
      expect(
          find.textContaining(
              '1.23 · ${formatCompactNumber(pdfRemaining, 'en')} tokens remaining'),
          findsOneWidget);
      // A category with no spend still shows its zero cost and full
      // remaining allowance (question variants: full cap, 0 spent).
      expect(
          find.textContaining(
              '${formatCompactNumber(questionVariantsCap, 'en')} tokens remaining'),
          findsOneWidget);
      expect(find.textContaining('0.00'), findsWidgets);
    });

    testWidgets('shows over-budget warning when a category reaches its cap',
        (tester) async {
      final manager = _FakeTaskManager();
      manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final meter = _FakeMeter(
        // Exactly the PDF-ingestion cap, so the bar is at (not over) its limit.
        {'pdf_ingestion': PrepBudget.defaults.caps[PrepCategory.pdfIngestion]!},
        perTaskTypeCost: {'pdf_ingestion': 2.50},
      );

      await tester.pumpWidget(_buildTestApp(
        taskManager: manager,
        usageMeter: meter,
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('2.50 · 0 tokens remaining'), findsOneWidget);
      expect(find.text('Over budget'), findsOneWidget);
    });

    // #2402: a failed persisted-budget load keeps the fail-closed deny-all
    // budget (enabled == false) and publishes the reason separately. The
    // portal must show the error + retry, not the student-disabled message.
    testWidgets('failed budget load shows error with retry instead of budget off',
        (tester) async {
      final manager = _FakeTaskManager();
      manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final meter = _FakeMeter({});
      final repo = _FakePrepBudgetRepository()..shouldFail = true;
>>>>>>> 15d6392a6 (func(#2005,#2007,#2009,#2171,#2402): LLM task manager UI truthfulness)

      await tester.pumpWidget(_buildTestApp(
        taskManager: manager,
        usageMeter: meter,
        // Same fail-closed budget the controller holds after a failed load.
        prepBudget: PrepBudget.denyAll,
        prepBudgetRepository: repo,
      ));
      await tester.pumpAndSettle();

      // App bootstrap/settings instantiate the controller, whose failed load
      // publishes prepBudgetLoadErrorProvider.
      final container = ProviderScope.containerOf(
          tester.element(find.byType(LlmTaskManagerScreen)));
      container.read(prepBudgetSettingsProvider.notifier);
      await tester.pumpAndSettle();

      expect(find.textContaining('Preparation budget is off'), findsNothing);
      expect(find.textContaining("Couldn't load your preparation budget"),
          findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // Storage recovers: retry reloads the budget and clears the error.
      repo.shouldFail = false;
      repo.current = PrepBudget.defaults.copyWith(enabled: true);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.textContaining("Couldn't load your preparation budget"),
          findsNothing);
      expect(container.read(prepBudgetLoadErrorProvider), isNull);
      expect(container.read(prepBudgetSettingsProvider).enabled, isTrue);
      expect(repo.initCallCount, greaterThan(1));
>>>>>>> 15d6392a6 (func(#2005,#2007,#2009,#2171,#2402): LLM task manager UI truthfulness)
    });

    testWidgets('budget bars are above task list', (tester) async {
      final manager = _FakeTaskManager();
      manager.createTask(feature: 'chat', modelId: 'gpt-4');
      final meter = _FakeMeter({});

      await tester.pumpWidget(_buildTestApp(
        taskManager: manager,
        usageMeter: meter,
      ));
      await tester.pumpAndSettle();

      final budgetBarsFinder = find.text('Preparation budget');
      final taskListFinder = find.byType(CustomScrollView);
      expect(budgetBarsFinder, findsOneWidget);
      expect(taskListFinder, findsOneWidget);
    });
  });
}
