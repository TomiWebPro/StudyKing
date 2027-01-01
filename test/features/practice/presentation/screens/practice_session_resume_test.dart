import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/practice/data/models/session_draft.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_session_stats_bar.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

import '../shared_test_helpers.dart';

final _l10n = AppLocalizationsEn();

List<Question> _questions(int count) => [
      for (var i = 0; i < count; i++)
        question(
          id: 'q${i + 1}',
          text: 'Question ${i + 1}',
          type: QuestionType.typedAnswer,
          markschemeText: 'a${i + 1}',
        ),
    ];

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

/// Delivers a lifecycle change the same way the engine does, so the
/// screen's [WidgetsBindingObserver] sees a real app pause.
Future<void> _sendLifecycle(WidgetTester tester, AppLifecycleState state) async {
  final data = const StringCodec().encodeMessage(state.toString());
  await tester.binding.defaultBinaryMessenger
      .handlePlatformMessage('flutter/lifecycle', data, (_) {});
  await tester.pump();
}

void main() {
  group('practice session checkpoint and resume (#3437, #3482)', () {
    testWidgets(
        'lifecycle pause persists one draft row with answered/correct counts and repeated saves do not duplicate it',
        (tester) async {
      final draftRepo = FakeSessionDraftRepository();
      await tester.pumpWidget(sessionApp(
        result: Result.success(_questions(2)),
        orderedQuestionIds: const ['q1', 'q2'],
        draftRepo: draftRepo,
      ));
      await _openSession(tester);

      await _answerTyped(tester, 'a1');
      await _sendLifecycle(tester, AppLifecycleState.paused);

      expect(draftRepo.drafts, hasLength(1));
      expect(draftRepo.drafts.single.answeredCount, 1);
      expect(draftRepo.drafts.single.correctCount, 1);
      final firstId = draftRepo.drafts.single.id;

      // Coming back re-enables frames; a second answer must update the same
      // row instead of adding another one.
      await _sendLifecycle(tester, AppLifecycleState.resumed);
      await _tapNext(tester);
      await _answerTyped(tester, 'wrong');
      await _sendLifecycle(tester, AppLifecycleState.paused);

      // Same study period: one row, updated counts, same id.
      expect(draftRepo.drafts, hasLength(1));
      expect(draftRepo.drafts.single.id, firstId);
      expect(draftRepo.drafts.single.answeredCount, 2);
      expect(draftRepo.drafts.single.correctCount, 1);
    });

    testWidgets(
        'resume restores the answered set and index, and the final session records only answered questions once',
        (tester) async {
      final sessionRepo = FakeSessionRepository();
      final draftRepo = FakeSessionDraftRepository();
      draftRepo.drafts.add(SessionDraft(
        id: 'practice_seed',
        studentId: 'test-student-id',
        subjectId: 'subject-a',
        kind: SessionDraftKind.practice,
        startedAt: DateTime.now().subtract(const Duration(minutes: 5)),
        updatedAt: DateTime.now(),
        currentIndex: 5,
        questionIds: [for (var i = 1; i <= 10; i++) 'q$i'],
        answers: [
          for (var i = 1; i <= 5; i++)
            SessionDraftAnswer(
              questionId: 'q$i',
              isCorrect: i.isOdd,
              userAnswer: 'a$i',
              timeSpentMs: 1000,
            ),
        ],
      ));

      await tester.pumpWidget(sessionApp(
        result: Result.success(_questions(10)),
        sessionRepo: sessionRepo,
        draftRepo: draftRepo,
      ));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      expect(find.text(_l10n.resumeSessionTitle), findsOneWidget);
      expect(find.text(_l10n.resumeSessionBody(5, 10)), findsOneWidget);
      await tester.tap(find.text(_l10n.resume));
      await tester.pumpAndSettle();

      // Back at the sixth question with the earlier answers restored.
      expect(find.text('Question 6'), findsOneWidget);
      expect(find.text('Question 1'), findsNothing);

      // Leaving the session finalizes it with the restored counts only.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.exit));
      await tester.pumpAndSettle();

      expect(sessionRepo.sessions, hasLength(1));
      final saved = sessionRepo.sessions.single;
      expect(saved.id, 'practice_seed');
      expect(saved.questionsAnswered, 5);
      expect(saved.correctAnswers, 3);
      // The draft is gone once the final row replaced it.
      expect(draftRepo.drafts, isEmpty);
    });

    testWidgets(
        'end to end: answer 5 of 10, pause, relaunch, resume at question 6 and record 5 answers once',
        (tester) async {
      final sessionRepo = FakeSessionRepository();
      final draftRepo = FakeSessionDraftRepository();

      await tester.pumpWidget(sessionApp(
        result: Result.success(_questions(10)),
        orderedQuestionIds: [for (var i = 1; i <= 10; i++) 'q$i'],
        sessionRepo: sessionRepo,
        draftRepo: draftRepo,
      ));
      await _openSession(tester);

      for (var i = 1; i <= 5; i++) {
        await _answerTyped(tester, 'a$i');
        await _tapNext(tester);
      }
      await _sendLifecycle(tester, AppLifecycleState.paused);
      expect(draftRepo.drafts, hasLength(1));
      expect(draftRepo.drafts.single.answeredCount, 5);
      expect(draftRepo.drafts.single.currentIndex, 5);
      await _sendLifecycle(tester, AppLifecycleState.resumed);

      // Process death: the widget tree is gone; a fresh launch reads the
      // persisted draft.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(sessionApp(
        result: Result.success(_questions(10)),
        orderedQuestionIds: [for (var i = 1; i <= 10; i++) 'q$i'],
        sessionRepo: sessionRepo,
        draftRepo: draftRepo,
      ));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.resume));
      await tester.pumpAndSettle();

      expect(find.text('Question 6'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.exit));
      await tester.pumpAndSettle();

      expect(sessionRepo.sessions, hasLength(1));
      expect(sessionRepo.sessions.single.questionsAnswered, 5);
      expect(sessionRepo.sessions.single.correctAnswers, 5);
      expect(draftRepo.drafts, isEmpty);
    });

    testWidgets('discarding the draft deletes it and starts the session fresh',
        (tester) async {
      final draftRepo = FakeSessionDraftRepository();
      draftRepo.drafts.add(SessionDraft(
        id: 'practice_seed',
        studentId: 'test-student-id',
        subjectId: 'subject-a',
        kind: SessionDraftKind.practice,
        startedAt: DateTime.now().subtract(const Duration(minutes: 5)),
        updatedAt: DateTime.now(),
        currentIndex: 2,
        questionIds: const ['q1', 'q2', 'q3'],
        answers: const [
          SessionDraftAnswer(
            questionId: 'q1',
            isCorrect: true,
            timeSpentMs: 1000,
          ),
        ],
      ));

      await tester.pumpWidget(sessionApp(
        result: Result.success(_questions(3)),
        orderedQuestionIds: const ['q1', 'q2', 'q3'],
        draftRepo: draftRepo,
      ));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      await tester.tap(find.text(_l10n.discard));
      await tester.pumpAndSettle();

      expect(draftRepo.drafts, isEmpty);
      expect(find.text('Question 1'), findsOneWidget);
    });

    testWidgets('a draft whose session is already saved is dropped silently',
        (tester) async {
      final sessionRepo = FakeSessionRepository()
        ..sessions.add(_completedSession('practice_seed'));
      final draftRepo = FakeSessionDraftRepository();
      draftRepo.drafts.add(SessionDraft(
        id: 'practice_seed',
        studentId: 'test-student-id',
        subjectId: 'subject-a',
        kind: SessionDraftKind.practice,
        startedAt: DateTime.now(),
        updatedAt: DateTime.now(),
        currentIndex: 1,
        questionIds: const ['q1'],
        answers: const [
          SessionDraftAnswer(
            questionId: 'q1',
            isCorrect: true,
            timeSpentMs: 1000,
          ),
        ],
      ));

      await tester.pumpWidget(sessionApp(
        result: Result.success(_questions(1)),
        sessionRepo: sessionRepo,
        draftRepo: draftRepo,
      ));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      expect(find.text(_l10n.resumeSessionTitle), findsNothing);
      expect(draftRepo.drafts, isEmpty);
    });

    testWidgets(
        'resume keeps answered questions that are no longer in the new selection (#3710)',
        (tester) async {
      final sessionRepo = FakeSessionRepository();
      final draftRepo = FakeSessionDraftRepository();
      final all = _questions(8);
      draftRepo.drafts.add(SessionDraft(
        id: 'practice_seed',
        studentId: 'test-student-id',
        subjectId: 'subject-a',
        kind: SessionDraftKind.practice,
        startedAt: DateTime.now().subtract(const Duration(minutes: 5)),
        updatedAt: DateTime.now(),
        currentIndex: 5,
        questionIds: [for (var i = 1; i <= 5; i++) 'q$i'],
        answers: [
          for (var i = 1; i <= 5; i++)
            SessionDraftAnswer(
              questionId: 'q$i',
              isCorrect: i.isOdd,
              userAnswer: 'a$i',
              timeSpentMs: 1000,
            ),
        ],
      ));

      // The relaunch serves only the remaining questions (spaced repetition
      // excludes answered items through their future nextReview), while the
      // questions box still holds the answered ones.
      final selection = Result.success(all.sublist(5));
      await tester.pumpWidget(sessionApp(
        result: selection,
        orderedQuestionIds: const ['q6', 'q7', 'q8'],
        questionRepository: FakeQuestionRepository(selection, byIdExtra: all),
        sessionRepo: sessionRepo,
        draftRepo: draftRepo,
      ));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      expect(find.text(_l10n.resumeSessionTitle), findsOneWidget);
      await tester.tap(find.text(_l10n.resume));
      await tester.pumpAndSettle();

      // All five restored answers are counted even though none of their
      // questions is part of the new selection.
      expect(
        tester
            .widget<PracticeSessionStatsBar>(
                find.byType(PracticeSessionStatsBar))
            .answeredCount,
        5,
      );
      expect(find.text('Question 6'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.exit));
      await tester.pumpAndSettle();

      expect(sessionRepo.sessions, hasLength(1));
      expect(sessionRepo.sessions.single.questionsAnswered, 5);
      expect(sessionRepo.sessions.single.correctAnswers, 3);
      expect(draftRepo.drafts, isEmpty);
    });

    testWidgets('lifecycle pause snapshots the typed but unsubmitted answer',
        (tester) async {
      final draftRepo = FakeSessionDraftRepository();
      await tester.pumpWidget(sessionApp(
        result: Result.success(_questions(2)),
        orderedQuestionIds: const ['q1', 'q2'],
        draftRepo: draftRepo,
      ));
      await _openSession(tester);

      await tester.enterText(find.byType(TextField).first, 'half typed');
      await tester.pump();
      await _sendLifecycle(tester, AppLifecycleState.paused);

      expect(draftRepo.drafts, hasLength(1));
      expect(draftRepo.drafts.single.pendingAnswers['q1'], 'half typed');
    });
  });
}

Session _completedSession(String id) => Session(
      id: id,
      studentId: 'test-student-id',
      subjectId: 'subject-a',
      type: SessionType.practice,
      startTime: DateTime.now().subtract(const Duration(minutes: 5)),
      endTime: DateTime.now(),
      actualDurationMs: 300000,
      questionsAnswered: 1,
      correctAnswers: 1,
      completed: true,
    );
