import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/llm_providers.dart' show llmAnswerEvaluatorProvider;
import 'package:studyking/core/services/llm_answer_evaluator.dart';
import '../../../../helpers/model_grader.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/widgets/mermaid_diagram.dart';
import 'package:studyking/features/lessons/presentation/widgets/lesson_block_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Grader whose evaluation stays pending until the test lets it complete, so
/// the in-between "grading" state can be observed.
class _PendingGrader extends WidgetTestGrader {
  final Completer<Result<EvaluationResult>> pending =
      Completer<Result<EvaluationResult>>();

  @override
  Future<Result<EvaluationResult>> evaluateTextAnswer({
    required String question,
    required String answer,
    required Markscheme markscheme,
    List<String> options = const [],
    String kind = 'written answer',
  }) => pending.future;
}

void main() {
  Widget buildApp(Widget widget, {Locale locale = const Locale('en'), double textScale = 1.0, LlmAnswerEvaluator? grader}) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: ProviderScope(
            overrides: [
              llmAnswerEvaluatorProvider.overrideWithValue(
                grader ?? WidgetTestGrader(),
              ),
            ],
            child: Scaffold(body: widget),
          ),
        ),
      ),
    );
  }

  LessonBlock block({
    LessonBlockType type = LessonBlockType.text,
    String content = 'Sample lesson content',
    String answerKey = '',
    List<String>? options,
    SlideType? slideType,
  }) {
    return LessonBlock(
      id: 'block-1',
      subjectId: 'subj-1',
      lessonId: 'lesson-1',
      type: type,
      content: content,
      answerKey: answerKey,
      options: options,
      slideType: slideType,
    );
  }

  group('LessonBlockCard', () {
    testWidgets('renders text block type with content', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(type: LessonBlockType.text)),
      ));

      expect(find.text('Sample lesson content'), findsOneWidget);
      expect(find.byIcon(Icons.description), findsOneWidget);
      expect(find.text('Explanation'), findsOneWidget);
    });

    testWidgets('renders example block type', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(type: LessonBlockType.example)),
      ));

      expect(find.byIcon(Icons.lightbulb), findsOneWidget);
      expect(find.text('Example'), findsOneWidget);
    });

    testWidgets('renders exercise block type', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(type: LessonBlockType.exercise)),
      ));

      expect(find.byIcon(Icons.edit_note), findsOneWidget);
      expect(find.text('Exercise'), findsOneWidget);
    });

    testWidgets('renders slide block type', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(type: LessonBlockType.slide)),
      ));

      expect(find.byIcon(Icons.slideshow), findsWidgets);
      expect(find.text('Slide'), findsOneWidget);
    });

    testWidgets(
      'localizes the slide type label instead of an English fallback',
      (tester) async {
        await tester.pumpWidget(
          buildApp(
            LessonBlockCard(
              block: block(
                type: LessonBlockType.slide,
                slideType: SlideType.example,
              ),
            ),
            locale: const Locale('es'),
          ),
        );

        expect(find.text('Ejemplo'), findsOneWidget);
        expect(find.text('Example'), findsNothing);
      },
    );

    testWidgets('renders quiz block type', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(type: LessonBlockType.quiz)),
      ));

      expect(find.byIcon(Icons.quiz_outlined), findsOneWidget);
      expect(find.text('Quiz'), findsOneWidget);
    });

    testWidgets('renders summary block type', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(type: LessonBlockType.summary)),
      ));

      expect(find.byIcon(Icons.checklist), findsOneWidget);
      expect(find.text('Summary'), findsOneWidget);
    });

    testWidgets('displays long content text', (tester) async {
      final longContent = 'A' * 500;
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(content: longContent)),
      ));

      expect(find.text(longContent), findsOneWidget);
    });
  });

  group('LessonBlockCard - Quiz', () {
    testWidgets('submit button is disabled when answer is empty', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(type: LessonBlockType.quiz, content: 'What is 2+2?')),
      ));

      final submitBtn = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Submit Answer'),
      );
      expect(submitBtn.onPressed, isNull);
    });

    testWidgets('submit button is disabled for whitespace-only answer', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(type: LessonBlockType.quiz, content: 'What is 2+2?')),
      ));

      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();

      final submitBtn = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Submit Answer'),
      );
      expect(submitBtn.onPressed, isNull);
    });

    testWidgets('whitespace-only answer is never marked correct', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'What is the capital of France?',
          answerKey: 'Paris',
        )),
      ));

      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();

      final submitBtn = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Submit Answer'),
      );
      expect(submitBtn.onPressed, isNull);

      // Tapping the disabled button must not submit a blank answer.
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Correct'), findsNothing);
      expect(find.text('Incorrect answer'), findsNothing);
    });

    testWidgets('submit button is disabled for whitespace-only answer with empty answerKey alternative', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: LessonBlock(
            id: 'q-blank', subjectId: 's1', lessonId: 'l1',
            type: LessonBlockType.quiz,
            content: 'What is 2+2?',
            answerKey: '4||',
          ),
        ),
      ));

      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();

      final submitBtn = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Submit Answer'),
      );
      expect(submitBtn.onPressed, isNull);
    });

    testWidgets('scores correct answer with answerKey (short answer)', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: LessonBlock(
            id: 'q1', subjectId: 's1', lessonId: 'l1',
            type: LessonBlockType.quiz,
            content: 'What is 2+2?',
            answerKey: '4||four',
          ),
        ),
      ));

      await tester.enterText(find.byType(TextField), '4');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Correct'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('scores incorrect answer with answerKey', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: LessonBlock(
            id: 'q2', subjectId: 's1', lessonId: 'l1',
            type: LessonBlockType.quiz,
            content: 'What is 2+2?',
            answerKey: '4||four',
          ),
        ),
      ));

      await tester.enterText(find.byType(TextField), 'five');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Incorrect answer'), findsOneWidget);
      expect(find.byIcon(Icons.cancel), findsOneWidget);
    });

    testWidgets('prose answer: is never used as a grading key', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'What is the capital of France?\nanswer: Paris',
        )),
      ));

      await tester.enterText(find.byType(TextField), 'Paris');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Correct'), findsNothing);
      expect(find.text('Answer submitted for review'), findsOneWidget);
    });

    testWidgets('keyless quiz never marks a correct answer wrong', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'What is the capital of France?\nanswer: Paris',
        )),
      ));

      await tester.enterText(find.byType(TextField), 'London');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Incorrect answer'), findsNothing);
      expect(find.text('Answer submitted for review'), findsOneWidget);
    });

    testWidgets('answerKey accepts any || alternative', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'What is the capital of France?',
          answerKey: 'Paris||City of Light',
        )),
      ));

      await tester.enterText(find.byType(TextField), 'city of light');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Correct'), findsOneWidget);
    });

    testWidgets('shows AI tutor button when onStartTutor provided after correct answer', (tester) async {
      bool tutorTapped = false;
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: LessonBlock(
            id: 'q3', subjectId: 's1', lessonId: 'l1',
            type: LessonBlockType.quiz,
            content: 'What is 2+2?',
            answerKey: '4',
          ),
          onStartTutor: () => tutorTapped = true,
        ),
      ));

      await tester.enterText(find.byType(TextField), '4');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('AI Tutor'), findsOneWidget);
      expect(find.byIcon(Icons.smart_toy), findsOneWidget);

      await tester.tap(find.text('AI Tutor'));
      expect(tutorTapped, isTrue);
    });

    testWidgets('incorrect quiz answer still shows AI tutor button when onStartTutor provided', (tester) async {
      bool tutorTapped = false;
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: LessonBlock(
            id: 'q4', subjectId: 's1', lessonId: 'l1',
            type: LessonBlockType.quiz,
            content: 'What is 2+2?',
            answerKey: '4',
          ),
          onStartTutor: () => tutorTapped = true,
        ),
      ));

      await tester.enterText(find.byType(TextField), 'wrong');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Incorrect answer'), findsOneWidget);
      expect(find.byIcon(Icons.cancel), findsOneWidget);
      expect(find.byIcon(Icons.smart_toy), findsOneWidget);

      await tester.tap(find.text('AI Tutor'));
      expect(tutorTapped, isTrue);
    });

    testWidgets('keyless quiz with no answer in content shows manual review, never incorrect',
        (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: LessonBlock(
            id: 'q5', subjectId: 's1', lessonId: 'l1',
            type: LessonBlockType.quiz,
            content: 'What is 2+2?',
            answerKey: '',
          ),
        ),
      ));

      await tester.enterText(find.byType(TextField), '4');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Incorrect answer'), findsNothing);
      expect(find.text('Answer submitted for review'), findsOneWidget);
      expect(find.byIcon(Icons.rate_review_outlined), findsOneWidget);
    });

    testWidgets('prose answer: is neither truncated nor used as a key',
        (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'Explain your answer: show your steps',
        )),
      ));

      // The prose is displayed in full, not cut at "answer:".
      expect(find.text('Explain your answer: show your steps'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'show your steps');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      // ...and the trailing prose is not the grading key.
      expect(find.text('Correct'), findsNothing);
      expect(find.text('Answer submitted for review'), findsOneWidget);
    });

    testWidgets('inline answer: prose stays visible and is not a key',
        (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'What is 2+2? answer: 4',
        )),
      ));

      expect(find.text('What is 2+2? answer: 4'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '4');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Correct'), findsNothing);
      expect(find.text('Answer submitted for review'), findsOneWidget);
    });

    testWidgets('prose answer with empty answerKey is not graded correct', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: LessonBlock(
            id: 'q6', subjectId: 's1', lessonId: 'l1',
            type: LessonBlockType.quiz,
            content: 'What is 2+2? answer: 4',
            answerKey: '',
          ),
        ),
      ));

      await tester.enterText(find.byType(TextField), '4');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Correct'), findsNothing);
      expect(find.text('Answer submitted for review'), findsOneWidget);
    });

    testWidgets('verdict is announced and focused after submitting a quiz (#3673)', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'What is 2+2?',
          answerKey: '4',
        )),
      ));

      await tester.enterText(find.byType(TextField), '4');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      final verdict = tester.getSemantics(find.byKey(const Key('lesson-block-verdict')));
      expect(verdict.flagsCollection.isLiveRegion, isTrue);
      expect(verdict.label, contains('Correct'));

      final focus = tester.widget<Focus>(find.byKey(const Key('lesson-block-verdict-focus')));
      expect(focus.focusNode?.hasFocus, isTrue);
    });

    testWidgets('grading state is announced while the answer is evaluated (#3673)', (tester) async {
      final grader = _PendingGrader();
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'What is 2+2?',
          answerKey: '4',
        )),
        grader: grader,
      ));

      await tester.enterText(find.byType(TextField), '4');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pump();

      final grading = tester.getSemantics(find.text('Grading your answer…'));
      expect(grading.flagsCollection.isLiveRegion, isTrue);
      expect(grading.label, contains('Grading your answer…'));

      grader.pending.complete(
        Result.success(EvaluationResult(isCorrect: true, score: 1, feedback: 'ok')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Correct'), findsOneWidget);
    });
  });

  group('LessonBlockCard - Quiz Multi-Choice', () {
    testWidgets('renders choice chips for multi-choice quiz', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'What is 2+2?\n? \n- 3\n- 4\n- 5\n- 6',
        )),
      ));

      expect(find.byType(ChoiceChip), findsNWidgets(4));
      expect(find.text('3'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('6'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('legacy ? marker line is not rendered in multi-choice question',
        (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'What is 2+2?\n?\n- 3\n- 4',
        )),
      ));

      expect(find.text('?'), findsNothing);
      expect(find.text('What is 2+2?'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNWidgets(2));
    });

    testWidgets('renders choice chips without marker and strips option lines from question', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'Q?\n- A\n- B',
        )),
      ));

      expect(find.byType(ChoiceChip), findsNWidgets(2));
      expect(find.byType(TextField), findsNothing);
      expect(find.text('A'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
      expect(find.textContaining('- A'), findsNothing);
      expect(find.textContaining('- B'), findsNothing);
      expect(find.text('Q?'), findsOneWidget);
    });

    testWidgets('marker without options shows TextField instead of dead submit', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'Q?\n?\nExplain',
        )),
      ));

      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.byType(TextField), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Because reasons');
      await tester.pump();

      final submitBtn = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Submit Answer'),
      );
      expect(submitBtn.onPressed, isNotNull);
    });

    testWidgets('plain question without marker or options shows TextField', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'Q?',
        )),
      ));

      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('math line starting with - stays in the question and is not an option',
        (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'Solve for x:\n-2x + 6 = 0',
        )),
      ));

      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.textContaining('-2x + 6 = 0'), findsOneWidget);
    });

    testWidgets('a lone dash line stays in the question instead of becoming an option',
        (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'Which one?\n- only candidate',
        )),
      ));

      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.textContaining('- only candidate'), findsOneWidget);
    });

    testWidgets('renders a one-option quiz from the model as a choice',
        (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'Pick one?',
          options: const ['Only choice'],
        )),
      ));

      expect(find.byType(ChoiceChip), findsOneWidget);
      expect(find.text('Only choice'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('structured options keep dash bullet lines in the question',
        (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'Explain this list:\n- first point\n- second point',
          options: const [],
        )),
      ));

      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.textContaining('- first point'), findsOneWidget);
      expect(find.textContaining('- second point'), findsOneWidget);
    });

    testWidgets('model options are authoritative over dash lines in content',
        (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'Pick one?\n- A\n- B',
          options: const ['X', 'Y'],
        )),
      ));

      expect(find.byType(ChoiceChip), findsNWidgets(2));
      expect(find.text('X'), findsOneWidget);
      expect(find.text('Y'), findsOneWidget);
      expect(find.text('A'), findsNothing);
      expect(find.text('B'), findsNothing);
      // Bullet lines are question content once options are structured.
      expect(find.textContaining('- A'), findsOneWidget);
      expect(find.textContaining('- B'), findsOneWidget);
    });

    testWidgets('selecting the correct structured option grades as correct',
        (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'What is 2+2?',
          answerKey: '4',
          options: const ['3', '4', '5'],
        )),
      ));

      await tester.tap(find.text('4'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Correct'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('legacy block persisted without options still uses the dash fallback',
        (tester) async {
      final legacy = LessonBlock.fromJson({
        'id': 'legacy-1',
        'subjectId': 's1',
        'lessonId': 'l1',
        'type': LessonBlockType.quiz.index,
        'content': 'Pick one?\n- A\n- B',
      });
      expect(legacy.options, isNull);

      await tester.pumpWidget(buildApp(LessonBlockCard(block: legacy)));

      expect(find.byType(ChoiceChip), findsNWidgets(2));
      expect(find.byType(TextField), findsNothing);
      expect(find.text('A'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
    });

    testWidgets('selecting correct multi-choice option and submitting shows correct', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: LessonBlock(
            id: 'mc1', subjectId: 's1', lessonId: 'l1',
            type: LessonBlockType.quiz,
            content: 'What is 2+2?\n? \n- 3\n- 4\n- 5\n- 6',
            answerKey: '4',
          ),
        ),
      ));

      await tester.tap(find.text('4'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Correct'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('selecting incorrect multi-choice option and submitting shows incorrect', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: LessonBlock(
            id: 'mc2', subjectId: 's1', lessonId: 'l1',
            type: LessonBlockType.quiz,
            content: 'What is 2+2?\n? \n- 3\n- 4\n- 5\n- 6',
            answerKey: '4',
          ),
        ),
      ));

      await tester.tap(find.text('5'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Incorrect answer'), findsOneWidget);
      expect(find.byIcon(Icons.cancel), findsOneWidget);
    });

    testWidgets('deselects previous choice when new choice selected', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'Pick one?\n? \n- A\n- B',
        )),
      ));

      await tester.tap(find.text('A'));
      await tester.pump();

      ChoiceChip chipA = tester.widget<ChoiceChip>(find.byType(ChoiceChip).first);
      expect(chipA.selected, isTrue);

      await tester.tap(find.text('B'));
      await tester.pump();

      chipA = tester.widget<ChoiceChip>(find.byType(ChoiceChip).first);
      expect(chipA.selected, isFalse);
      final chipB = tester.widget<ChoiceChip>(find.byType(ChoiceChip).last);
      expect(chipB.selected, isTrue);
    });

    testWidgets('AI tutor button shows after correct multi-choice answer', (tester) async {
      bool tutorTapped = false;
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: LessonBlock(
            id: 'mc3', subjectId: 's1', lessonId: 'l1',
            type: LessonBlockType.quiz,
            content: 'What is 2+2?\n? \n- 3\n- 4\n- 5\n- 6',
            answerKey: '4',
          ),
          onStartTutor: () => tutorTapped = true,
        ),
      ));

      await tester.tap(find.text('4'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('AI Tutor'), findsOneWidget);
      await tester.tap(find.text('AI Tutor'));
      expect(tutorTapped, isTrue);
    });
  });

  group('LessonBlockCard - Exercise', () {
    testWidgets('the answer field keeps its name once filled (#3950)',
        (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(type: LessonBlockType.exercise)),
      ));
      await tester.enterText(find.byType(TextField), 'my answer');
      await tester.pump();

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.decoration!.labelText, 'Your Answer');
    });

    testWidgets('submit button is disabled when answer is empty', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(type: LessonBlockType.exercise)),
      ));

      final submitBtn = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Submit Answer'),
      );
      expect(submitBtn.onPressed, isNull);
    });

    testWidgets('typing answer and submitting shows submitted state', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(type: LessonBlockType.exercise)),
      ));

      await tester.enterText(find.byType(TextField), 'My answer here');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('My answer here'), findsOneWidget);
      expect(find.text('Your Answer'), findsOneWidget);
    });

    testWidgets('AI tutor button appears only after submission', (tester) async {
      bool tutorTapped = false;
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: block(type: LessonBlockType.exercise),
          onStartTutor: () => tutorTapped = true,
        ),
      ));

      expect(find.text('AI Tutor'), findsNothing);
      await tester.enterText(find.byType(TextField), 'My answer');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AI Tutor'));
      expect(tutorTapped, isTrue);
    });

    testWidgets('wrong exercise answer shows the verdict and the answer key', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.exercise,
          content: 'What is 6 x 7?',
          answerKey: '42',
        )),
      ));

      await tester.enterText(find.byType(TextField), '41');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Incorrect answer'), findsOneWidget);
      expect(find.byIcon(Icons.cancel), findsOneWidget);
      expect(find.text('The correct answer is: 42'), findsOneWidget);
    });

    testWidgets('correct exercise answer shows the correct verdict', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.exercise,
          content: 'What is 6 x 7?',
          answerKey: '42',
        )),
      ));

      await tester.enterText(find.byType(TextField), '42');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Correct'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('keyless exercise shows the manual-review state without a key line', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.exercise,
          content: 'Explain your reasoning.',
        )),
      ));

      await tester.enterText(find.byType(TextField), 'Because it follows.');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Answer submitted for review'), findsOneWidget);
      expect(find.text('Incorrect answer'), findsNothing);
      expect(find.textContaining('The correct answer is'), findsNothing);
    });

    testWidgets('submit without AI tutor still shows submitted answer', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(type: LessonBlockType.exercise)),
      ));

      await tester.enterText(find.byType(TextField), 'Answer without tutor');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Answer without tutor'), findsOneWidget);
      expect(find.text('Your Answer'), findsOneWidget);
      expect(find.byIcon(Icons.smart_toy), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Submit Answer'), findsNothing);
    });

    testWidgets('action row wraps without overflow at 375x800, 2.0x text scale, es', (tester) async {
      await tester.binding.setSurfaceSize(const Size(375, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: block(type: LessonBlockType.exercise, content: 'Resuelve la ecuacion', answerKey: 'x=2'),
          onStartTutor: () {},
        ),
        locale: const Locale('es'),
        textScale: 2.0,
      ));

      await tester.enterText(find.byType(TextField), 'x=2');
      await tester.pump();

      expect(tester.takeException(), isNull);

      final l10n = AppLocalizations.of(tester.element(find.byType(LessonBlockCard)))!;
      expect(find.text(l10n.submitAnswer).hitTestable(), findsOneWidget);
    });
  });

  group('LessonBlockCard - State persistence', () {
    Widget scrollableWith(Widget card) {
      return ListView.builder(
        itemCount: 40,
        itemBuilder: (context, i) {
          if (i == 0) return card;
          return SizedBox(height: 200, child: Text('Spacer $i'));
        },
      );
    }

    testWidgets('submitted quiz verdict survives scrolling out of view and back',
        (tester) async {
      await tester.pumpWidget(buildApp(scrollableWith(
        LessonBlockCard(
          block: LessonBlock(
            id: 'quiz-scroll', subjectId: 's1', lessonId: 'l1',
            type: LessonBlockType.quiz,
            content: 'What is 2+2?',
            answerKey: '4',
          ),
        ),
      )));

      await tester.enterText(find.byType(TextField), '4');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();
      expect(find.text('Correct'), findsOneWidget);

      // Scroll the quiz far outside the viewport and its cache extent.
      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, 3000));
      await tester.pumpAndSettle();

      expect(find.text('Correct'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('submitted exercise answer survives scrolling out of view and back',
        (tester) async {
      await tester.pumpWidget(buildApp(scrollableWith(
        LessonBlockCard(
          block: LessonBlock(
            id: 'exercise-scroll', subjectId: 's1', lessonId: 'l1',
            type: LessonBlockType.exercise,
            content: 'Explain the derivative',
          ),
        ),
      )));

      await tester.enterText(find.byType(TextField), 'Rate of change');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();
      expect(find.text('Your Answer'), findsOneWidget);
      expect(find.text('Rate of change'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, 3000));
      await tester.pumpAndSettle();

      expect(find.text('Your Answer'), findsOneWidget);
      expect(find.text('Rate of change'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });
  });

  group('LessonBlockCard - Slide', () {
    testWidgets('tapping slide opens full screen dialog with content', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(type: LessonBlockType.slide)),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(InkWell));
      await tester.pumpAndSettle();

      expect(find.text('Sample lesson content'), findsAtLeastNWidgets(1));
      expect(find.byIcon(Icons.close), findsOneWidget);
    });

    testWidgets('full screen dialog shows page indicator for single slide', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(type: LessonBlockType.slide)),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(InkWell));
      await tester.pumpAndSettle();

      expect(find.text('1 / 1'), findsWidgets);
    });

    testWidgets('single slide does not show navigation buttons', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(type: LessonBlockType.slide)),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(InkWell));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.chevron_left), findsNothing);
      expect(find.byIcon(Icons.chevron_right), findsNothing);
    });

    testWidgets('multi-slide mode shows page indicator and navigation', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: block(type: LessonBlockType.slide, content: 'First slide'),
          allBlocks: [
            LessonBlock(id: 's1', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.slide, content: 'First slide', order: 0),
            LessonBlock(id: 's2', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.slide, content: 'Second slide', order: 1),
          ],
          blockIndex: 0,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(InkWell));
      await tester.pumpAndSettle();

      expect(find.text('First slide'), findsAtLeastNWidgets(1));
      expect(find.text('1 / 2'), findsWidgets);
      expect(find.byIcon(Icons.chevron_left), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    });

    testWidgets('navigating to next slide shows second slide content', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: block(type: LessonBlockType.slide, content: 'First slide'),
          allBlocks: [
            LessonBlock(id: 's1', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.slide, content: 'First slide', order: 0),
            LessonBlock(id: 's2', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.slide, content: 'Second slide', order: 1),
          ],
          blockIndex: 0,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(InkWell));
      await tester.pumpAndSettle();

      expect(find.text('1 / 2'), findsWidgets);

      tester.takeAnnouncements();
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Second slide'), findsAtLeastNWidgets(1));
      // A screen reader hears that the page changed (#3677).
      expect(tester.takeAnnouncements().map((a) => a.message), ['2 / 2']);
    });

    testWidgets('close button exits the full screen dialog', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(type: LessonBlockType.slide)),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(InkWell));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.close), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.close), findsNothing);
    });

    testWidgets('full screen dialog disposes its PageController on close', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: block(type: LessonBlockType.slide, content: 'First slide'),
          allBlocks: [
            LessonBlock(id: 's1', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.slide, content: 'First slide', order: 0),
            LessonBlock(id: 's2', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.slide, content: 'Second slide', order: 1),
          ],
          blockIndex: 0,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(InkWell));
      await tester.pumpAndSettle();

      // While the dialog is open, the PageView is attached to the controller.
      final PageController controller =
          tester.widget<PageView>(find.byType(PageView)).controller!;
      expect(controller.hasClients, isTrue);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      // The route popped, so the Scrollable detached its position.
      expect(controller.hasClients, isFalse);
      // The controller itself must have been disposed: in debug builds,
      // using a disposed ChangeNotifier reports an error. A leaked
      // (never-disposed) controller would silently accept the listener.
      expect(
        () => controller.addListener(() {}),
        throwsA(isA<FlutterError>()),
      );
    });

    testWidgets('navigating back to previous slide shows first slide', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: block(type: LessonBlockType.slide, content: 'First slide'),
          allBlocks: [
            LessonBlock(id: 's1', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.slide, content: 'First slide', order: 0),
            LessonBlock(id: 's2', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.slide, content: 'Second slide', order: 1),
          ],
          blockIndex: 0,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(InkWell));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Second slide'), findsAtLeastNWidgets(1));

      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('First slide'), findsAtLeastNWidgets(1));
      expect(find.text('1 / 2'), findsWidgets);
    });
  });

  group('LessonBlockCard - parent-held answer state survives scroll-out', () {
    // Mirrors LessonDetailScreen: the parent owns one
    // LessonBlockAnswerState per block id and passes it down, so the
    // answer must survive the card State being disposed while the
    // ListView scrolls it off-screen (#951).
    Widget buildScrollHarness(
      LessonBlock first,
      Map<String, LessonBlockAnswerState> states,
    ) {
      return buildApp(
        ListView.builder(
          itemCount: 20,
          // Keep-alives would preserve the card State across the scroll, so
          // the tests below would pass even if the card ignored the
          // parent-owned state. Disabling them forces the off-screen card
          // to be disposed, which is the #951 scenario.
          addAutomaticKeepAlives: false,
          itemBuilder: (context, i) {
            if (i == 0) {
              return LessonBlockCard(
                key: ValueKey(first.id),
                block: first,
                answerState: states.putIfAbsent(
                  first.id,
                  LessonBlockAnswerState.new,
                ),
              );
            }
            return SizedBox(height: 300, child: Text('Filler $i'));
          },
        ),
      );
    }

    testWidgets('submitted quiz answer survives scrolling away and back',
        (tester) async {
      final states = <String, LessonBlockAnswerState>{};
      await tester.pumpWidget(buildScrollHarness(
        LessonBlock(
          id: 'scroll-quiz',
          subjectId: 's1',
          lessonId: 'l1',
          type: LessonBlockType.quiz,
          content: 'What is 2+2?',
          answerKey: '4',
        ),
        states,
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '4');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();
      expect(find.text('Correct'), findsOneWidget);

      // Scroll the quiz well out of view so its State is disposed.
      await tester.drag(find.byType(ListView), const Offset(0, -4000));
      await tester.pumpAndSettle();
      expect(find.text('Correct'), findsNothing);
      expect(find.text('What is 2+2?'), findsNothing);

      // Scroll back: the submitted feedback must be restored, not reset
      // to an unanswered TextField.
      await tester.drag(find.byType(ListView), const Offset(0, 4000));
      await tester.pumpAndSettle();
      expect(find.text('Correct'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Submit Answer'), findsNothing);
    });

    testWidgets('submitted exercise answer survives scrolling away and back',
        (tester) async {
      final states = <String, LessonBlockAnswerState>{};
      await tester.pumpWidget(buildScrollHarness(
        LessonBlock(
          id: 'scroll-exercise',
          subjectId: 's1',
          lessonId: 'l1',
          type: LessonBlockType.exercise,
          content: 'Write about gravity',
        ),
        states,
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Gravity pulls');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();
      expect(find.text('Gravity pulls'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -4000));
      await tester.pumpAndSettle();
      expect(find.text('Gravity pulls'), findsNothing);

      await tester.drag(find.byType(ListView), const Offset(0, 4000));
      await tester.pumpAndSettle();
      expect(find.text('Gravity pulls'), findsOneWidget);
      expect(find.text('Your Answer'), findsOneWidget);
    });

    testWidgets('switching answerState re-seeds the text controllers',
        (tester) async {
      // The parent can hand the same card a different state object (e.g.
      // a new student's per-block map); didUpdateWidget must re-seed the
      // controllers from the incoming state instead of keeping stale text.
      final quizBlock = LessonBlock(
        id: 'swap-quiz',
        subjectId: 's1',
        lessonId: 'l1',
        type: LessonBlockType.quiz,
        content: 'What is 2+2?',
        answerKey: '4',
      );
      Widget buildWith(LessonBlockAnswerState state) => buildApp(
            LessonBlockCard(
              key: const ValueKey('swap-card'),
              block: quizBlock,
              answerState: state,
            ),
          );

      final firstState = LessonBlockAnswerState()..quizAnswer = 'first draft';
      final secondState = LessonBlockAnswerState()..quizAnswer = 'second draft';

      await tester.pumpWidget(buildWith(firstState));
      await tester.pumpAndSettle();
      expect(find.text('first draft'), findsOneWidget);

      await tester.pumpWidget(buildWith(secondState));
      await tester.pumpAndSettle();
      expect(find.text('second draft'), findsOneWidget);
      expect(find.text('first draft'), findsNothing);
    });
  });

  group('LessonBlockCard - Visual / Analogy', () {
    testWidgets('renders visual block with insights icon and Visual label',
        (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.visual,
          content: 'A simple explanation without diagrams',
        )),
      ));

      expect(find.byIcon(Icons.insights), findsOneWidget);
      expect(find.text('Visual'), findsOneWidget);
      expect(find.text('A simple explanation without diagrams'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders analogy block with compare icon and Analogy label',
        (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.analogy,
          content: 'Learning is like tending a garden',
        )),
      ));

      expect(find.byIcon(Icons.compare), findsOneWidget);
      expect(find.text('Analogy'), findsOneWidget);
      expect(find.text('Learning is like tending a garden'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders mermaid diagram inside visual block instead of raw code',
        (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.visual,
          content: '```mermaid\nflowchart TD\nA[Start] --> B[End]\n```',
        )),
      ));

      expect(find.byType(MermaidDiagram), findsOneWidget);
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('End'), findsOneWidget);
      // Raw Mermaid source must never be visible.
      expect(find.text('flowchart TD'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders mermaid diagram inside analogy block', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.analogy,
          content: '```mermaid\npie title Parts\n"Head" : 75\n"Tail" : 25\n```',
        )),
      ));

      expect(find.byType(MermaidDiagram), findsOneWidget);
      expect(find.text('Parts'), findsOneWidget);
      expect(find.text('Head (75%)'), findsOneWidget);
      expect(find.text('Tail (25%)'), findsOneWidget);
      expect(find.text('pie title Parts'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  // #2475: submitted answers must be reported to the parent so lesson study
  // can reach the shared session/mastery recorder.
  group('answer reporting', () {
    testWidgets('quiz submit reports the graded correctness and answer',
        (tester) async {
      final reported = <(bool?, String)>[];
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: block(
            type: LessonBlockType.quiz,
            content: 'Capital of France?\n- Paris\n- Rome',
            answerKey: 'Paris',
          ),
          onAnswered: (_, isCorrect, answer) =>
              reported.add((isCorrect, answer)),
        ),
      ));

      await tester.tap(find.text('Paris'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pump();

      // The answer text travels with the verdict so a recorder can persist
      // the attempt itself (#3775).
      expect(reported, [(true, 'Paris')]);
    });

    testWidgets('wrong quiz answer reports false', (tester) async {
      final reported = <bool?>[];
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: block(
            type: LessonBlockType.quiz,
            content: 'Capital of France?\n- Paris\n- Rome',
            answerKey: 'Paris',
          ),
          onAnswered: (_, isCorrect, __) => reported.add(isCorrect),
        ),
      ));

      await tester.tap(find.text('Rome'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pump();

      expect(reported, [false]);
    });

    testWidgets('exercise with an answer key reports graded correctness',
        (tester) async {
      final reported = <bool?>[];
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: block(
            type: LessonBlockType.exercise,
            content: 'What is 6 x 7?',
            answerKey: '42',
          ),
          onAnswered: (_, isCorrect, __) => reported.add(isCorrect),
        ),
      ));

      await tester.enterText(find.byType(TextField), '42');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pump();

      expect(reported, [true]);
    });

    testWidgets('wrong exercise answer reports false', (tester) async {
      final reported = <bool?>[];
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: block(
            type: LessonBlockType.exercise,
            content: 'What is 6 x 7?',
            answerKey: '42',
          ),
          onAnswered: (_, isCorrect, __) => reported.add(isCorrect),
        ),
      ));

      await tester.enterText(find.byType(TextField), '41');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pump();

      expect(reported, [false]);
    });

    testWidgets('ungraded exercise reports a null correctness', (tester) async {
      final reported = <bool?>[];
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: block(
            type: LessonBlockType.exercise,
            content: 'Explain your reasoning.',
          ),
          onAnswered: (_, isCorrect, __) => reported.add(isCorrect),
        ),
      ));

      await tester.enterText(find.byType(TextField), 'Because it follows.');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pump();

      expect(reported, [null]);
    });

    testWidgets('verdict is announced and focused after submitting an exercise (#3673)', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.exercise,
          content: 'Explain your reasoning.',
        )),
      ));

      await tester.enterText(find.byType(TextField), 'Because it follows.');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      final verdict = tester.getSemantics(find.byKey(const Key('lesson-block-verdict')));
      expect(verdict.flagsCollection.isLiveRegion, isTrue);
      expect(verdict.label, contains('Answer submitted for review'));

      final focus = tester.widget<Focus>(find.byKey(const Key('lesson-block-verdict-focus')));
      expect(focus.focusNode?.hasFocus, isTrue);
    });
  });
}
