import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show selectedModelProvider;
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/shared_providers.dart'
    show llmProviderProvider, settingsRepositoryProvider;
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/model_router.dart';
import 'package:studyking/features/settings/presentation/task_models_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import 'settings_screen_test_helpers.dart';

void main() {
  late FakeSettingsRepository repository;

  setUp(() => repository = FakeSettingsRepository());

  /// Shows the screen with a picker that always picks [picked].
  Future<ProviderContainer> pump(
    WidgetTester tester, {
    String picked = 'vendor/cheap',
    TaskModelConfig config = const TaskModelConfig(),
    List<bool>? results,
  }) async {
    await tester.binding.setSurfaceSize(const Size(400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(repository),
          llmProviderProvider.overrideWith((ref) => LlmProvider.openRouter),
          selectedModelProvider.overrideWith((ref) => 'vendor/main'),
          taskModelConfigProvider.overrideWith((ref) => config),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TaskModelsScreen(
            pickModel: (current, onSelected) async {
              final stored = await onSelected(picked);
              results?.add(stored);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(TaskModelsScreen)),
    );
  }

  testWidgets('a chosen model is stored and used for that task only', (
    tester,
  ) async {
    final container = await pump(tester);
    expect(find.text('Default: vendor/main'), findsWidgets);

    await tester.tap(find.text('Grading answers'));
    await tester.pumpAndSettle();

    expect(find.text('vendor/cheap'), findsOneWidget);
    final router = container.read(modelRouterProvider);
    expect(router.resolve(LlmTaskType.evaluation), 'vendor/cheap');
    expect(router.resolve(LlmTaskType.tutor), 'vendor/main');

    // What the next start reads.
    final stored = TaskModelConfig.decode(
      repository.settings.taskModelConfigJson,
    );
    expect(stored.evaluationModelId, 'vendor/cheap');
    expect(stored.providerName, 'openRouter');
  });

  testWidgets('reset restores the default', (tester) async {
    final container = await pump(
      tester,
      config: const TaskModelConfig(evaluationModelId: 'vendor/cheap'),
    );
    await tester.tap(find.byTooltip('Use the default for: Grading answers'));
    await tester.pumpAndSettle();

    expect(
      container.read(modelRouterProvider).resolve(LlmTaskType.evaluation),
      'vendor/main',
    );
    expect(repository.settings.taskModelConfigJson, isEmpty);
    expect(find.byIcon(Icons.restart_alt), findsNothing);
  });

  testWidgets('a failed save changes nothing and says so', (tester) async {
    repository.setFailUpdateSettings(true);
    final results = <bool>[];
    final container = await pump(tester, results: results);
    await tester.tap(find.text('Grading answers'));
    await tester.pumpAndSettle();

    expect(results, [false]);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(container.read(taskModelConfigProvider), const TaskModelConfig());
  });

  testWidgets('says which model reads pictures when the choice cannot', (
    tester,
  ) async {
    final container = await pump(
      tester,
      config: const TaskModelConfig(transcriptionModelId: 'vendor/text-only'),
    );
    final used = container
        .read(modelRouterProvider)
        .resolve(LlmTaskType.transcription);
    expect(used, isNot('vendor/text-only'));
    expect(
      find.text('vendor/text-only cannot do this. $used is used instead.'),
      findsOneWidget,
    );
  });

  testWidgets('models of another provider are left out', (tester) async {
    final container = await pump(
      tester,
      config: const TaskModelConfig(
        evaluationModelId: 'gpt-x',
        providerName: 'openAI',
      ),
    );
    expect(find.textContaining('gpt-x'), findsNothing);
    expect(
      container.read(modelRouterProvider).resolve(LlmTaskType.evaluation),
      'vendor/main',
    );
  });
}
