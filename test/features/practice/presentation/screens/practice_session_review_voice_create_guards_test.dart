import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/services/voice_service.dart';
import 'package:studyking/features/practice/presentation/widgets/mistake_review_widget.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/questions/services/question_variant_service.dart';
import 'package:studyking/features/practice/presentation/widgets/confidence_selector.dart';
import 'package:studyking/features/practice/services/mistake_review_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

import '../shared_test_helpers.dart';
import 'package:studyking/core/utils/study_utils.dart';

final _l10n = AppLocalizationsEn();

class _CapturingQuestionRepository extends FakeQuestionRepository {
  _CapturingQuestionRepository(super.result);

  final List<Question> created = [];

  @override
  Future<Result<void>> create(Question question) async {
    created.add(question);
    return Result.success(null);
  }
}

class _MistakeReviewServiceWithMistakes extends FakeMistakeReviewService {
  _MistakeReviewServiceWithMistakes(this._mistake);

  final MistakeEntry _mistake;

  @override
  Future<Result<List<MistakeEntry>>> getMistakesFromSession({
    required String studentId,
    required String subjectId,
    DateTime? after,
    Set<String>? questionIds,
  }) async => Result.success([_mistake]);
}

class _NoopLlmService implements LlmService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Hand-written fake whose variant lookup only completes when the test
/// resolves it, so a lookup can be left pending across a mistake redo.
class _ControllableQuestionVariantService extends QuestionVariantService {
  final Completer<Result<Question>> _completer = Completer<Result<Question>>();

  _ControllableQuestionVariantService()
      : super(
          questionRepo: FakeQuestionRepository(Result.success([])),
          llmService: _NoopLlmService(),
          modelId: 'test',
        );

  void completeWith(Result<Question> result) => _completer.complete(result);

  @override
  Future<Result<Question>> selectVariantForRetry(
    Question question, {
    String? excludeVariantId,
  }) =>
      _completer.future;
}

class _MutableClock implements Clock {
  DateTime _now;
  _MutableClock(this._now);

  @override
  DateTime now() => _now;

  void advance(Duration d) => _now = _now.add(d);
}

class _CapturedAttempt {
  final int timeSpentMs;
  final int confidence;
  const _CapturedAttempt({required this.timeSpentMs, required this.confidence});
}

class _CapturingMasteryRecorder extends FakeMasteryRecorder {
  final List<_CapturedAttempt> attempts = [];

  @override
  Future<Result<void>> recordAttempt({
    required String studentId,
    required String questionId,
    required String subjectId,
    required String topicId,
    required bool isCorrect,
    required int timeSpentMs,
    required int confidence,
    required String userAnswer,
    DateTime? timestamp,
    String? attemptId,
  }) async {
    attempts.add(
      _CapturedAttempt(timeSpentMs: timeSpentMs, confidence: confidence),
    );
    return Result.success(null);
  }
}

class _FailingMistakeReviewService extends FakeMistakeReviewService {
  int calls = 0;

  @override
  Future<Result<List<MistakeEntry>>> getMistakesFromSession({
    required String studentId,
    required String subjectId,
    DateTime? after,
    Set<String>? questionIds,
  }) async {
    calls++;
    return Result.failure('attempt box read failed');
  }
}

class _FlakyMistakeReviewService extends FakeMistakeReviewService {
  _FlakyMistakeReviewService(this._mistake);

  final MistakeEntry _mistake;
  int calls = 0;

  @override
  Future<Result<List<MistakeEntry>>> getMistakesFromSession({
    required String studentId,
    required String subjectId,
    DateTime? after,
    Set<String>? questionIds,
  }) async {
    calls++;
    if (calls == 1) return Result.failure('attempt box read failed');
    return Result.success([_mistake]);
  }
}

/// The real orchestrator writes adherence to Hive boxes that are not
/// open under test, which would stall session completion before the
/// mistake-review sheet is shown.
class _FakePlanOrchestrator extends PlanAdherenceOrchestrator {
  int recordCalls = 0;

  @override
  Future<Result<void>> recordActivity({
    required String studentId,
    required int actualMinutes,
    int actualQuestions = 0,
    String? planId,
  
  Set<AdherenceDimension>? reportedDimensions,
    }) async {
    recordCalls++;
    return Result.success(null);
  }
}

class _ControllableVoiceService extends VoiceService {
  _ControllableVoiceService() : super(platform: TargetPlatform.linux);

  final StreamController<String> _controller =
      StreamController<String>.broadcast();
  bool _listening = false;
  int stopCalls = 0;

  @override
  bool get isAvailable => true;

  @override
  bool get isListening => _listening;

  @override
  Stream<String> get transcribedText => _controller.stream;

  @override
  Future<Result<void>> startListening({String? localeName}) async {
    _listening = true;
    return Result.success(null);
  }

  @override
  Future<void> stopListening() async {
    stopCalls++;
    _listening = false;
  }

  void emit(String text) => _controller.add(text);
}

Finder _dialogSaveButton() => find.descendant(
  of: find.byType(AlertDialog),
  matching: find.widgetWithText(FilledButton, _l10n.save),
);

Future<void> _openCreateDialog(WidgetTester tester) async {
  await tester.tap(find.text('Open Session'));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip(_l10n.createQuestion));
  await tester.pumpAndSettle();
}

void main() {
  group('mistake review dismissal (#745)', () {
    testWidgets('scrim dismissal completes the session exactly once', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final sessionRepo = FakeSessionRepository();
      final q1 = question(
        id: 'q1',
        text: 'Only question',
        type: QuestionType.typedAnswer,
        markschemeText: 'a',
      );
      final mistakeService = _MistakeReviewServiceWithMistakes(
        MistakeEntry(question: q1, correctAnswer: 'a'),
      );

      await tester.pumpWidget(
        sessionApp(
          result: Result.success([q1]),
          orderedQuestionIds: const ['q1'],
          sessionRepo: sessionRepo,
          mistakeReviewService: mistakeService,
          planOrchestrator: _FakePlanOrchestrator(),
        ),
      );
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'wrong');
      await tester.pump();
      await tester.ensureVisible(find.text(_l10n.submitAnswer));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.submitAnswer));
      await tester.pumpAndSettle();
      expect(find.text(_l10n.incorrectFeedback), findsWidgets);

      await tester.ensureVisible(find.text(_l10n.next));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.next));
      await tester.pumpAndSettle();

      expect(find.byType(MistakeReviewWidget), findsOneWidget);
      expect(find.text(_l10n.reviewMistakes), findsOneWidget);

      // Dismiss by tapping the scrim above the sheet: no button
      // callback runs, so completion must come from sheet dismissal.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      // #2565: a session with mistakes finalises in place and shows the
      // results screen; it must not pop back to the caller.
      expect(find.byType(MistakeReviewWidget), findsNothing);
      expect(find.text(_l10n.practiceComplete), findsOneWidget);
      expect(find.text('Open Session'), findsNothing);
      expect(sessionRepo.sessions, hasLength(1));
    });

    // #1729: a retry-variant lookup started for the finished session
    // must not insert its variant into the mistake-redo list, even
    // though the redo list contains the same answered question.
    testWidgets(
      'variant lookup resolving after mistake redo does not modify the redo list',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final variantService = _ControllableQuestionVariantService();
        final q1 = question(
          id: 'q1',
          text: 'Only question',
          type: QuestionType.typedAnswer,
          markschemeText: 'a',
        ).copyWith(variantIds: ['v1']);
        final variant = question(
          id: 'v1',
          text: 'Retry variant',
          type: QuestionType.typedAnswer,
          markschemeText: 'a',
        );
        final mistakeService = _MistakeReviewServiceWithMistakes(
          MistakeEntry(question: q1, correctAnswer: 'a'),
        );

        await tester.pumpWidget(
          sessionApp(
            result: Result.success([q1]),
            orderedQuestionIds: const ['q1'],
            variantService: variantService,
            mistakeReviewService: mistakeService,
            planOrchestrator: _FakePlanOrchestrator(),
          ),
        );
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        // Answer wrong: the retry-variant lookup starts and stays pending.
        await tester.enterText(find.byType(TextField).first, 'wrong');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        expect(find.text(_l10n.incorrectFeedback), findsWidgets);

        // Finish the session and start the mistake redo from the sheet.
        await tester.ensureVisible(find.text(_l10n.next));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.next));
        await tester.pumpAndSettle();
        expect(find.byType(MistakeReviewWidget), findsOneWidget);

        await tester.ensureVisible(find.text(_l10n.redoIncorrectQuestions));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.redoIncorrectQuestions));
        await tester.pumpAndSettle();
        expect(find.text('Only question'), findsOneWidget);

        // The stale lookup resolves now: it must be dropped, not inserted
        // into the redo list after q1.
        variantService.completeWith(Result.success(variant));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Retry variant'), findsNothing);
        expect(find.text('Only question'), findsOneWidget);

        // Answering the redo question correctly and tapping Next must
        // complete (results), proving no variant was queued after it —
        // a stale insert would have navigated to 'Retry variant' instead.
        await tester.enterText(find.byType(TextField).first, 'a');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(_l10n.next));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.next));
        await tester.pumpAndSettle();

        expect(find.text('Retry variant'), findsNothing);
        expect(find.text(_l10n.practiceComplete), findsOneWidget);
      },
    );
  });

  group('create question answer key (#746)', () {
    testWidgets(
      'non-choice question requires a correct answer and can be answered correctly',
      (tester) async {
        final repo = _CapturingQuestionRepository(
          Result.success([
            question(
              id: 'q1',
              text: 'Existing question',
              type: QuestionType.typedAnswer,
              markschemeText: 'a',
            ),
          ]),
        );

        await tester.pumpWidget(
          sessionApp(
            result: Result.success(const []),
            orderedQuestionIds: const ['q1'],
            questionRepository: repo,
          ),
        );
        await _openCreateDialog(tester);

        expect(
          tester.widget<FilledButton>(_dialogSaveButton()).onPressed,
          isNull,
        );

        final dialogTextFields = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        );
        await tester.enterText(dialogTextFields.first, 'Capital of France?');
        await tester.pump();

        // Switch the type dropdown to a non-choice (typed answer) type.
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

        expect(
          find.byKey(const Key('createQuestionCorrectAnswer')),
          findsOneWidget,
        );
        // Still no answer key: Save stays disabled.
        expect(
          tester.widget<FilledButton>(_dialogSaveButton()).onPressed,
          isNull,
        );

        await tester.enterText(
          find.byKey(const Key('createQuestionCorrectAnswer')),
          'Paris',
        );
        await tester.pump();
        expect(
          tester.widget<FilledButton>(_dialogSaveButton()).onPressed,
          isNotNull,
        );

        await tester.tap(_dialogSaveButton());
        await tester.pumpAndSettle();

        expect(repo.created, hasLength(1));
        expect(repo.created.single.type, QuestionType.typedAnswer);
        expect(repo.created.single.markscheme?.correctAnswer, 'Paris');

        // The created question is inserted after the current one and
        // can now be answered correctly.
        await tester.ensureVisible(find.text(_l10n.skip));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.skip));
        await tester.pumpAndSettle();
        expect(find.text('Capital of France?'), findsOneWidget);

        await tester.enterText(find.byType(TextField).first, 'Paris');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        expect(find.text(_l10n.correctFeedback), findsWidgets);
      },
    );

    testWidgets('single-choice question requires a selected correct option', (
      tester,
    ) async {
      final repo = _CapturingQuestionRepository(
        Result.success([
          question(
            id: 'q1',
            text: 'Existing question',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
        ]),
      );

      await tester.pumpWidget(
        sessionApp(
          result: Result.success(const []),
          orderedQuestionIds: const ['q1'],
          questionRepository: repo,
        ),
      );
      await _openCreateDialog(tester);

      final dialogTextFields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(dialogTextFields.at(0), 'Pick Alpha');
      await tester.pump();
      await tester.enterText(dialogTextFields.at(1), 'Alpha');
      await tester.pump();
      await tester.enterText(dialogTextFields.at(2), 'Beta');
      await tester.pump();

      // Text and options are filled but no correct option is marked.
      expect(
        tester.widget<FilledButton>(_dialogSaveButton()).onPressed,
        isNull,
      );

      final firstRadio = find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byWidgetPredicate((w) => w is Radio),
          )
          .first;
      await tester.ensureVisible(firstRadio);
      await tester.tap(firstRadio);
      await tester.pump();

      expect(
        tester.widget<FilledButton>(_dialogSaveButton()).onPressed,
        isNotNull,
      );

      await tester.tap(_dialogSaveButton());
      await tester.pumpAndSettle();

      expect(repo.created, hasLength(1));
      expect(repo.created.single.options, ['Alpha', 'Beta']);
      expect(repo.created.single.markscheme?.correctAnswer, 'Alpha');
    });
  });

  group('voice capture cancellation (#748)', () {
    testWidgets(
      'advancing cancels in-flight voice capture and applies no stale transcript',
      (tester) async {
        final voiceService = _ControllableVoiceService();
        final questions = [
          question(
            id: 'q1',
            text: 'First question',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
          question(
            id: 'q2',
            text: 'Second question',
            type: QuestionType.typedAnswer,
            markschemeText: 'b',
          ),
        ];

        await tester.pumpWidget(
          sessionApp(
            result: Result.success(questions),
            orderedQuestionIds: const ['q1', 'q2'],
            voiceService: voiceService,
          ),
        );
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();
        expect(find.text('First question'), findsOneWidget);

        await tester.ensureVisible(find.byIcon(Icons.mic_none));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.mic_none));
        await tester.pump();
        expect(voiceService.isListening, isTrue);

        voiceService.emit('stale voice answer');
        await tester.pump();

        // Skip advances without submitting: capture must be cancelled.
        await tester.ensureVisible(find.text(_l10n.skip));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.skip));
        await tester.pumpAndSettle();

        expect(find.text('Second question'), findsOneWidget);
        expect(voiceService.isListening, isFalse);
        expect(voiceService.stopCalls, greaterThanOrEqualTo(1));

        // Neither late transcriptions nor the old 15 s timeout may
        // pre-fill the next question's answer.
        voiceService.emit('late stale answer');
        await tester.pump(const Duration(seconds: 16));
        await tester.pump();

        expect(find.text('stale voice answer'), findsNothing);
        expect(find.text('late stale answer'), findsNothing);
        final submit = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, _l10n.submitAnswer),
        );
        expect(submit.onPressed, isNull);
      },
    );

    testWidgets(
      'asking the tutor cancels in-flight voice capture and applies no stale transcript (#2514)',
      (tester) async {
        final voiceService = _ControllableVoiceService();
        final questions = [
          question(
            id: 'q1',
            text: 'First question',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
        ];

        await tester.pumpWidget(
          sessionApp(
            result: Result.success(questions),
            orderedQuestionIds: const ['q1'],
            voiceService: voiceService,
            onGenerateRoute: (settings) {
              if (settings.name == AppRoutes.tutor) {
                // Non-opaque so the practice session underneath stays
                // findable while the tutor route is on top.
                return PageRouteBuilder<void>(
                  opaque: false,
                  pageBuilder: (_, __, ___) => const Scaffold(
                    body: Center(child: Text('Tutor route')),
                  ),
                );
              }
              return null;
            },
          ),
        );
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();
        expect(find.text('First question'), findsOneWidget);

        await tester.ensureVisible(find.byIcon(Icons.mic_none));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.mic_none));
        await tester.pump();
        expect(voiceService.isListening, isTrue);

        voiceService.emit('stale voice answer');
        await tester.pump();

        await tester.tap(find.byTooltip(_l10n.askTutorHelp));
        await tester.pumpAndSettle();

        expect(find.text('Tutor route'), findsOneWidget);
        // Leaving for the tutor must stop the mic; the practice route stays
        // mounted underneath and would otherwise keep recording.
        expect(voiceService.isListening, isFalse);
        expect(voiceService.stopCalls, greaterThanOrEqualTo(1));

        // The old capture's 15 s timeout must not write its pending
        // transcript into the current answer.
        voiceService.emit('late stale answer');
        await tester.pump(const Duration(seconds: 16));
        await tester.pump();

        final submit = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, _l10n.submitAnswer),
        );
        expect(submit.onPressed, isNull);
      },
    );
  });

  group('voice cleanup on dispose (#2107)', () {
    testWidgets('leaving the screen during capture stops listening', (
      tester,
    ) async {
      final voiceService = _ControllableVoiceService();
      final questions = [
        question(
          id: 'q1',
          text: 'Only question',
          type: QuestionType.typedAnswer,
          markschemeText: 'a',
        ),
      ];

      await tester.pumpWidget(
        sessionApp(
          result: Result.success(questions),
          orderedQuestionIds: const ['q1'],
          voiceService: voiceService,
        ),
      );
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byIcon(Icons.mic_none));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.mic_none));
      await tester.pump();
      expect(voiceService.isListening, isTrue);
      expect(voiceService.stopCalls, 0);

      // Leave the route while the mic is still open: dispose must stop
      // the capture, not just the subscription and timeout.
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text(_l10n.exit));
      await tester.pumpAndSettle();

      expect(voiceService.isListening, isFalse);
      expect(voiceService.stopCalls, 1);
      expect(find.text('Open Session'), findsOneWidget);
    });
  });

  group('failed mistake lookup (#1001)', () {
    Future<void> answerWrongAndTapNext(WidgetTester tester) async {
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'wrong');
      await tester.pump();
      await tester.ensureVisible(find.text(_l10n.submitAnswer));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.submitAnswer));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(_l10n.next));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.next));
      await tester.pumpAndSettle();
    }

    testWidgets('failure does not silently finalise the session', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final q1 = question(
        id: 'q1',
        text: 'Only question',
        type: QuestionType.typedAnswer,
        markschemeText: 'a',
      );
      final mistakeService = _FailingMistakeReviewService();
      final orchestrator = _FakePlanOrchestrator();

      await tester.pumpWidget(
        sessionApp(
          result: Result.success([q1]),
          orderedQuestionIds: const ['q1'],
          mistakeReviewService: mistakeService,
          planOrchestrator: orchestrator,
        ),
      );
      await answerWrongAndTapNext(tester);

      // Still on the session (not popped/finalised), error surfaced.
      expect(find.text(_l10n.somethingWentWrong), findsWidgets);
      expect(find.byType(MistakeReviewWidget), findsNothing);
      expect(find.text('Open Session'), findsNothing);
      expect(mistakeService.calls, 1);
      expect(orchestrator.recordCalls, 1);
    });

    testWidgets('retry on next tap shows the review after a failure', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final q1 = question(
        id: 'q1',
        text: 'Only question',
        type: QuestionType.typedAnswer,
        markschemeText: 'a',
      );
      final mistakeService = _FlakyMistakeReviewService(
        MistakeEntry(question: q1, correctAnswer: 'a'),
      );
      final orchestrator = _FakePlanOrchestrator();

      await tester.pumpWidget(
        sessionApp(
          result: Result.success([q1]),
          orderedQuestionIds: const ['q1'],
          mistakeReviewService: mistakeService,
          planOrchestrator: orchestrator,
        ),
      );
      await answerWrongAndTapNext(tester);
      expect(find.byType(MistakeReviewWidget), findsNothing);
      expect(find.text('Open Session'), findsNothing);

      // Staying on the session lets the student retry with Next.
      await tester.ensureVisible(find.text(_l10n.next));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.next));
      await tester.pumpAndSettle();

      expect(find.byType(MistakeReviewWidget), findsOneWidget);
      expect(mistakeService.calls, 2);
      // Adherence is not double-counted on the retry.
      expect(orchestrator.recordCalls, 1);
    });
  });

  group('redo resets question start time (#1002)', () {
    Future<void> answerWrongOpenReview(
      WidgetTester tester,
      _MutableClock clock,
    ) async {
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'wrong');
      await tester.pump();
      clock.advance(const Duration(seconds: 5));
      // Confidence is picked BEFORE submitting since it feeds the
      // recorded attempt (#635); 5 on the wrong answer must not leak
      // into the redo.
      await tester.ensureVisible(find.byType(ConfidenceSelector));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(ConfidenceSelector),
          matching: find.text('5'),
        ),
      );
      await tester.pump();
      await tester.ensureVisible(find.text(_l10n.submitAnswer));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.submitAnswer));
      await tester.pumpAndSettle();
      // Time spent reading the mistake review sheet.
      clock.advance(const Duration(seconds: 60));
      await tester.ensureVisible(find.text(_l10n.next));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.next));
      await tester.pumpAndSettle();
      expect(find.byType(MistakeReviewWidget), findsOneWidget);
    }

    Future<void> answerRedoCorrectly(
      WidgetTester tester,
      _MutableClock clock,
    ) async {
      clock.advance(const Duration(seconds: 2));
      await tester.enterText(find.byType(TextField).first, 'a');
      await tester.pump();
      await tester.ensureVisible(find.text(_l10n.submitAnswer));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.submitAnswer));
      await tester.pumpAndSettle();
    }

    testWidgets('mistake redo timer starts at the redo', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final clock = _MutableClock(DateTime(2026, 1, 1, 12));
      final recorder = _CapturingMasteryRecorder();
      final q1 = question(
        id: 'q1',
        text: 'Only question',
        type: QuestionType.typedAnswer,
        markschemeText: 'a',
      );

      await tester.pumpWidget(
        sessionApp(
          result: Result.success([q1]),
          orderedQuestionIds: const ['q1'],
          mistakeReviewService: _MistakeReviewServiceWithMistakes(
            MistakeEntry(question: q1, correctAnswer: 'a'),
          ),
          masteryRecorder: recorder,
          planOrchestrator: _FakePlanOrchestrator(),
          clock: clock,
        ),
      );
      await answerWrongOpenReview(tester, clock);
      expect(
        recorder.attempts.single.timeSpentMs,
        5000,
      );
      // The student's non-default rating reaches the recorded attempt
      // instead of always recording the default 3 (#635).
      expect(recorder.attempts.single.confidence, 5);

      await tester.ensureVisible(find.text(_l10n.redoIncorrectQuestions));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.redoIncorrectQuestions));
      await tester.pumpAndSettle();
      await answerRedoCorrectly(tester, clock);

      expect(recorder.attempts, hasLength(2));
      // 2s from the redo start, not 67s including the review sheet.
      expect(recorder.attempts.last.timeSpentMs, 2000);
      expect(recorder.attempts.last.confidence, 3);
    });

    testWidgets('variant redo timer starts at the redo', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final clock = _MutableClock(DateTime(2026, 1, 1, 12));
      final recorder = _CapturingMasteryRecorder();
      final q1 = question(
        id: 'q1',
        text: 'Only question',
        type: QuestionType.typedAnswer,
        markschemeText: 'a',
      ).copyWith(variantIds: const ['v1']);

      await tester.pumpWidget(
        sessionApp(
          result: Result.success([q1]),
          orderedQuestionIds: const ['q1'],
          mistakeReviewService: _MistakeReviewServiceWithMistakes(
            MistakeEntry(question: q1, correctAnswer: 'a'),
          ),
          masteryRecorder: recorder,
          planOrchestrator: _FakePlanOrchestrator(),
          clock: clock,
        ),
      );
      await answerWrongOpenReview(tester, clock);

      await tester.ensureVisible(find.text(_l10n.tryVariant));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l10n.tryVariant));
      await tester.pumpAndSettle();
      await answerRedoCorrectly(tester, clock);

      expect(recorder.attempts, hasLength(2));
      expect(recorder.attempts.last.timeSpentMs, 2000);
      expect(recorder.attempts.last.confidence, 3);
    });
  });
}
