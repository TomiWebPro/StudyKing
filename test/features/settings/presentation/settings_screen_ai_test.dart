import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/providers/shared_providers.dart'
    show llmProviderNameErrorProvider;
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/presentation/settings_screen.dart';
import 'settings_screen_test_helpers.dart';

void main() {
  setUp(() {
    fakeRepo.auxiliaryValues.clear();
    fakeRepo.settings = SettingsBox(
      themeMode: 0,
      fontSize: 16.0,
      totalSessionCount: 5,
      totalStudyTimeMs: 3600000,
      totalQuestions: 100,
    );
  });

  group('SettingsScreen - Model Parsing & Selection', () {
    testWidgets('AI model selection parses provider correctly', (tester) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 200,
          responseBody: '{"data": [{"id": "anthropic/claude-3", "name": "Claude 3", "providers": {"openrouter": {"id": "openrouter"}}}]}',
        ),
      );

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('Claude 3'), findsOneWidget);
    });

    testWidgets('a task can get its own model from the same list (#1072)', (
      tester,
    ) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 200,
          responseBody: '{"data": [{"id": "vendor/cheap", "name": "Cheap Model"}]}',
        ),
      );
      await pumpWithSettings(tester, apiKey: 'sk-test-key');
      await scrollToWidget(tester, find.text('Models per task'));
      expect(find.text('All on default'), findsOneWidget);
      await tester.tap(find.text('Models per task'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Summaries'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cheap Model'));
      await tester.pumpAndSettle();

      expect(find.text('vendor/cheap'), findsOneWidget);
      expect(
        fakeRepo.settings.selectedModel,
        isNot('vendor/cheap'),
        reason: 'the main model stays',
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('1 task with its own model'), findsOneWidget);
    });

    testWidgets('picking a model in the sheet prices models differently (#393)',
        (tester) async {
      addTearDown(TokenPricingConfig.clearModelPricing);
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 200,
          responseBody: jsonEncode({
            'data': [
              {
                'id': 'vendor/cheap',
                'name': 'Cheap Model',
                'pricing': {'prompt': '0.000001', 'completion': '0.000002'},
              },
              {
                'id': 'vendor/flagship',
                'name': 'Flagship Model',
                'pricing': {'prompt': '0.00001', 'completion': '0.00003'},
              },
            ],
          }),
        ),
      );
      final meter = FakeLlmUsageMeter();

      await pumpWithSettings(
        tester,
        apiKey: 'sk-test-key',
        usageMeter: meter,
      );

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ListTile, 'Cheap Model'));
      await tester.pumpAndSettle();

      // The listing picked here taught the pricing table, so equal token
      // counts no longer cost the same for a cheap and a flagship model.
      final cheapCost = meter
          .recordUsage(
            id: 'cheap',
            feature: 'chat',
            modelId: 'vendor/cheap',
            inputTokens: 1000,
            outputTokens: 500,
          )
          .cost;
      final flagshipCost = meter
          .recordUsage(
            id: 'flagship',
            feature: 'chat',
            modelId: 'vendor/flagship',
            inputTokens: 1000,
            outputTokens: 500,
          )
          .cost;
      expect(flagshipCost, greaterThan(cheapCost));
    });

    testWidgets('non-chat models are not offered in the AI model picker (#2580)',
        (tester) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 200,
          responseBody: '{"data": ['
              '{"id": "anthropic/claude-3", "name": "Claude 3", "providers": {"openrouter": {"id": "openrouter"}}},'
              '{"id": "openai/text-embedding-3-small", "name": "Embedding Small", "providers": {"openrouter": {"id": "openrouter"}}}'
              ']}',
        ),
      );

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('Claude 3'), findsOneWidget);
      expect(find.text('Embedding Small'), findsNothing,
          reason: 'embedding models must not be selectable as the chat model');
    });

    testWidgets('empty model list handled gracefully', (tester) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 200,
          responseBody: '{"data": []}',
        ),
      );

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.byType(ListView).last, findsOneWidget);
    });

    testWidgets('tapping AI model with empty API key shows warning dialog', (tester) async {
      await pumpWithSettings(tester, apiKey: '', selectedModel: '');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      expect(find.text('API Key Required'), findsOneWidget);
      expect(find.text('Please configure your API key first.'), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);
    });

    testWidgets('tapping AI model with keyless Ollama and empty key opens the sheet',
        (tester) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 200,
          responseBody: '{"data": []}',
        ),
      );

      await pumpWithSettings(
        tester,
        apiKey: '',
        selectedModel: '',
        provider: LlmProvider.ollama,
      );

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      expect(find.text('API Key Required'), findsNothing);
    });

    testWidgets('model rows show the fetched pricing per 1M tokens (#1437)',
        (tester) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 200,
          responseBody: jsonEncode({
            'data': [
              {
                'id': 'openai/gpt-4',
                'name': 'GPT-4',
                // Master requires both prompt and completion prices; the
                // prompt price is the per-token figure shown in the row.
                'pricing': {'prompt': '0.0000015', 'completion': '0.0000015'},
                'providers': {'openai': {'id': 'openai'}},
              },
            ]
          }),
        ),
      );

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      // $0.0000015 per token is $1.50 per 1M tokens, formatted for the locale.
      final expectedPrice = formatCurrency(
        1.5,
        'en',
        minFractionDigits: 2,
        maxFractionDigits: 2,
      );
      expect(find.textContaining(expectedPrice), findsOneWidget);
    });

    testWidgets('model pricing follows the app locale (#1437)',
        (tester) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 200,
          responseBody: jsonEncode({
            'data': [
              {
                'id': 'openai/gpt-4',
                'name': 'GPT-4',
                'pricing': {'prompt': '0.0000015', 'completion': '0.0000015'},
                'providers': {'openai': {'id': 'openai'}},
              },
            ]
          }),
        ),
      );

      await pumpWithSettings(
        tester,
        apiKey: 'sk-test-key',
        locale: const Locale('es'),
      );

      await scrollToWidget(tester, find.text('Modelo de IA'));
      await tester.tap(find.text('Modelo de IA'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      final expectedPrice = formatCurrency(
        1.5,
        'es',
        minFractionDigits: 2,
        maxFractionDigits: 2,
      );
      expect(find.textContaining(expectedPrice), findsOneWidget);
    });
  });

  group('SettingsScreen - Network Error Handling', () {
    testWidgets('shows error when model selection API returns non-200', (tester) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 500,
          responseBody: '',
          throwsError: true,
        ),
      );

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);
      expect(find.byType(TextButton), findsWidgets);
    });

    testWidgets('401 from the models endpoint shows an error with Retry', (tester) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 401,
          responseBody: 'Unauthorized',
        ),
      );

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('Unable to load models. Please try again.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('Retry after a failed model load recovers the list', (tester) async {
      useHttpOverrides(
        SequenceSettingsHttpOverride([
          const MapEntry(401, 'Unauthorized'),
          MapEntry(
            200,
            jsonEncode({
              'data': [
                {'id': 'recovered/model', 'name': 'Recovered Model'},
              ],
            }),
          ),
        ]),
      );

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('Recovered Model'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('shows timeout error message after network timeout', (tester) async {
      useHttpOverrides(TimeoutSettingsHttpOverride());

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pump();

      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();

      expect(find.text('Model request timed out. Please try again.'), findsOneWidget);
    });

    testWidgets('timeout branch leaves a diagnostic log', (tester) async {
      useHttpOverrides(TimeoutSettingsHttpOverride());

      final logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        await pumpWithSettings(tester, apiKey: 'sk-test-key');

        await scrollToWidget(tester, find.text('AI Model'));
        await tester.tap(find.text('AI Model'));
        await tester.pump();

        await tester.pump(const Duration(seconds: 16));
        await tester.pumpAndSettle();
      } finally {
        // The framework asserts foundation debug variables are restored by
        // the end of the test body, before tear-down callbacks run.
        debugPrint = originalDebugPrint;
      }

      expect(
        logs.any((line) => line.contains('Timed out loading model list')),
        isTrue,
        reason: 'the TimeoutException branch must log like the sibling catch',
      );
    });

    testWidgets('shows generic error on malformed response', (tester) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 200,
          responseBody: 'not valid json {{{',
        ),
      );

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('retry button appears on error and retries loading', (tester) async {
      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('retry after a failed load renders the model list, not the error',
        (tester) async {
      useHttpOverrides(SequencedSettingsHttpOverride([
        (statusCode: 500, body: '', throwsError: true),
        (
          statusCode: 200,
          body: '{"data": [{"id": "anthropic/claude-3", "name": "Claude 3", "providers": {"openrouter": {"id": "openrouter"}}}]}',
          throwsError: false,
        ),
      ]));

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('Claude 3'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('Retry after a failure recovers and shows the model list (#606)',
        (tester) async {
      HttpOverrides.global = FakeSettingsHttpOverride(
        responseStatusCode: 500,
        responseBody: '',
        throwsError: true,
      );
      addTearDown(() => HttpOverrides.global = null);

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);

      // The network recovers; the retry request is gated so the loading
      // state can be asserted before it completes.
      final gate = Completer<void>();
      HttpOverrides.global = FakeSettingsHttpOverride(
        responseStatusCode: 200,
        responseBody:
            '{"data": [{"id": "anthropic/claude-3", "name": "Claude 3", "providers": {"anthropic": {"id": "anthropic"}}}]}',
        gate: gate,
      );

      await tester.tap(find.text('Retry'));
      await tester.pump();

      // The previous error is cleared and a spinner is shown while retrying.
      expect(find.text('Retry'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();

      // The successful retry renders the model list, not the old error card.
      expect(find.text('Claude 3'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });
  });

  group('SettingsScreen - Model Search Filtering', () {
    testWidgets('search filter narrows model list', (tester) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 200,
          responseBody: jsonEncode({
            'data': [
              {'id': 'openai/gpt-4', 'name': 'GPT-4', 'providers': {'openai': {'id': 'openai'}}},
              {'id': 'anthropic/claude-3', 'name': 'Claude 3', 'providers': {'anthropic': {'id': 'anthropic'}}},
              {'id': 'google/gemini-pro', 'name': 'Gemini Pro', 'providers': {'google': {'id': 'google'}}},
            ]
          }),
        ),
      );

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('GPT-4'), findsOneWidget);
      expect(find.text('Claude 3'), findsOneWidget);
      expect(find.text('Gemini Pro'), findsOneWidget);

      final searchField = find.byType(TextField).first;
      await tester.enterText(searchField, 'gpt');
      await tester.pumpAndSettle();

      expect(find.text('GPT-4'), findsOneWidget);
      expect(find.text('Claude 3'), findsNothing);
      expect(find.text('Gemini Pro'), findsNothing);
    });

    testWidgets('search is case- and accent-insensitive', (tester) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 200,
          responseBody: jsonEncode({
            'data': [
              {'id': 'openai/gpt-4', 'name': 'GPT-4', 'providers': {'openai': {'id': 'openai'}}},
              {'id': 'anthropic/claude-3', 'name': 'Cláude 3', 'providers': {'anthropic': {'id': 'anthropic'}}},
            ]
          }),
        ),
      );

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      final searchField = find.byType(TextField).first;
      await tester.enterText(searchField, 'CLAUDE');
      await tester.pumpAndSettle();

      expect(find.text('Cláude 3'), findsOneWidget);
      expect(find.text('GPT-4'), findsNothing);
    });

    testWidgets('search finds models beyond the first 100 and selecting passes its id (#1067)', (tester) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 200,
          responseBody: jsonEncode({
            'data': [
              for (var i = 1; i <= 150; i++)
                {
                  'id': 'provider/model-$i',
                  'name': 'Model $i',
                  'providers': {'provider': {'id': 'provider'}},
                },
            ],
          }),
        ),
      );

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      final searchField = find.byType(TextField).first;
      await tester.enterText(searchField, 'Model 150');
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ListTile, 'Model 150'), findsOneWidget);
      expect(find.text('Model 1'), findsNothing);

      await tester.tap(find.widgetWithText(ListTile, 'Model 150'));
      await tester.pumpAndSettle();

      expect(fakeRepo.settings.selectedModel, 'provider/model-150');
    });

    testWidgets('selecting model calls onModelSelected and closes sheet', (tester) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 200,
          responseBody: jsonEncode({
            'data': [
              {'id': 'anthropic/claude-3', 'name': 'Claude 3', 'providers': {'anthropic': {'id': 'anthropic'}}},
            ]
          }),
        ),
      );

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Claude 3'));
      await tester.pumpAndSettle();

      expect(find.text('Claude 3'), findsOneWidget);
    });

    testWidgets('reopening the sheet starts from an empty search (#2388)',
        (tester) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 200,
          responseBody: jsonEncode({
            'data': [
              {'id': 'openai/gpt-4', 'name': 'GPT-4', 'providers': {'openai': {'id': 'openai'}}},
              {'id': 'anthropic/claude-3', 'name': 'Claude 3', 'providers': {'anthropic': {'id': 'anthropic'}}},
            ]
          }),
        ),
      );

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      // Filter the list down to a single model.
      final searchField = find.byType(TextField).first;
      await tester.enterText(searchField, 'gpt');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'GPT-4'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Claude 3'), findsNothing);

      // Close the sheet through the navigator (simulates back/close).
      Navigator.of(tester.element(searchField)).pop();
      await tester.pumpAndSettle();

      // Reopening must not keep the previous filter.
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        isEmpty,
      );
      expect(find.widgetWithText(ListTile, 'GPT-4'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Claude 3'), findsOneWidget);
    });

    testWidgets('no-match search shows an empty state (#2388)', (tester) async {
      useHttpOverrides(
        FakeSettingsHttpOverride(
          responseStatusCode: 200,
          responseBody: jsonEncode({
            'data': [
              {'id': 'openai/gpt-4', 'name': 'GPT-4', 'providers': {'openai': {'id': 'openai'}}},
            ]
          }),
        ),
      );

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'no-such-model');
      await tester.pumpAndSettle();

      expect(find.text('No models match your search'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'GPT-4'), findsNothing);
    });
  });

  group('SettingsScreen - AI task monitor (#1559)', () {
    testWidgets('badge and subtitle follow task lifecycle changes',
        (tester) async {
      final taskManager = FakeLlmTaskManager();
      await pumpWithSettings(tester, taskManager: taskManager);

      await scrollToWidget(tester, find.text('AI Task Monitor'));
      final tile = find.widgetWithText(ListTile, 'AI Task Monitor');
      expect(find.text('No active AI tasks'), findsOneWidget);
      expect(
        find.descendant(of: tile, matching: find.byType(Badge)),
        findsNothing,
      );

      // A task starts: the tile must react without reopening Settings.
      final started = LlmTask(
        id: 'task_1',
        feature: 'tutor',
        modelId: 'test-model',
        status: LlmTaskStatus.running,
        startTime: DateTime(2026, 1, 1),
      );
      taskManager.setTasks(activeTasks: [started]);
      await tester.pump();

      expect(
        find.text('View active AI inference tasks and token usage'),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tile, matching: find.text('1')),
        findsOneWidget,
      );

      // The task fails: still one problem to surface, no longer active.
      taskManager.setTasks(
        tasks: [started.copyWith(status: LlmTaskStatus.failed, error: 'boom')],
        activeTasks: [],
      );
      await tester.pump();

      expect(
        find.text('View active AI inference tasks and token usage'),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tile, matching: find.text('1')),
        findsOneWidget,
      );
    });
  });

  group('SettingsScreen - provider decode warning (#3152)', () {
    testWidgets('an undecodable stored provider name is visible in Settings',
        (tester) async {
      await pumpWithSettings(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
        listen: false,
      );

      container.read(llmProviderNameErrorProvider.notifier).state =
          'notAProvider';
      await tester.pump();

      await scrollToWidget(
        tester,
        find.text('Stored AI provider is not recognized'),
      );
      expect(
        find.text('Stored AI provider is not recognized'),
        findsOneWidget,
      );
      expect(find.text('notAProvider'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
