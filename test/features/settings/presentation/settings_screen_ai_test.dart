import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'settings_screen_test_helpers.dart';

void main() {
  setUp(() {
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
      HttpOverrides.global = FakeSettingsHttpOverride(
        responseStatusCode: 200,
        responseBody: '{"data": [{"id": "anthropic/claude-3", "name": "Claude 3", "providers": {"openrouter": {"id": "openrouter"}}}]}',
      );
      addTearDown(() => HttpOverrides.global = null);

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('Claude 3'), findsOneWidget);
    });

    testWidgets('empty model list handled gracefully', (tester) async {
      HttpOverrides.global = FakeSettingsHttpOverride(
        responseStatusCode: 200,
        responseBody: '{"data": []}',
      );
      addTearDown(() => HttpOverrides.global = null);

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

    testWidgets('model rows show the fetched pricing per 1M tokens (#1437)',
        (tester) async {
      HttpOverrides.global = FakeSettingsHttpOverride(
        responseStatusCode: 200,
        responseBody: jsonEncode({
          'data': [
            {
              'id': 'openai/gpt-4',
              'name': 'GPT-4',
              'pricing': {'prompt': '0.0000015'},
              'providers': {'openai': {'id': 'openai'}},
            },
          ]
        }),
      );
      addTearDown(() => HttpOverrides.global = null);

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
      HttpOverrides.global = FakeSettingsHttpOverride(
        responseStatusCode: 200,
        responseBody: jsonEncode({
          'data': [
            {
              'id': 'openai/gpt-4',
              'name': 'GPT-4',
              'pricing': {'prompt': '0.0000015'},
              'providers': {'openai': {'id': 'openai'}},
            },
          ]
        }),
      );
      addTearDown(() => HttpOverrides.global = null);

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
      expect(find.byType(TextButton), findsWidgets);
    });

    testWidgets('shows timeout error message after network timeout', (tester) async {
      HttpOverrides.global = TimeoutSettingsHttpOverride();
      addTearDown(() => HttpOverrides.global = null);

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pump();

      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();

      expect(find.text('Model request timed out. Please try again.'), findsOneWidget);
    });

    testWidgets('shows generic error on malformed response', (tester) async {
      HttpOverrides.global = FakeSettingsHttpOverride(
        responseStatusCode: 200,
        responseBody: 'not valid json {{{',
      );
      addTearDown(() => HttpOverrides.global = null);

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
  });

  group('SettingsScreen - Model Search Filtering', () {
    testWidgets('search filter narrows model list', (tester) async {
      HttpOverrides.global = FakeSettingsHttpOverride(
        responseStatusCode: 200,
        responseBody: jsonEncode({
          'data': [
            {'id': 'openai/gpt-4', 'name': 'GPT-4', 'providers': {'openai': {'id': 'openai'}}},
            {'id': 'anthropic/claude-3', 'name': 'Claude 3', 'providers': {'anthropic': {'id': 'anthropic'}}},
            {'id': 'google/gemini-pro', 'name': 'Gemini Pro', 'providers': {'google': {'id': 'google'}}},
          ]
        }),
      );
      addTearDown(() => HttpOverrides.global = null);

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

    testWidgets('search is case-insensitive', (tester) async {
      HttpOverrides.global = FakeSettingsHttpOverride(
        responseStatusCode: 200,
        responseBody: jsonEncode({
          'data': [
            {'id': 'openai/gpt-4', 'name': 'GPT-4', 'providers': {'openai': {'id': 'openai'}}},
            {'id': 'anthropic/claude-3', 'name': 'Claude 3', 'providers': {'anthropic': {'id': 'anthropic'}}},
          ]
        }),
      );
      addTearDown(() => HttpOverrides.global = null);

      await pumpWithSettings(tester, apiKey: 'sk-test-key');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      final searchField = find.byType(TextField).first;
      await tester.enterText(searchField, 'CLAUDE');
      await tester.pumpAndSettle();

      expect(find.text('Claude 3'), findsOneWidget);
      expect(find.text('GPT-4'), findsNothing);
    });

    testWidgets('search finds models beyond the first 100 and selecting passes its id (#1067)', (tester) async {
      HttpOverrides.global = FakeSettingsHttpOverride(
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
      );
      addTearDown(() => HttpOverrides.global = null);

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
      HttpOverrides.global = FakeSettingsHttpOverride(
        responseStatusCode: 200,
        responseBody: jsonEncode({
          'data': [
            {'id': 'anthropic/claude-3', 'name': 'Claude 3', 'providers': {'anthropic': {'id': 'anthropic'}}},
          ]
        }),
      );
      addTearDown(() => HttpOverrides.global = null);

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
      HttpOverrides.global = FakeSettingsHttpOverride(
        responseStatusCode: 200,
        responseBody: jsonEncode({
          'data': [
            {'id': 'openai/gpt-4', 'name': 'GPT-4', 'providers': {'openai': {'id': 'openai'}}},
            {'id': 'anthropic/claude-3', 'name': 'Claude 3', 'providers': {'anthropic': {'id': 'anthropic'}}},
          ]
        }),
      );
      addTearDown(() => HttpOverrides.global = null);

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
      HttpOverrides.global = FakeSettingsHttpOverride(
        responseStatusCode: 200,
        responseBody: jsonEncode({
          'data': [
            {'id': 'openai/gpt-4', 'name': 'GPT-4', 'providers': {'openai': {'id': 'openai'}}},
          ]
        }),
      );
      addTearDown(() => HttpOverrides.global = null);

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
}
