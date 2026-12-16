import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/widgets/mermaid_diagram.dart';
import 'package:studyking/features/lessons/presentation/widgets/lesson_block_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  Widget buildApp(Widget widget) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: widget),
    );
  }

  LessonBlock block({
    LessonBlockType type = LessonBlockType.text,
    String content = 'Sample lesson content',
  }) {
    return LessonBlock(
      id: 'block-1',
      subjectId: 'subj-1',
      lessonId: 'lesson-1',
      type: type,
      content: content,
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

    testWidgets('whitespace-only answer is never marked correct (fallback scoring)', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'What is the capital of France?\nanswer: Paris',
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

    testWidgets('scores correct answer using fallback content parsing', (tester) async {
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

      expect(find.text('Correct'), findsOneWidget);
    });

    testWidgets('scores incorrect answer using fallback content parsing', (tester) async {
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

      expect(find.text('Incorrect answer'), findsOneWidget);
    });

    testWidgets('fallback does not grade substrings of declared answer as correct', (tester) async {
      for (final attempt in ['a', 'answer', 'Pari']) {
        await tester.pumpWidget(buildApp(
          LessonBlockCard(
            key: ValueKey('substring-$attempt'),
            block: block(
            type: LessonBlockType.quiz,
            content: 'What is the capital of France?\nanswer: Paris',
          )),
        ));

        await tester.enterText(find.byType(TextField), attempt);
        await tester.pump();
        await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
        await tester.pumpAndSettle();

        expect(find.text('Incorrect answer'), findsOneWidget,
            reason: '"$attempt" must not match declared answer "Paris"');
        expect(find.text('Correct'), findsNothing);
      }
    });

    testWidgets('fallback accepts any || alternative of declared answer', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'What is the capital of France?\nanswer: Paris||City of Light',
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

    testWidgets('quiz fallback when answerKey is empty and no answer in content', (tester) async {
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

      expect(find.text('Incorrect answer'), findsOneWidget);
    });

    testWidgets('declared answer line is not rendered before submission but still grades correct',
        (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'What is 2+2?\nanswer: 4',
        )),
      ));

      // The declared answer must not spoil the question before submission.
      expect(find.textContaining('answer: 4'), findsNothing);
      expect(find.text('What is 2+2?'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '4');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Correct'), findsOneWidget);
      // The expected answer is revealed only after submission.
      expect(find.text('The correct answer is: 4'), findsOneWidget);
    });

    testWidgets('inline declared answer is not rendered before submission',
        (tester) async {
      await tester.pumpWidget(buildApp(
        LessonBlockCard(block: block(
          type: LessonBlockType.quiz,
          content: 'What is 2+2? answer: 4',
        )),
      ));

      expect(find.textContaining('answer: 4'), findsNothing);
      expect(find.text('What is 2+2?'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '4');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pumpAndSettle();

      expect(find.text('Correct'), findsOneWidget);
    });

    testWidgets('quiz fallback with answer in content but empty answerKey scores correct', (tester) async {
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

    testWidgets('shows AI tutor button with onStartTutor', (tester) async {
      bool tutorTapped = false;
      await tester.pumpWidget(buildApp(
        LessonBlockCard(
          block: block(type: LessonBlockType.exercise),
          onStartTutor: () => tutorTapped = true,
        ),
      ));

      await tester.enterText(find.byType(TextField), 'My answer');
      await tester.pump();
      await tester.tap(find.text('AI Tutor'));
      expect(tutorTapped, isTrue);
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

      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Second slide'), findsAtLeastNWidgets(1));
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
}
