import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_feedback_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  group('PracticeFeedbackWidget', () {
    Widget wrap(Widget child) => MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Scaffold(body: child),
        );

    testWidgets('renders correct feedback with explanation', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Scaffold(
            body: PracticeFeedbackWidget(
              isCorrect: true,
              explanation: 'The capital of France is Paris.',
            ),
          ),
        ),
      );

      expect(find.text('Correct!'), findsOneWidget);
      expect(find.text('The capital of France is Paris.'), findsOneWidget);
    });

    testWidgets('renders incorrect feedback without explanation', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Scaffold(
            body: PracticeFeedbackWidget(
              isCorrect: false,
              explanation: null,
            ),
          ),
        ),
      );

      expect(find.text('Incorrect'), findsOneWidget);
    });

    testWidgets('renders correct feedback without explanation', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Scaffold(
            body: PracticeFeedbackWidget(
              isCorrect: true,
              explanation: null,
            ),
          ),
        ),
      );

      expect(find.text('Correct!'), findsOneWidget);
      expect(find.byIcon(Icons.lightbulb_outline), findsNothing);
    });

    testWidgets('wrong typed answer shows the correct answer',
        (tester) async {
      await tester.pumpWidget(
        wrap(
          PracticeFeedbackWidget(
            isCorrect: false,
            explanation: 'The capital of France is Paris.',
            correctAnswer: 'Paris',
          ),
        ),
      );

      expect(find.text('Incorrect'), findsOneWidget);
      expect(find.text('The correct answer is: Paris'), findsOneWidget);
      expect(find.text('The capital of France is Paris.'), findsOneWidget);
    });

    testWidgets('shows the correct answer when there is no explanation',
        (tester) async {
      await tester.pumpWidget(
        wrap(
          PracticeFeedbackWidget(
            isCorrect: false,
            correctAnswer: '5',
          ),
        ),
      );

      expect(find.text('Incorrect'), findsOneWidget);
      expect(find.text('The correct answer is: 5'), findsOneWidget);
    });

    testWidgets('markscheme steps are reachable when present',
        (tester) async {
      await tester.pumpWidget(
        wrap(
          PracticeFeedbackWidget(
            isCorrect: false,
            correctAnswer: 'x = 2',
            steps: [
              MarkSchemeStep(
                stepNumber: '1',
                requiredAnswer: '3x = 6',
                points: 1,
                description: 'Set up the equation',
              ),
            ],
          ),
        ),
      );

      // Collapsed by default: the step content is not built yet.
      expect(find.text('1. 3x = 6'), findsNothing);

      await tester.tap(find.text('Marking steps'));
      await tester.pumpAndSettle();

      expect(find.text('1. 3x = 6'), findsOneWidget);
      expect(find.text('Set up the equation'), findsOneWidget);
    });

    testWidgets(
      'renders the localized Spanish no-drawing verdict from the evaluator (#3573)',
      (tester) async {
        final es = lookupAppLocalizations(const Locale('es'));
        final evaluator = LlmAnswerEvaluator(
          llmClient: UnavailableMultimodalLlmClient(),
          transcriptionService: UnavailableTranscriptionService(),
          messages: ValidationMessagesForEvaluator.fromLocalizations(es),
        );
        final result = await evaluator.evaluateGraphDrawing('', null);

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('es'),
            home: Scaffold(
              body: PracticeFeedbackWidget(
                isCorrect: result.data!.isCorrect,
                explanation: result.data!.feedback,
              ),
            ),
          ),
        );

        expect(find.text('Incorrecto'), findsOneWidget);
        expect(find.text(es.noDrawingDetected), findsOneWidget);
        expect(
          find.text('No drawing detected. Please draw something.'),
          findsNothing,
        );
      },
    );
  });
}
