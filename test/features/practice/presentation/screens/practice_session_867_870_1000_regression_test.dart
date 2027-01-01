import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/practice/presentation/screens/practice_results_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

import '../../../../helpers/navigator_observer_helper.dart';
import '../shared_test_helpers.dart';

final _l10n = AppLocalizationsEn();

class _FlakyCreateQuestionRepository extends FakeQuestionRepository {
  _FlakyCreateQuestionRepository(super.result);

  bool failCreate = true;
  int createAttempts = 0;
  final List<Question> created = [];

  @override
  Future<Result<void>> create(Question question) async {
    createAttempts++;
    if (failCreate) return Result.failure('disk full');
    created.add(question);
    return Result.success(null);
  }
}

Future<void> _openSession(WidgetTester tester) async {
  await tester.tap(find.text('Open Session'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _answerTyped(WidgetTester tester, String answer) async {
  await tester.enterText(find.byType(TextField).first, answer);
  await tester.pump();
  await tester.ensureVisible(find.text(_l10n.submitAnswer));
  await tester.pumpAndSettle();
  await tester.tap(find.text(_l10n.submitAnswer));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _tapNext(WidgetTester tester) async {
  await tester.ensureVisible(find.text(_l10n.next));
  await tester.pumpAndSettle();
  await tester.tap(find.text(_l10n.next));
  await tester.pumpAndSettle();
}

Finder _dialogSaveButton() => find.descendant(
  of: find.byType(AlertDialog),
  matching: find.widgetWithText(FilledButton, _l10n.save),
);

Finder _dialogTextFields() => find.descendant(
  of: find.byType(AlertDialog),
  matching: find.byType(TextField),
);

void main() {
  group('delayed pop on results (#867)', () {
    testWidgets(
      'results stay past 500 ms and Practice Again is never popped by a stale callback',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final observer = TestNavigatorObserver();
        final questions = [
          question(
            id: 'q1',
            text: 'Only question',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
        ];

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          orderedQuestionIds: const ['q1'],
          observer: observer,
        ));
        await _openSession(tester);
        await _answerTyped(tester, 'a');
        await _tapNext(tester);

        // Past the old 500 ms exit delay the results screen must stay.
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
        expect(find.text(_l10n.practiceComplete), findsOneWidget);
        expect(observer.poppedRoutes, isEmpty);

        // Restarting must not be popped by any stale delayed callback.
        await tester.tap(find.text(_l10n.practiceAgain));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        expect(find.text('Only question'), findsOneWidget);
        expect(find.text(_l10n.submitAnswer), findsOneWidget);
        expect(observer.poppedRoutes, isEmpty);
      },
    );
  });

  group('failed question save (#870)', () {
    testWidgets(
      'failed create shows an error, keeps the typed draft, and retry succeeds',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final repo = _FlakyCreateQuestionRepository(Result.success([
          question(
            id: 'q1',
            text: 'Existing question',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
        ]));

        await tester.pumpWidget(sessionApp(
          result: Result.success(const []),
          orderedQuestionIds: const ['q1'],
          questionRepository: repo,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(_l10n.createQuestion));
        await tester.pumpAndSettle();

        await tester.enterText(_dialogTextFields().first, 'Capital of France?');
        await tester.pump();

        final typeDropdown = find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(DropdownButtonFormField<String>),
            )
            .first;
        await tester.ensureVisible(typeDropdown);
        await tester.tap(typeDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.textAnswer).last);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('createQuestionCorrectAnswer')),
          'Paris',
        );
        await tester.pump();

        await tester.tap(_dialogSaveButton());
        await tester.pumpAndSettle();

        // Failure is surfaced inside the still-open dialog and the
        // typed question survives so the student can retry.
        expect(repo.createAttempts, 1);
        expect(repo.created, isEmpty);
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(
          find.byKey(const Key('createQuestionSaveError')),
          findsOneWidget,
        );
        expect(find.text(_l10n.somethingWentWrong), findsWidgets);
        final draftText = tester
            .widget<TextField>(_dialogTextFields().first)
            .controller!
            .text;
        expect(draftText, 'Capital of France?');

        repo.failCreate = false;
        await tester.tap(_dialogSaveButton());
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(repo.createAttempts, 2);
        expect(repo.created, hasLength(1));
        expect(repo.created.single.text, 'Capital of France?');
        expect(repo.created.single.markscheme?.correctAnswer, 'Paris');
      },
    );
  });

  group('review data for unanswered questions (#1000)', () {
    testWidgets(
      'partially answered session does not count skipped questions as incorrect in review',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final questions = [
          question(
            id: 'q1',
            text: 'First answered',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
          question(
            id: 'q2',
            text: 'Skipped question',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
          question(
            id: 'q3',
            text: 'Third answered',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
        ];

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          orderedQuestionIds: const ['q1', 'q2', 'q3'],
        ));
        await _openSession(tester);

        await _answerTyped(tester, 'a');
        await _tapNext(tester);

        // Skip q2 without answering, then answer q3 correctly. With no
        // mistakes the session completes straight to the results screen.
        await tester.ensureVisible(find.text(_l10n.skip));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.skip));
        await tester.pumpAndSettle();
        expect(find.text('Third answered'), findsOneWidget);

        await _answerTyped(tester, 'a');
        await _tapNext(tester);
        await tester.pumpAndSettle();

        expect(find.text(_l10n.practiceComplete), findsOneWidget);
        // Manual/AI breakdown counts only answered questions (2/2),
        // not the skipped one as a third (incorrect) answer.
        expect(find.textContaining('2/2'), findsWidgets);

        await tester.tap(find.text(_l10n.reviewMistakes));
        await tester.pumpAndSettle();

        expect(find.text('First answered'), findsOneWidget);
        expect(find.text('Third answered'), findsOneWidget);
        expect(find.text('Skipped question'), findsNothing);
        expect(find.text(_l10n.questionNumber(1)), findsOneWidget);
        expect(find.text(_l10n.questionNumber(2)), findsOneWidget);
        expect(find.text(_l10n.questionNumber(3)), findsNothing);
      },
    );

    testWidgets(
      'results screen excludes never-answered entries from breakdown and review dialog',
      (tester) async {
        final answered = Question(
          id: 'q1',
          text: 'Answered question',
          type: QuestionType.typedAnswer,
          subjectId: 'subject-a',
          topicId: 'topic-a',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );
        final unanswered = Question(
          id: 'q2',
          text: 'Never answered question',
          type: QuestionType.typedAnswer,
          subjectId: 'subject-a',
          topicId: 'topic-a',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: PracticeResultsScreen(
              totalQuestions: 2,
              correctAnswers: 1,
              onPracticeAgain: () {},
              reviewQuestions: [
                QuestionReviewData(
                  question: answered,
                  userAnswer: 'a',
                  correctAnswer: 'a',
                  isCorrect: true,
                ),
                QuestionReviewData(
                  question: unanswered,
                  correctAnswer: 'a',
                  isCorrect: false,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('1/1'), findsWidgets);
        expect(find.textContaining('1/2 (50'), findsNothing);

        await tester.tap(find.text(_l10n.reviewMistakes));
        await tester.pumpAndSettle();

        expect(find.text('Answered question'), findsOneWidget);
        expect(find.text('Never answered question'), findsNothing);
        expect(find.text(_l10n.questionNumber(1)), findsOneWidget);
        expect(find.text(_l10n.questionNumber(2)), findsNothing);
      },
    );
  });
}
