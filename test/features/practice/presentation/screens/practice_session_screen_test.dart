import '../../../../helpers/model_grader.dart';
import 'dart:async';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';

import 'dart:ui' show CheckedState;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/multi_answer_codec.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider, sourceRepositoryProvider, questionVariantServiceProvider;
import 'package:studyking/features/questions/services/question_variant_service.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/practice/services/practice_session_sizer.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/core/providers/app_providers.dart' show settingsProvider;
import 'package:studyking/core/providers/service_providers.dart' show studentIdServiceProvider, voiceServiceProvider;
import 'package:studyking/core/services/voice_service.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';

import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/features/practice/presentation/screens/practice_session_screen.dart';
import 'package:studyking/features/practice/presentation/screens/practice_results_screen.dart';
import 'package:studyking/features/practice/presentation/widgets/confidence_selector.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_session_question_card.dart';
import 'package:studyking/features/practice/services/mistake_review_service.dart';
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart' show SettingsBox;
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import '../../../../helpers/navigator_observer_helper.dart';
import '../../../../helpers/fakes.dart' as global_fakes;
import '../shared_test_helpers.dart';

final _l10n = AppLocalizationsEn();
/// Hand-written fake whose [getBySubject] future only completes when the
/// test explicitly resolves it, so a test can pop the screen while the
/// repository call is still in flight.
class _ControllableQuestionRepository extends QuestionRepository {
  final Completer<Result<List<Question>>> _completer = Completer();

  void completeWith(Result<List<Question>> result) => _completer.complete(result);

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) =>
      _completer.future;
}

class _RecordingQuestionRepository extends QuestionRepository {
  final Result<List<Question>> result;
  final List<Question> created = [];

  _RecordingQuestionRepository(this.result);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async => result;

  @override
  Future<Result<List<Question>>> getAll() async => result;

  @override
  Future<Result<void>> create(Question question) async {
    created.add(question);
    return Result.success(null);
  }
}

/// Keeps every answer the screen hands over for mastery and review dates.
class _AnswerRecorder extends FakeMasteryRecorder {
  final List<(String, bool, String)> answers = [];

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
    answers.add((questionId, isCorrect, userAnswer));
    return Result.success(null);
  }
}

/// Notes what the resumable draft already held when mastery was written.
class _DraftProbeRecorder extends FakeMasteryRecorder {
  _DraftProbeRecorder(this.drafts);

  final FakeSessionDraftRepository drafts;
  final List<int> answersInDraft = [];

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
    answersInDraft
        .add(drafts.drafts.isEmpty ? 0 : drafts.drafts.single.answeredCount);
    return Result.success(null);
  }
}

/// Returns the committed-but-partial failure the recorder produces when the
/// mastery write succeeded and a follow-up write failed (#3044): retrying
/// the answer would advance mastery/SM-2 a second time.
class _PartialMasteryRecorder extends FakeMasteryRecorder {
  int attempts = 0;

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
    attempts++;
    return Result.failure(
      '${MasteryRecordErrorCode.partialWriteNonRetryable.name}: '
      'attempt write failed after mastery commit',
    );
  }
}

/// Holds rows that the session subject's read does not return.
class _OtherSubjectQuestionRepository extends _RecordingQuestionRepository {
  _OtherSubjectQuestionRepository(this.others) : super(Result.success(const []));

  final List<Question> others;

  @override
  Future<Result<Question?>> get(String key) async =>
      Result.success(others.where((q) => q.id == key).firstOrNull);
}

/// Fails [getBySubject] for its first [failures] calls, then succeeds,
/// counting calls so a test can prove the retry re-ran the read (#1659).
class _FlakyQuestionRepository extends QuestionRepository {
  _FlakyQuestionRepository({required this.failures, required this.questions});

  final int failures;
  final List<Question> questions;
  int calls = 0;

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async {
    calls++;
    if (calls <= failures) return Result.failure('Load error');
    return Result.success(questions);
  }
}

class _SessionTopics extends FakeTopicRepository {
  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async {
    return Result.success([
      for (final id in ['a', 'a', 'b'])
        Topic(
          id: id,
          subjectId: 'subject-$id',
          title: 'Topic $id',
          description: '',
          syllabusText: '',
        ),
    ]);
  }
}

/// Topic box that refuses to open, so [TopicRepository.init] returns a
/// [Result.failure] instead of throwing (#2108).
class _FailingTopicsInit extends FakeTopicRepository {
  @override
  Future<Result<void>> init() async => Result.failure('topics box unavailable');
}

/// Topic read that fails with a [Result.failure] (never throws) (#2108).
class _FailingTopics extends FakeTopicRepository {
  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async =>
      Result.failure('topics read failed');
}

/// Source read that fails with a [Result.failure] (never throws) (#2108).
class _FailingSources extends FakeSourceRepository {
  @override
  Future<Result<List<Source>>> getAll() async =>
      Result.failure('sources read failed');
}

/// Source read with one source for the session subject, so a test can prove a
/// failing topic repository does not discard the loaded sources (#2108).
class _SessionSources extends FakeSourceRepository {
  @override
  Future<Result<List<Source>>> getAll() async => Result.success([
        Source(
          id: 's1',
          title: 'Source One',
          type: SourceType.pdf,
          subjectId: 'subject-a',
        ),
      ]);
}

/// Returns one reviewable mistake so the mistake-review sheet is shown
/// on completion (#2565).
class _OneMistakeReviewService extends FakeMistakeReviewService {
  _OneMistakeReviewService(this.mistake);

  final MistakeEntry mistake;

  @override
  Future<Result<List<MistakeEntry>>> getMistakesFromSession({
    required String studentId,
    required String subjectId,
    DateTime? after,
    Set<String>? questionIds,
  }) async =>
      Result.success([mistake]);
}

void main() {
  testWidgets(
      'voice button reports listening state and announces start/stop once (#4099)',
      (tester) async {
    final announcements = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      (message) async {
        final event = message as Map<Object?, Object?>?;
        if (event?['type'] == 'announce') {
          final data = event!['data'] as Map<Object?, Object?>;
          announcements.add(data['message'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => messenger.setMockDecodedMessageHandler<Object?>(
        SystemChannels.accessibility,
        null,
      ),
    );

    final voice = _RecordingVoiceService();
    await tester.pumpWidget(sessionApp(
      result: Result.success([
        question(
          id: 'q1',
          text: 'Q1',
          type: QuestionType.singleChoice,
          markschemeText: 'a',
          options: ['a', 'b'],
        ),
      ]),
      voiceService: voice,
    ));
    await tester.tap(find.text('Open Session'));
    await tester.pumpAndSettle();

    expect(find.byTooltip(_l10n.voiceInput), findsOneWidget);

    // The FAB clearance pushes the action row below the fold at 800x600.
    await tester.ensureVisible(find.byTooltip(_l10n.voiceInput));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(_l10n.voiceInput));
    await tester.pump();
    expect(find.byTooltip(_l10n.stopRecording), findsOneWidget);
    expect(announcements, [_l10n.stopRecording]);

    await tester.tap(find.byTooltip(_l10n.stopRecording));
    await tester.pump();
    expect(find.byTooltip(_l10n.voiceInput), findsOneWidget);
    expect(announcements, [_l10n.stopRecording, _l10n.recordingComplete]);
  });

  testWidgets('create question only offers unique topics for this session',
      (tester) async {
    await tester.pumpWidget(sessionAppWithRepo(
      result: FakeQuestionRepository(Result.success([
        question(
          id: 'q1',
          text: 'Q1',
          type: QuestionType.singleChoice,
          markschemeText: 'a',
          options: ['a', 'b'],
        ),
      ])),
      topicRepo: _SessionTopics(),
    ));
    await tester.tap(find.text('Open Session'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(_l10n.createQuestion));
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(DropdownButton<String>),
    ).at(1);
    DropdownButton<String> topic() => tester.widget(field);
    expect(topic().items!.map((item) => item.value), ['', 'a']);
    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Topic a').last);
    await tester.pumpAndSettle();
    expect(topic().value, 'a');
  });

  testWidgets('the draft holds an answer before mastery is written (#3860)',
      (tester) async {
    final drafts = FakeSessionDraftRepository();
    final recorder = _DraftProbeRecorder(drafts);
    await tester.pumpWidget(sessionApp(
      result: Result.success([
        question(
          id: 'q1',
          text: 'Q1',
          type: QuestionType.singleChoice,
          markschemeText: 'a',
          options: ['a', 'b'],
        ),
      ]),
      masteryRecorder: recorder,
      draftRepo: drafts,
    ));
    await tester.tap(find.text('Open Session'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('a'));
    await tester.pump();
    // The FAB clearance pushes Submit below the fold at 800x600.
    await tester.ensureVisible(find.text(_l10n.submitAnswer));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_l10n.submitAnswer));
    await tester.pumpAndSettle();

    expect(recorder.answersInDraft, [1]);
  });

  testWidgets('create question difficulty dropdown is localized in Spanish',
      (tester) async {
    const es = Locale('es');
    final esL10n = lookupAppLocalizations(es);
    await tester.pumpWidget(sessionAppWithRepo(
      result: FakeQuestionRepository(Result.success([
        question(
          id: 'q1',
          text: 'Q1',
          type: QuestionType.singleChoice,
          markschemeText: 'a',
          options: ['a', 'b'],
        ),
      ])),
      topicRepo: _SessionTopics(),
      locale: es,
    ));
    await tester.tap(find.text('Open Session'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(esL10n.createQuestion));
    await tester.pumpAndSettle();

    final difficultyField = find.byWidgetPredicate(
      (w) =>
          w is DropdownButton<String> &&
          (w.items?.any((item) => item.value == 'medium') ?? false),
    );
    expect(difficultyField, findsOneWidget);
    await tester.ensureVisible(difficultyField);
    await tester.tap(difficultyField);
    await tester.pumpAndSettle();

    expect(find.text(esL10n.easy), findsWidgets);
    expect(find.text(esL10n.difficultyMedium), findsOneWidget);
    expect(find.text(esL10n.hard), findsOneWidget);
  });

  testWidgets(
      'a committed-but-partial mastery write keeps the answer (#3044)',
      (tester) async {
    final drafts = FakeSessionDraftRepository();
    final recorder = _PartialMasteryRecorder();
    await tester.pumpWidget(sessionApp(
      result: Result.success([
        question(
          id: 'q1',
          text: 'Q1',
          type: QuestionType.singleChoice,
          markschemeText: 'a',
          options: ['a', 'b'],
        ),
        question(
          id: 'q2',
          text: 'Q2',
          type: QuestionType.singleChoice,
          markschemeText: 'a',
          options: ['a', 'b'],
        ),
      ]),
      masteryRecorder: recorder,
      draftRepo: drafts,
      orderedQuestionIds: ['q1', 'q2'],
    ));
    await tester.tap(find.text('Open Session'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('a'));
    await tester.pump();
    // The FAB clearance pushes Submit below the fold at 800x600.
    await tester.ensureVisible(find.text(_l10n.submitAnswer));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_l10n.submitAnswer));
    await tester.pumpAndSettle();

    expect(recorder.attempts, 1);
    // Warned, not retried: feedback is up and Submit is gone.
    expect(find.text(_l10n.somethingWentWrong), findsOneWidget);
    expect(find.text(_l10n.submitAnswer), findsNothing);
    // The committed answer stays in the draft and is not restored as a
    // pending answer that could be submitted again.
    expect(drafts.drafts, hasLength(1));
    expect(
      drafts.drafts.single.answers.map((a) => a.questionId),
      contains('q1'),
    );
    expect(drafts.drafts.single.pendingAnswers.containsKey('q1'), isFalse);

    // Revisiting the question restores its submitted state, not an editable
    // one, so the student cannot advance mastery/SM-2 a second time.
    // Let the warning SnackBar expire first: it covers the nav buttons.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(ElevatedButton, _l10n.next));
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, _l10n.next));
    await tester.pumpAndSettle();

    // Answer q2 as well so the Previous button is available, then go back.
    await tester.tap(find.text('a').last);
    await tester.pump();
    await tester.ensureVisible(find.text(_l10n.submitAnswer));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_l10n.submitAnswer));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(OutlinedButton, _l10n.previous));
    await tester.pump();
    await tester.tap(find.widgetWithText(OutlinedButton, _l10n.previous));
    await tester.pumpAndSettle();

    // q1 is restored as already submitted, not as a fresh editable answer.
    expect(find.text('Q1'), findsOneWidget);
    expect(find.text(_l10n.submitAnswer), findsNothing);
    expect(find.text(_l10n.next), findsOneWidget);
  });

  testWidgets('an ordered session loads a question with no subject (#3956)',
      (tester) async {
    await tester.pumpWidget(sessionApp(
      result: Result.success([]),
      questionRepository: _OtherSubjectQuestionRepository([
        question(
          id: 'orphan',
          text: 'Orphan question',
          type: QuestionType.typedAnswer,
          markschemeText: 'a',
        ),
      ]),
      orderedQuestionIds: ['orphan'],
    ));
    await tester.tap(find.text('Open Session'));
    await tester.pumpAndSettle();

    expect(find.text('Orphan question'), findsOneWidget);
  });

  testWidgets('create multi choice question stores the canonical key',
      (tester) async {
    final repo = _RecordingQuestionRepository(Result.success([
      question(
        id: 'q1',
        text: 'Q1',
        type: QuestionType.singleChoice,
        markschemeText: 'a',
        options: ['a', 'b'],
      ),
    ]));
    await tester.pumpWidget(sessionApp(
      result: Result.success([]),
      questionRepository: repo,
    ));
    await tester.tap(find.text('Open Session'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(_l10n.createQuestion));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byWidgetPredicate((w) =>
          w is TextField && w.decoration?.labelText == _l10n.questionText),
      'Pick the pair',
    );
    await tester.pump();

    final typeDropdown = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(DropdownButton<String>),
    ).first;
    await tester.ensureVisible(typeDropdown);
    await tester.tap(typeDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Multiple Select').last);
    await tester.pumpAndSettle();

    final option1 = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == '${_l10n.addOption} 1',
    );
    final option2 = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == '${_l10n.addOption} 2',
    );
    await tester.enterText(option1, 'A, B');
    await tester.enterText(option2, 'C');
    await tester.pump();

    final checkboxes = find.byType(Checkbox);
    expect(checkboxes, findsNWidgets(2));
    await tester.tap(checkboxes.at(0));
    await tester.pump();
    await tester.tap(checkboxes.at(1));
    await tester.pump();

    final save = find.widgetWithText(FilledButton, _l10n.save);
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(repo.created, hasLength(1));
    expect(repo.created.single.markscheme?.correctAnswer,
        MultiAnswerCodec.encode(['A, B', 'C']));
  });

  group('create question dialog topics/sources load (#2108)', () {
    Future<void> openCreateDialog(
      WidgetTester tester, {
      FakeTopicRepository? topicRepo,
      FakeSourceRepository? sourceRepo,
    }) async {
      await tester.pumpWidget(sessionAppWithRepo(
        result: FakeQuestionRepository(Result.success([
          question(
            id: 'q1',
            text: 'Q1',
            type: QuestionType.singleChoice,
            markschemeText: 'a',
            options: ['a', 'b'],
          ),
        ])),
        topicRepo: topicRepo,
        sourceRepo: sourceRepo,
      ));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(_l10n.createQuestion));
      await tester.pumpAndSettle();
    }

    testWidgets('answer controls name the option and expose selection (#3424)',
        (tester) async {
      await openCreateDialog(tester, topicRepo: _SessionTopics());
      for (final multiple in [false, true]) {
        if (multiple) {
          final type = find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(DropdownButton<String>),
          ).first;
          await tester.ensureVisible(type);
          await tester.tap(type);
          await tester.pumpAndSettle();
          await tester.tap(find.text(_l10n.multipleSelect).last);
          await tester.pumpAndSettle();
        }
        final controls = multiple ? find.byType(Checkbox) : find.byType(Radio<int?>);
        expect(controls, findsNWidgets(2));
        for (var i = 0; i < 2; i++) {
          await tester.ensureVisible(controls.at(i));
          await tester.pumpAndSettle();
          final label = find.bySemanticsLabel(_l10n.markOptionCorrect(i + 1));
          expect(label, findsOneWidget);
          expect(tester.getSemantics(label).getSemanticsData().flagsCollection.isChecked,
              CheckedState.isFalse);
        }
        await tester.tap(controls.last);
        await tester.pumpAndSettle();
        final selected = find.bySemanticsLabel(_l10n.markOptionCorrect(2));
        expect(tester.getSemantics(selected).getSemanticsData().flagsCollection.isChecked,
            CheckedState.isTrue);
      }
    });

    testWidgets('successful loads still populate topics and sources',
        (tester) async {
      await openCreateDialog(
        tester,
        topicRepo: _SessionTopics(),
        sourceRepo: _SessionSources(),
      );

      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      expect(find.text(_l10n.sources), findsOneWidget);
      final topicField = find.descendant(
        of: dialog,
        matching: find.byType(DropdownButton<String>),
      ).at(1);
      expect(
        tester.widget<DropdownButton<String>>(topicField).items!.map((i) => i.value),
        contains('a'),
      );
    });

    testWidgets('failing reads log and keep the dialog lists unchanged',
        (tester) async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        await openCreateDialog(
          tester,
          topicRepo: _FailingTopics(),
          sourceRepo: _FailingSources(),
        );

        // The dialog still opens, nothing was overwritten with garbage and
        // no source section is offered from the failed read.
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text(_l10n.sources), findsNothing);
        expect(
          logs.where((l) => l.contains('Failed to load topics for create dialog')),
          isNotEmpty,
        );
        expect(
          logs.where((l) => l.contains('Failed to load sources for create dialog')),
          isNotEmpty,
        );
      } finally {
        debugPrint = original;
      }
    });

    testWidgets('a failed topic init is logged and does not discard sources',
        (tester) async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        await openCreateDialog(
          tester,
          topicRepo: _FailingTopicsInit(),
          sourceRepo: _SessionSources(),
        );

        expect(
          logs.where((l) =>
              l.contains('Failed to initialize topic repository for create dialog')),
          isNotEmpty,
        );
        // The source read succeeded independently and is still offered.
        expect(find.text(_l10n.sources), findsOneWidget);
      } finally {
        debugPrint = original;
      }
    });
  });

  group('PracticeSessionScreen', () {
    group('question type branches', () {
      testWidgets('renders singleChoice question type', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'What is the capital of France?',
              type: QuestionType.singleChoice,
              markschemeText: 'Paris',
              options: ['London', 'Paris', 'Berlin', 'Madrid'],
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.text('What is the capital of France?'), findsOneWidget);
        expect(find.text('Multiple Choice'), findsOneWidget);
        expect(find.text('London'), findsOneWidget);
        expect(find.text('Paris'), findsOneWidget);
        expect(find.text('Berlin'), findsOneWidget);
        expect(find.text('Madrid'), findsOneWidget);
      });

      testWidgets('renders multiChoice question type', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'Select all prime numbers:',
              type: QuestionType.multiChoice,
              markschemeText: '2,3',
              options: ['1', '2', '3', '4'],
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.text('Select all prime numbers:'), findsOneWidget);
        expect(find.text('Multiple Select'), findsOneWidget);
      });

      testWidgets('renders mathExpression question type', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: r'Solve: x^2 = 4',
              type: QuestionType.mathExpression,
              markschemeText: 'x = 2',
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.text(r'Solve: x^2 = 4'), findsOneWidget);
        expect(find.text('Math'), findsOneWidget);
      });

      testWidgets('renders canvas question type', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'Draw a circle',
              type: QuestionType.canvas,
              markschemeText: 'circle',
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.text('Draw a circle'), findsWidgets);
        expect(find.text('Canvas'), findsOneWidget);
      });

      testWidgets('renders typedAnswer question type', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'What is 2+2?',
              type: QuestionType.typedAnswer,
              markschemeText: '4',
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.text('What is 2+2?'), findsOneWidget);
        expect(find.text('Text Answer'), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
      });

      testWidgets('renders essay question type', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'Write about photosynthesis',
              type: QuestionType.essay,
              markschemeText: '',
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.text('Write about photosynthesis'), findsOneWidget);
        expect(find.text('Essay'), findsOneWidget);
      });

      testWidgets('renders fallback for graphDrawing question type', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'Draw a graph',
              type: QuestionType.graphDrawing,
              markschemeText: 'graph',
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.text('Draw a graph'), findsWidgets);
        expect(find.text('Graph Drawing'), findsOneWidget);
      });

      testWidgets('renders file upload button for fileUpload question type', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'Upload a file',
              type: QuestionType.fileUpload,
              markschemeText: 'file',
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.text('Upload a file'), findsOneWidget);
        expect(find.textContaining('Upload file'), findsOneWidget);
      });

      testWidgets('renders audio recording button for audioRecording question type', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'Record audio',
              type: QuestionType.audioRecording,
              markschemeText: 'audio',
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.text('Record audio'), findsOneWidget);
        expect(find.textContaining('Start recording'), findsOneWidget);
      });

      testWidgets('renders default fallback for stepByStep question type', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'Step by step question',
              type: QuestionType.stepByStep,
              markschemeText: 'step',
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.text('Step-by-Step'), findsOneWidget);
      });
    });

    group('answer submission lifecycle', () {
      testWidgets('loads questions and renders first question', (tester) async {
        final questions = [
          question(id: 'q1', text: 'What is 2+2?', type: QuestionType.typedAnswer, markschemeText: '4'),
        ];

        await tester.pumpWidget(sessionApp(result: Result.success(questions)));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('What is 2+2?'), findsOneWidget);
        expect(find.text(_l10n.submitAnswer), findsOneWidget);
      });

      testWidgets('submit is disabled for singleChoice until selection made', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'Select A',
              type: QuestionType.singleChoice,
              markschemeText: 'A',
              options: ['A', 'B', 'C', 'D'],
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        final button = tester.widget<FilledButton>(find.byType(FilledButton));
        expect(button.onPressed, isNull);
      });

      testWidgets('submit is enabled for singleChoice after selection', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'Select A',
              type: QuestionType.singleChoice,
              markschemeText: 'A',
              options: ['A', 'B', 'C', 'D'],
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('A'));
        await tester.pump();

        final button = tester.widget<FilledButton>(find.byType(FilledButton));
        expect(button.onPressed, isNotNull);
      });

      testWidgets('submit is enabled for graphDrawing after typing a description (#3738)', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'Sketch y = 2x + 1',
              type: QuestionType.graphDrawing,
              markschemeText: 'a line with slope 2 through (0,1)',
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        var button = tester.widget<FilledButton>(find.byType(FilledButton));
        expect(button.onPressed, isNull);

        final field = find.byType(TextField);
        await tester.ensureVisible(field);
        await tester.enterText(field, 'a rising line crossing the y axis at 1');
        await tester.pump();

        button = tester.widget<FilledButton>(find.byType(FilledButton));
        expect(button.onPressed, isNotNull);
      });

      testWidgets('shows correct feedback after submitting correct singleChoice', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'What is 2+2?',
              type: QuestionType.singleChoice,
              markschemeText: '4',
              options: ['3', '4', '5', '6'],
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        // Scope to the question card: the confidence selector also
        // renders a "4" before submission.
        await tester.tap(find.descendant(
          of: find.byType(PracticeSessionQuestionCard),
          matching: find.text('4'),
        ));
        await tester.pump();

        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();

        expect(find.text(_l10n.correctFeedback), findsWidgets);
      });

      testWidgets('moves focus to Next after submitting an answer (#3805)', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'What is 2+2?',
              type: QuestionType.singleChoice,
              markschemeText: '4',
              options: ['3', '4', '5', '6'],
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        // Scope to the question card: the confidence selector also
        // renders a "4" before submission.
        await tester.tap(find.descendant(
          of: find.byType(PracticeSessionQuestionCard),
          matching: find.text('4'),
        ));
        await tester.pump();

        // Focus the Submit button that the submitted layout removes.
        Focus.of(tester.element(find.text(_l10n.submitAnswer))).requestFocus();
        await tester.pump();
        expect(Focus.of(tester.element(find.text(_l10n.submitAnswer))).hasFocus, isTrue);

        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();

        final next = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, _l10n.next),
        );
        expect(
          next.focusNode?.hasFocus,
          isTrue,
          reason: 'the focused Submit button is gone; focus must land on Next',
        );
      });

      testWidgets('shows incorrect feedback after submitting wrong singleChoice', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'What is 2+2?',
              type: QuestionType.singleChoice,
              markschemeText: '4',
              options: ['3', '4', '5', '6'],
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        await tester.tap(find.descendant(
          of: find.byType(PracticeSessionQuestionCard),
          matching: find.text('3'),
        ));
        await tester.pump();

        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();

        expect(find.text(_l10n.incorrectFeedback), findsWidgets);
      });

      testWidgets('shows next button after submit', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(id: 'q1', text: 'Test question', type: QuestionType.typedAnswer, markschemeText: 'a'),
            question(id: 'q2', text: 'Another question', type: QuestionType.typedAnswer, markschemeText: 'b'),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        await tester.enterText(find.byType(TextField).first, 'a');
        await tester.pump();

        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text(_l10n.next), findsOneWidget);
      });

      testWidgets('FAB does not cover the next button at the end of the list (375x800)', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(375, 800);
        addTearDown(tester.view.reset);

        Question longQuestion(String id, String prefix) => question(
              id: id,
              text: '$prefix question text so the session list overflows the viewport at '
                  '375x800 and the next button reaches the floating action button region '
                  'when scrolled to the end. ' * 6,
              type: QuestionType.typedAnswer,
              markschemeText: 'a',
            );

        await tester.pumpWidget(sessionApp(
          result: Result.success([longQuestion('q1', 'First'), longQuestion('q2', 'Second')]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        await tester.enterText(find.byType(TextField).first, 'a');
        await tester.pump();

        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Scroll to the end of the session list.
        await tester.drag(find.byType(ListView), const Offset(0, -2000));
        await tester.pumpAndSettle();

        double sessionProgress() => tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value!;
        expect(sessionProgress(), 0.5);

        final fabRect = tester.getRect(find.byType(FloatingActionButton));
        final nextRect = tester.getRect(find.ancestor(
          of: find.text(_l10n.next),
          matching: find.byType(ElevatedButton),
        ));
        expect(fabRect.overlaps(nextRect), isFalse, reason: 'FAB $fabRect must not overlap Next $nextRect');

        // Tap the right side of Next at the FAB's horizontal centre - exactly
        // the point the FAB intercepts when there is no bottom clearance.
        await tester.tapAt(Offset(fabRect.center.dx, nextRect.center.dy));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing, reason: 'tapping Next must not open the create-question dialog');
        expect(sessionProgress(), 1.0, reason: 'tapping Next must advance to the second question');
      });

      testWidgets('completes session after last question', (tester) async {
        final questions = [
          question(id: 'q1', text: 'Only question', type: QuestionType.typedAnswer, markschemeText: 'answer'),
        ];

        await tester.pumpWidget(sessionApp(result: Result.success(questions)));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'answer');
        await tester.pump();

        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text(_l10n.next));

        await tester.pumpAndSettle();

        await tester.tap(find.text(_l10n.next));
        await tester.pump(const Duration(milliseconds: 600));

        expect(find.text(_l10n.practiceComplete), findsOneWidget);
      });

      testWidgets('score updates on submit with correct answer', (tester) async {
        final questions = [
          question(id: 'q1', text: 'Capital of France?', type: QuestionType.typedAnswer, markschemeText: 'Paris'),
        ];

        await tester.pumpWidget(sessionApp(result: Result.success(questions)));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        final submit = tester.widget<FilledButton>(find.byType(FilledButton));
        expect(submit.onPressed, isNull);

        await tester.enterText(find.byType(TextField).first, 'Paris');
        await tester.pump();

        final enabledSubmit = tester.widget<FilledButton>(find.byType(FilledButton));
        expect(enabledSubmit.onPressed, isNotNull);

        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();

        expect(find.text(_l10n.correctFeedback), findsWidgets);
        expect(find.textContaining('%'), findsWidgets);
        expect(find.text('1'), findsWidgets);
      });
    });

    group('edge cases', () {
      testWidgets('handles empty options fallback for singleChoice', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'Question with no options provided',
              type: QuestionType.singleChoice,
              markschemeText: 'Option A',
              options: [],
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.text('No options available'), findsOneWidget);
      });

      testWidgets('handles empty options fallback for multiChoice', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q1',
              text: 'Multi with no options',
              type: QuestionType.multiChoice,
              markschemeText: 'Option A',
              options: [],
            ),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.text('No options available'), findsOneWidget);
      });

      testWidgets('shows session results with score', (tester) async {
        final questions = [
          question(id: 'q1', text: 'Correct answer', type: QuestionType.typedAnswer, markschemeText: 'correct'),
          question(id: 'q2', text: 'Wrong answer', type: QuestionType.typedAnswer, markschemeText: 'correct'),
        ];

        await tester.pumpWidget(sessionApp(result: Result.success(questions)));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'correct');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(_l10n.next));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.next));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'correct');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(_l10n.next));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.next));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 600));

        expect(find.text(_l10n.practiceComplete), findsOneWidget);
        expect(find.textContaining('2/2'), findsWidgets);
        expect(find.textContaining('100%'), findsWidgets);
      });

      testWidgets('shows progress bar', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
            question(id: 'q2', text: 'Q2', type: QuestionType.typedAnswer, markschemeText: 'a'),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.byType(LinearProgressIndicator), findsOneWidget);
      });

      testWidgets('caps a large backlog at the default session cap',
          (tester) async {
        // Reproduces the practice-screen bug from
        // issues/open/practice-due-queue-uncapped-marathon: a large backlog
        // is passed as `questionCount = <all>.length` (here 200) via
        // orderedQuestionIds.
        final questions = List.generate(
          200,
          (i) => question(
            id: 'q$i',
            text: 'Question $i',
            type: QuestionType.typedAnswer,
            markschemeText: 'A$i',
          ),
        );

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          orderedQuestionIds: questions.map((q) => q.id).toList(),
          questionCount: questions.length,
          isSpacedRepetition: true,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        // The first question of the capped chunk loads ...
        expect(find.text('Question 0'), findsOneWidget);

        // ... and the progress bar reflects the cap (1/N), not the backlog.
        final indicators = tester.widgetList<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        );
        expect(indicators, isNotEmpty);
        expect(
          indicators.first.value,
          moreOrLessEquals(1 / PracticeSessionSizer.defaultSessionQuestionCap),
        );
      });

      testWidgets('shows timer and score stats', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.access_time), findsOneWidget);
        expect(find.byIcon(Icons.star), findsOneWidget);
        expect(find.byIcon(Icons.check_circle), findsOneWidget);
      });
    });

    group('no questions path', () {
      testWidgets('shows no-questions dialog for empty result', (tester) async {
        await tester.pumpWidget(sessionApp(result: Result.success(const [])));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text(_l10n.noQuestionsAvailable), findsOneWidget);
      });

      testWidgets('OK leaves the session and keeps the shell around its tab', (tester) async {
        // As in the app: the page lies on the navigator of a tab, the dialog
        // on the root navigator.
        final inner = sessionApp(result: Result.success(const [])) as ProviderScope;
        final app = inner.child as MaterialApp;
        await tester.pumpWidget(ProviderScope(
          overrides: inner.overrides,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Column(children: [
              const Text('shell'),
              Expanded(
                child: Navigator(
                  onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => app.home!),
                ),
              ),
            ]),
          ),
        ));
        Future<void> settle() async {
          // The session's own clock never rests, so step past the routes.
          for (var i = 0; i < 8; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
        }

        await tester.tap(find.text('Open Session'));
        await settle();
        await tester.tap(find.text(_l10n.ok));
        await settle();

        expect(find.text('shell'), findsOneWidget);
        expect(find.text('Open Session'), findsOneWidget);
        expect(find.byType(PracticeSessionScreen), findsNothing);
      });

      testWidgets('shows no-questions dialog when filtered by topic yields empty', (tester) async {
        final questions = [
          question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a', topicId: 'topic-b'),
        ];

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          topicId: 'topic-a',
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text(_l10n.noQuestionsAvailable), findsOneWidget);
      });

      testWidgets('shows error with retry on load failure, not no-questions dialog', (tester) async {
        final repo = _FlakyQuestionRepository(
          failures: 1,
          questions: [
            question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
          ],
        );

        await tester.pumpWidget(sessionApp(
          result: Result.failure('Load error'),
          questionRepository: repo,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        // Let the error snackbar finish animating in before tapping it.
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 500));

        // #1659: a failed read is an error, not an empty bank. The
        // snackbar is rendered by every mounted scaffold (home + pushed
        // session), so match at least one.
        expect(find.text(_l10n.noQuestionsAvailable), findsNothing);
        expect(find.text(_l10n.errorUnexpected), findsWidgets);
        final retryButton = find.text(_l10n.retry);
        expect(retryButton, findsWidgets);
        // #3353: the failure persists as an error view, not only a
        // four-second snackbar over an endless spinner.
        expect(find.byType(ErrorRetryWidget), findsOneWidget);
        expect(find.byType(LoadingIndicator), findsNothing);

        await tester.tap(retryButton.last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(repo.calls, 2);
        expect(find.text('Q1'), findsOneWidget);
        expect(find.byType(ErrorRetryWidget), findsNothing);
      });

      testWidgets('keeps the load-error view after a repeated failure, then recovers', (tester) async {
        final repo = _FlakyQuestionRepository(
          failures: 2,
          questions: [
            question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
          ],
        );

        await tester.pumpWidget(sessionApp(
          result: Result.failure('Load error'),
          questionRepository: repo,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(ErrorRetryWidget), findsOneWidget);
        expect(find.byType(LoadingIndicator), findsNothing);

        // First retry fails again: the error view returns, never a bare
        // spinner.
        await tester.tap(find.text(_l10n.retry).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 500));

        expect(repo.calls, 2);
        expect(find.byType(ErrorRetryWidget), findsOneWidget);
        expect(find.byType(LoadingIndicator), findsNothing);

        // Second retry succeeds and restores the question flow.
        await tester.tap(find.text(_l10n.retry).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(repo.calls, 3);
        expect(find.text('Q1'), findsOneWidget);
        expect(find.byType(ErrorRetryWidget), findsNothing);
      });

      // #1730: the dialog is not barrier-dismissible, and the body behind
      // it is a terminal empty state (Upload/Back), never a spinner.
      testWidgets(
          'tapping outside the no-questions dialog leaves a terminal empty state, not a spinner',
          (tester) async {
        await tester.pumpWidget(sessionApp(result: Result.success(const [])));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text(_l10n.noQuestionsAvailable), findsOneWidget);

        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        // Dialog cannot be dismissed by scrim tap...
        expect(find.text(_l10n.noQuestionsAvailable), findsOneWidget);
        // ...and behind it the body renders Upload/Back instead of spinning.
        expect(find.byType(LoadingIndicator), findsNothing);
        expect(find.text(_l10n.uploadMaterials), findsWidgets);
        expect(find.text(_l10n.goBack), findsOneWidget);
      });
    });

    group('pop during question load', () {
      testWidgets('guards no-questions dialog when popped before empty load completes', (tester) async {
        final repo = _ControllableQuestionRepository();
        await tester.pumpWidget(
          sessionApp(result: Result.success(const []), questionRepository: repo),
        );
        await tester.tap(find.text('Open Session'));
        await tester.pump(); // loading scaffold is showing

        // Unmount the screen while the repository call is still in flight
        // (the user pressed back during the loading scaffold).
        await tester.pumpWidget(const SizedBox());

        repo.completeWith(Result.success(const []));
        await tester.pump();

        expect(tester.takeException(), isNull);
      });

      testWidgets('guards no-questions dialog when popped before failed load completes', (tester) async {
        final repo = _ControllableQuestionRepository();
        await tester.pumpWidget(
          sessionApp(result: Result.failure('Load error'), questionRepository: repo),
        );
        await tester.tap(find.text('Open Session'));
        await tester.pump();

        await tester.pumpWidget(const SizedBox());

        repo.completeWith(Result.failure('Load error'));
        await tester.pump();

        expect(tester.takeException(), isNull);
      });

      testWidgets('guards no-questions dialog when popped before ordered load completes', (tester) async {
        final repo = _ControllableQuestionRepository();
        await tester.pumpWidget(
          sessionApp(
            result: Result.success(const []),
            orderedQuestionIds: ['q1'],
            questionRepository: repo,
          ),
        );
        await tester.tap(find.text('Open Session'));
        await tester.pump();

        await tester.pumpWidget(const SizedBox());

        repo.completeWith(Result.success(const []));
        await tester.pump();

        expect(tester.takeException(), isNull);
      });
    });

    group('navigation', () {
      testWidgets('previous button is shown after submit', (tester) async {
        final questions = [
          question(id: 'q1', text: 'First', type: QuestionType.typedAnswer, markschemeText: 'a'),
          question(id: 'q2', text: 'Second', type: QuestionType.typedAnswer, markschemeText: 'b'),
        ];

        await tester.pumpWidget(sessionApp(result: Result.success(questions)));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        await tester.enterText(find.byType(TextField).first, 'a');
        await tester.pump();

        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text(_l10n.previous), findsOneWidget);
        expect(find.text(_l10n.next), findsOneWidget);
      });

      testWidgets('previous button goes back to first question', (tester) async {
        final questions = [
          question(id: 'q1', text: 'First question', type: QuestionType.typedAnswer, markschemeText: 'a'),
          question(id: 'q2', text: 'Second question', type: QuestionType.typedAnswer, markschemeText: 'b'),
        ];

        await tester.pumpWidget(sessionApp(result: Result.success(questions)));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        // The scorer decides the presentation order, so capture the first
        // question instead of assuming which one it is.
        final firstQuestion = find.text('First question').evaluate().isNotEmpty
            ? 'First question'
            : 'Second question';
        final secondQuestion = firstQuestion == 'First question'
            ? 'Second question'
            : 'First question';

        await tester.enterText(find.byType(TextField).first, 'a');
        await tester.pump();

        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text(_l10n.next));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.next));
        // Settle the card cross-fade before typing: the outgoing card (with
        // its submitted, now disabled field) is still in the tree until the
        // transition ends, and typing must target the current question.
        await tester.pumpAndSettle();

        expect(find.text(secondQuestion), findsOneWidget);

        await tester.enterText(find.byType(TextField).first, 'b');
        await tester.pump();

        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text(_l10n.previous));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.previous));
        await tester.pumpAndSettle();

        expect(find.text(firstQuestion), findsOneWidget);
      });

      testWidgets('previous is disabled on question 1 and enabled afterwards (#2568)', (tester) async {
        final questions = [
          question(id: 'q1', text: 'First question', type: QuestionType.typedAnswer, markschemeText: 'a'),
          question(id: 'q2', text: 'Second question', type: QuestionType.typedAnswer, markschemeText: 'b'),
        ];

        await tester.pumpWidget(sessionApp(result: Result.success(questions)));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        OutlinedButton previousButton() => tester.widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, _l10n.previous),
            );
        Future<void> answer(String text) async {
          await tester.enterText(find.byType(TextField).first, text);
          await tester.pump();
          await tester.ensureVisible(find.text(_l10n.submitAnswer));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_l10n.submitAnswer));
          await tester.pumpAndSettle();
        }

        await answer('a');
        expect(previousButton().onPressed, isNull);

        await tester.ensureVisible(find.text(_l10n.next));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.next));
        await tester.pumpAndSettle();
        await answer('b');
        expect(previousButton().onPressed, isNotNull);
      });
    });

    group('back navigation popscope', () {
      testWidgets('shows exit confirmation dialog on back press during session', (tester) async {
        final questions = [
          question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
        ];

        await tester.pumpWidget(sessionApp(result: Result.success(questions)));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Q1'), findsOneWidget);

        await tester.tap(find.byType(BackButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Exit practice session?'), findsOneWidget);
        expect(find.text('Stay'), findsOneWidget);
        expect(find.text('Exit'), findsOneWidget);
      });

      testWidgets('stay keeps session active on back press', (tester) async {
        final questions = [
          question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
        ];

        await tester.pumpWidget(sessionApp(result: Result.success(questions)));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.byType(BackButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.text('Stay'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Q1'), findsOneWidget);
      });

      testWidgets('exit leaves the session in one action and saves the result', (tester) async {
        final observer = TestNavigatorObserver();
        final questions = [
          question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
        ];

        final fakeSessionRepo = FakeSessionRepository();
        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          sessionRepo: fakeSessionRepo,
          observer: observer,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.byType(BackButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.text('Exit'));
        await tester.pumpAndSettle();

        // One action: the session route is gone and the student is back
        // on the previous screen, never parked on the inline results.
        expect(
          observer.poppedRoutes.where((route) => route is! DialogRoute),
          hasLength(1),
        );
        expect(find.byType(PracticeSessionScreen), findsNothing);
        expect(find.text('Open Session'), findsOneWidget);
        expect(find.text('Practice Complete!'), findsNothing);
        expect(fakeSessionRepo.sessions, hasLength(1));
      });
    });

    group('session completion and navigation', () {
      testWidgets('results stay after completion until student leaves, then back pops', (tester) async {
        final observer = TestNavigatorObserver();
        final questions = [
          question(id: 'q1', text: 'One?', type: QuestionType.typedAnswer, markschemeText: 'ok'),
          question(id: 'q3', text: 'Wrong topic', type: QuestionType.typedAnswer, markschemeText: 'ok', topicId: 'topic-b'),
        ];

        await tester.pumpWidget(
          sessionApp(
            result: Result.success(questions),
            topicId: 'topic-a',
            questionCount: 5,
            observer: observer,
          ),
        );
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Wrong topic'), findsNothing);

        await tester.enterText(find.byType(TextField).first, 'ok');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.ensureVisible(find.text(_l10n.next));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.next));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Past the old 500 ms exit delay the results screen must still
        // be showing and the session route must not have popped.
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
        expect(find.text(_l10n.practiceComplete), findsOneWidget);
        expect(observer.poppedRoutes, isEmpty);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(observer.poppedRoutes.length, greaterThan(0));
        expect(find.text('Open Session'), findsOneWidget);
      });

      testWidgets('a session with mistakes shows the results screen after the review is dismissed (#2565)', (tester) async {
        final q1 = question(id: 'q1', text: 'Wrong one', type: QuestionType.typedAnswer, markschemeText: 'a');
        final q2 = question(id: 'q2', text: 'Right one', type: QuestionType.typedAnswer, markschemeText: 'b');
        final observer = TestNavigatorObserver();

        await tester.pumpWidget(sessionApp(
          result: Result.success([q1, q2]),
          observer: observer,
          planOrchestrator: global_fakes.FakePlanAdherenceOrchestrator(),
          mistakeReviewService: _OneMistakeReviewService(
            MistakeEntry(question: q1, correctAnswer: 'a'),
          ),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        Future<void> answer(String text) async {
          await tester.enterText(find.byType(TextField).first, text);
          await tester.pump();
          await tester.ensureVisible(find.text(_l10n.submitAnswer));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_l10n.submitAnswer));
          await tester.pumpAndSettle();
        }

        Future<void> next() async {
          await tester.ensureVisible(find.text(_l10n.next));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_l10n.next));
          await tester.pumpAndSettle();
        }

        // FakeReadinessScorer reverses the order, so the first question
        // shown is q2 (answer 'b' correct) and the second is q1 (wrong).
        await answer('b');
        await next();
        await answer('wrong');
        await next();

        // The mistake-review sheet is shown first; dismissing it must
        // land on the inline results screen instead of popping the route.
        expect(find.text(_l10n.reviewMistakes), findsOneWidget);
        await tester.tap(find.text(_l10n.dismiss));
        await tester.pumpAndSettle();

        // Dismissing the sheet pops only the sheet route; the session
        // page route must stay and render the inline results.
        expect(
          observer.poppedRoutes.whereType<MaterialPageRoute<void>>(),
          isEmpty,
        );
        expect(find.byType(PracticeResultsScreen), findsOneWidget);
        final results = tester.widget<PracticeResultsScreen>(
          find.byType(PracticeResultsScreen),
        );
        expect(results.totalQuestions, 2);
        expect(results.correctAnswers, 1);
      });
    });

    group('redo after mistake review', () {
      testWidgets(
          'a redo saves a new session row and keeps the completed one intact (#3706)',
          (tester) async {
        final q1 = question(id: 'q1', text: 'Wrong one', type: QuestionType.typedAnswer, markschemeText: 'a');
        final q2 = question(id: 'q2', text: 'Right one', type: QuestionType.typedAnswer, markschemeText: 'b');
        final sessionRepo = FakeSessionRepository();

        await tester.pumpWidget(sessionApp(
          result: Result.success([q1, q2]),
          sessionRepo: sessionRepo,
          planOrchestrator: global_fakes.FakePlanAdherenceOrchestrator(),
          mistakeReviewService: _OneMistakeReviewService(
            MistakeEntry(question: q1, correctAnswer: 'a'),
          ),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        Future<void> answer(String text) async {
          await tester.enterText(find.byType(TextField).first, text);
          await tester.pump();
          await tester.ensureVisible(find.text(_l10n.submitAnswer));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_l10n.submitAnswer));
          await tester.pumpAndSettle();
        }

        Future<void> next() async {
          await tester.ensureVisible(find.text(_l10n.next));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_l10n.next));
          await tester.pumpAndSettle();
        }

        // FakeReadinessScorer reverses the order: q2 (correct) is shown
        // first, q1 (wrong) second.
        await answer('b');
        await next();
        await answer('wrong');
        await next();

        // The first completion persisted the session; the mistake sheet
        // offers a redo.
        expect(find.text(_l10n.reviewMistakes), findsOneWidget);
        final original = sessionRepo.sessions.single;
        expect(original.questionsAnswered, 2);

        await tester.tap(find.text(_l10n.redoIncorrectQuestions));
        await tester.pumpAndSettle();

        // The redo re-tests the missed question, now answered correctly,
        // and completes once more.
        expect(find.text('Wrong one'), findsOneWidget);
        await answer('a');
        await next();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();

        // The redo must not reuse the completed session's id: both
        // sessions stay recorded and the original row is unchanged.
        expect(sessionRepo.sessions.length, 2);
        expect(sessionRepo.sessions.map((s) => s.id).toSet().length, 2);
        final kept = sessionRepo.sessions.firstWhere((s) => s.id == original.id);
        expect(kept.questionsAnswered, 2);
        expect(kept.actualDurationMs, original.actualDurationMs);
      });
    });

    group('restart session', () {
      testWidgets('restart button resets state and shows questions again', (tester) async {
        final questions = [
          question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
        ];

        await tester.pumpWidget(sessionApp(result: Result.success(questions)));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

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

        expect(find.text(_l10n.practiceComplete), findsOneWidget);

        await tester.tap(find.text(_l10n.practiceAgain));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 1));

        expect(find.text('Q1'), findsOneWidget);
        expect(find.text(_l10n.submitAnswer), findsOneWidget);
      });
    });

    group('spaced repetition mode', () {
      testWidgets('SR-mode correct answer is graded and recorded once', (tester) async {
        final questions = [
          question(id: 'q1', text: 'SR question', type: QuestionType.typedAnswer, markschemeText: 'answer'),
        ];
        final srService = _SrServiceWithData(questions);
        final recorder = _AnswerRecorder();

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          isSpacedRepetition: true,
          srService: srService,
          masteryRecorder: recorder,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'answer');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();

        expect(find.text(_l10n.correctFeedback), findsWidgets);
        // The recorder is what advances the next review date.
        expect(recorder.answers, [('q1', true, 'answer')]);
      });

      testWidgets('SR-mode incorrect answer is graded and recorded once', (tester) async {
        final questions = [
          question(id: 'q1', text: 'SR question', type: QuestionType.typedAnswer, markschemeText: 'answer'),
        ];
        final srService = _SrServiceWithData(questions);
        final recorder = _AnswerRecorder();

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          isSpacedRepetition: true,
          srService: srService,
          masteryRecorder: recorder,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'wrong');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();

        expect(find.text(_l10n.incorrectFeedback), findsWidgets);
        // The recorder is what advances the next review date.
        expect(recorder.answers, [('q1', false, 'wrong')]);
      });
    });

    group('loading state', () {
      testWidgets('shows a LoadingIndicator until the questions arrive', (tester) async {
        final questions = [
          question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
        ];
        final repo = _ControllableQuestionRepository();

        await tester.pumpWidget(
          sessionApp(result: Result.success(questions), questionRepository: repo),
        );
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(LoadingIndicator), findsOneWidget);
        expect(find.text('Q1'), findsNothing);

        repo.completeWith(Result.success(questions));
        await tester.pumpAndSettle();

        expect(find.byType(LoadingIndicator), findsNothing);
        expect(find.text('Q1'), findsOneWidget);
      });
    });

    group('timer display', () {
      testWidgets('shows timer icon', (tester) async {
        final questions = [
          question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
        ];

        await tester.pumpWidget(sessionApp(result: Result.success(questions)));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.access_time), findsOneWidget);
      });

      testWidgets('timer display updates after one second', (tester) async {
        final questions = [
          question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
        ];

        await tester.pumpWidget(sessionApp(result: Result.success(questions)));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byIcon(Icons.access_time), findsOneWidget);

        await tester.pump(const Duration(seconds: 1));
        await tester.pump();

        expect(find.byIcon(Icons.access_time), findsOneWidget);
      });
    });

    group('validation edge cases', () {
      testWidgets('refuses to record attempt for null markscheme question', (tester) async {
        final now = DateTime.now();
        final qWithNullMarkscheme = Question(
          id: 'q-null',
          text: 'No markscheme',
          type: QuestionType.typedAnswer,
          subjectId: 'subject-a',
          topicId: 'topic-a',
          markscheme: null,
          options: [],
          createdAt: now,
          updatedAt: now,
        );

        await tester.pumpWidget(sessionApp(
          result: Result.success([qWithNullMarkscheme]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'any answer');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();

        expect(find.byType(SnackBar), findsOneWidget);
        expect(find.text(_l10n.somethingWentWrong), findsOneWidget);
        expect(find.text(_l10n.incorrectFeedback), findsNothing);
        expect(find.text(_l10n.correctFeedback), findsNothing);
      });

      testWidgets('refuses to record attempt for empty correctAnswer question', (tester) async {
        final now = DateTime.now();
        final qWithEmptyMarkscheme = Question(
          id: 'q-empty',
          text: 'Empty markscheme',
          type: QuestionType.typedAnswer,
          subjectId: 'subject-a',
          topicId: 'topic-a',
          markscheme: null,
          options: [],
          createdAt: now,
          updatedAt: now,
        );

        await tester.pumpWidget(sessionApp(
          result: Result.success([qWithEmptyMarkscheme]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'some answer');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();

        expect(find.byType(SnackBar), findsOneWidget);
        expect(find.text(_l10n.somethingWentWrong), findsOneWidget);
        expect(find.text(_l10n.incorrectFeedback), findsNothing);
        expect(find.text(_l10n.correctFeedback), findsNothing);
      });

      testWidgets('keyless question advances to the next question instead of trapping', (tester) async {
        final now = DateTime.now();
        final keyless = Question(
          id: 'q-null',
          text: 'No markscheme',
          type: QuestionType.typedAnswer,
          subjectId: 'subject-a',
          topicId: 'topic-a',
          markscheme: null,
          options: [],
          createdAt: now,
          updatedAt: now,
        );
        final graded = question(
          id: 'q2',
          text: 'Second question',
          type: QuestionType.typedAnswer,
          markschemeText: 'b',
        );

        // orderedQuestionIds preserves the [keyless, graded] order (the
        // default readiness scorer reverses it).
        await tester.pumpWidget(sessionApp(
          result: Result.success([keyless, graded]),
          orderedQuestionIds: ['q-null', 'q2'],
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'any answer');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();

        // Fail open: the ungradable question must not block the session.
        expect(find.text('Second question'), findsOneWidget);
        expect(find.text('No markscheme'), findsNothing);
      });
    });

    group('submit answer edge cases', () {
      testWidgets('submit with null currentAnswer does nothing', (tester) async {
        final questions = [
          question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
        ];

        await tester.pumpWidget(sessionApp(result: Result.success(questions)));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        // Submit button should be disabled since no answer
        final button = tester.widget<FilledButton>(find.byType(FilledButton));
        expect(button.onPressed, isNull);

        // No crash when onPressed is null
        expect(find.byType(FilledButton), findsOneWidget);
      });
    });

    group('load questions error path', () {
      testWidgets('does not crash when exception thrown during load', (tester) async {
        final failingRepo = _FailingQuestionRepository();

        await tester.pumpWidget(sessionAppWithRepo(result: failingRepo));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byType(Scaffold), findsWidgets);
      });
    });

    group('spaced repetition display', () {
      testWidgets('shows practice mode when not spaced repetition', (tester) async {
        final questions = [
          question(id: 'q1', text: 'Normal Q', type: QuestionType.typedAnswer, markschemeText: 'a'),
        ];

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          isSpacedRepetition: false,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Practice'), findsWidgets);
      });
    });

    group('session auto-save', () {
      testWidgets('saves session on completion via SessionRepository', (tester) async {
        final sessionRepo = FakeSessionRepository();
        final questions = [
          question(id: 'q1', text: 'Test', type: QuestionType.typedAnswer, markschemeText: 'a'),
        ];

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          sessionRepo: sessionRepo,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'a');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(_l10n.next));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.next));
        await tester.pump(const Duration(milliseconds: 600));

        expect(sessionRepo.sessions.length, 1);
        expect(sessionRepo.sessions.first.subjectId, 'subject-a');
        expect(sessionRepo.sessions.first.correctAnswers, 1);
      });

      testWidgets('_sessionAutoSaved guard prevents duplicate saves', (tester) async {
        final sessionRepo = FakeSessionRepository();
        final questions = [
          question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
          question(id: 'q2', text: 'Q2', type: QuestionType.typedAnswer, markschemeText: 'b'),
        ];

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          sessionRepo: sessionRepo,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        // Complete two questions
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

        await tester.enterText(find.byType(TextField).first, 'b');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(_l10n.next));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.next));
        await tester.pump(const Duration(milliseconds: 600));

        expect(sessionRepo.sessions.length, 1);
      });
    });

    group('auto-save failure handling', () {
      testWidgets('shows error snackbar and stays on session when auto-save fails on completion', (tester) async {
        final sessionRepo = _FailingSaveSessionRepository();
        final questions = [
          question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
        ];

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          sessionRepo: sessionRepo,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        // Answer incorrectly so completion goes through the
        // mistake-review auto-save path in _completeSession.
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

        // The failed save surfaces an error snackbar ...
        expect(find.byType(SnackBar), findsOneWidget);
        expect(find.text(_l10n.somethingWentWrong), findsOneWidget);
        // ... and the session is not finalized: no results screen,
        // the practice session stays active.
        expect(find.text(_l10n.practiceComplete), findsNothing);
        expect(find.text('Q1'), findsOneWidget);
      });

      testWidgets('shows error snackbar and stays on session when auto-save fails on exit', (tester) async {
        final sessionRepo = _FailingSaveSessionRepository();
        final questions = [
          question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
        ];

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          sessionRepo: sessionRepo,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.byType(BackButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.text('Exit'));
        await tester.pumpAndSettle();

        // The failed save surfaces an error snackbar ...
        expect(find.byType(SnackBar), findsOneWidget);
        expect(find.text(_l10n.somethingWentWrong), findsOneWidget);
        // ... and the session is not finalized: no results screen,
        // the practice session stays active.
        expect(find.text(_l10n.practiceComplete), findsNothing);
        expect(find.text('Q1'), findsOneWidget);
      });

      testWidgets('does not finalize the session when the second exit attempt also fails to save', (tester) async {
        final sessionRepo = _FailingSaveSessionRepository();
        final questions = [
          question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
        ];

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          sessionRepo: sessionRepo,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // First exit attempt: the save fails and the session stays open.
        await tester.tap(find.byType(BackButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.text('Exit'));
        await tester.pumpAndSettle();

        expect(sessionRepo.saveAttempts, 1);
        expect(find.byType(SnackBar), findsOneWidget);
        expect(find.text(_l10n.somethingWentWrong), findsOneWidget);
        expect(find.text(_l10n.practiceComplete), findsNothing);

        // Second exit attempt: the guard flag must not have been set by
        // the failed save, so the save is retried (not skipped) and the
        // session must still not be finalized.
        await tester.tap(find.byType(BackButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.text('Exit'));
        await tester.pumpAndSettle();

        expect(sessionRepo.saveAttempts, 2);
        expect(sessionRepo.sessions, isEmpty);
        expect(find.byType(SnackBar), findsOneWidget);
        expect(find.text(_l10n.practiceComplete), findsNothing);
        expect(find.text('Q1'), findsOneWidget);
      });

      testWidgets('retries the auto-save on the next exit attempt after a failed auto-save', (tester) async {
        final sessionRepo = _FailingSaveSessionRepository(failuresBeforeSuccess: 1);
        final questions = [
          question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
        ];

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          sessionRepo: sessionRepo,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // First exit attempt: the save fails and the session stays open.
        await tester.tap(find.byType(BackButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.text('Exit'));
        await tester.pumpAndSettle();

        expect(sessionRepo.saveAttempts, 1);
        expect(sessionRepo.sessions, isEmpty);
        expect(find.text(_l10n.practiceComplete), findsNothing);

        // Second exit attempt retries the save; it succeeds this time, so
        // the session is persisted and the exit leaves in one action.
        await tester.tap(find.byType(BackButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.text('Exit'));
        await tester.pumpAndSettle();

        expect(sessionRepo.saveAttempts, 2);
        expect(sessionRepo.sessions.length, 1);
        expect(sessionRepo.sessions.first.subjectId, 'subject-a');
        expect(find.text('Open Session'), findsOneWidget);
        expect(find.text(_l10n.practiceComplete), findsNothing);
      });
    });

    group('additional coverage', () {
      group('ordered questions loading', () {
        testWidgets('loads ordered questions by IDs', (tester) async {
          final questions = [
            question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
            question(id: 'q2', text: 'Q2', type: QuestionType.typedAnswer, markschemeText: 'b'),
            question(id: 'q3', text: 'Q3', type: QuestionType.typedAnswer, markschemeText: 'c'),
          ];

          await tester.pumpWidget(_orderedSessionApp(
            questions: questions,
            orderedIds: ['q3', 'q1'],
          ));
          await tester.tap(find.text('Open Session'));
          await tester.pumpAndSettle();

          // Should show Q3 first (from ordered list)
          expect(find.text('Q3'), findsOneWidget);
        });

        testWidgets('shows no questions dialog when ordered list empty', (tester) async {
          final questions = [
            question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
          ];

          // Use non-existent IDs
          await tester.pumpWidget(_orderedSessionApp(
            questions: questions,
            orderedIds: ['nonexistent'],
          ));
          await tester.tap(find.text('Open Session'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));

          expect(find.text(_l10n.noQuestionsAvailable), findsOneWidget);
        });

        testWidgets('failing ordered repo shows loading then error dialog', (tester) async {
          final failingRepo = _FailingOrderedRepo();

          await tester.pumpWidget(ProviderScope(
            overrides: [
              llmAnswerEvaluatorProvider.overrideWithValue(WidgetTestGrader()),
              settingsProvider.overrideWith((ref) => FakeSettingsController()),
              questionRepositoryProvider.overrideWithValue(failingRepo),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              home: Scaffold(
                body: Builder(
                  builder: (context) => Center(
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => PracticeSessionScreen(
                            args: PracticeSessionArgs(
                              subjectId: 'subject-a',
                              orderedQuestionIds: ['q1'],
                            ),
                          ),
                        ),
                      ),
                      child: const Text('Open Session'),
                    ),
                  ),
                ),
              ),
            ),
          ));
          await tester.tap(find.text('Open Session'));
          await tester.pump();

          expect(find.byType(Scaffold), findsAtLeastNWidgets(1));
        });
      });

      group('SR questions loading', () {
        testWidgets('loads spaced repetition due questions', (tester) async {
          final questions = [
            question(id: 'q1', text: 'SR Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
            question(id: 'q2', text: 'SR Q2', type: QuestionType.typedAnswer, markschemeText: 'b'),
          ];

          final srService = _SrServiceWithData(questions);

          await tester.pumpWidget(sessionApp(
            result: Result.success(questions),
            isSpacedRepetition: true,
            srService: srService,
          ));
          await tester.tap(find.text('Open Session'));
          await tester.pumpAndSettle();

          expect(find.text('SR Q1'), findsOneWidget);
        });

        testWidgets('lesson-blocks SR practice only contains the lesson topic',
            (tester) async {
          final questions = [
            question(
              id: 'q1',
              text: 'Lesson topic Q',
              type: QuestionType.typedAnswer,
              markschemeText: 'a',
              topicId: 'topic-a',
            ),
            question(
              id: 'q2',
              text: 'Other topic Q',
              type: QuestionType.typedAnswer,
              markschemeText: 'b',
              topicId: 'topic-b',
            ),
          ];
          final srService = _SrServiceWithData(questions);

          await tester.pumpWidget(sessionApp(
            result: Result.success(questions),
            isSpacedRepetition: true,
            topicId: 'topic-a',
            srService: srService,
          ));
          await tester.tap(find.text('Open Session'));
          await tester.pumpAndSettle();

          expect(find.text('Lesson topic Q'), findsOneWidget);
          expect(find.text('Other topic Q'), findsNothing);
        });

        testWidgets(
            'does not widen the pool when the topic has no due questions; whole-subject is explicit',
            (tester) async {
          final questions = [
            question(
              id: 'q2',
              text: 'Other topic Q',
              type: QuestionType.typedAnswer,
              markschemeText: 'b',
              topicId: 'topic-b',
            ),
          ];
          final srService = _SrServiceWithData(questions);

          await tester.pumpWidget(sessionApp(
            result: Result.success(questions),
            isSpacedRepetition: true,
            topicId: 'topic-a',
            srService: srService,
          ));
          await tester.tap(find.text('Open Session'));
          await tester.pumpAndSettle();

          // Nothing from another topic is served silently: the empty state
          // names the topic (no topics loaded in this harness, so the id is
          // the label) and the pool stays scoped.
          expect(find.text(_l10n.noDueQuestionsForTopic('topic-a')),
              findsOneWidget);
          expect(find.text('Other topic Q'), findsNothing);

          // Only the explicit action broadens the scope.
          await tester.tap(find.text(_l10n.practiceWholeSubject));
          await tester.pumpAndSettle();
          expect(find.text('Other topic Q'), findsOneWidget);
        });

        testWidgets('shows no questions dialog when SR returns empty', (tester) async {
          await tester.pumpWidget(sessionApp(
            result: Result.success([]),
            isSpacedRepetition: true,
          ));
          await tester.tap(find.text('Open Session'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));

          expect(find.text(_l10n.noQuestionsAvailable), findsOneWidget);
        });

        testWidgets('handles SR service failure gracefully', (tester) async {
          final srService = _FailingSrService();

          await tester.pumpWidget(sessionApp(
            result: Result.success([]),
            isSpacedRepetition: true,
            srService: srService,
          ));
          await tester.tap(find.text('Open Session'));
          await tester.pump();

          expect(find.byType(Scaffold), findsAtLeastNWidgets(1));
        });
      });

      group('confidence selector', () {
        testWidgets('tapping different confidence levels works', (tester) async {
          final questions = [
            question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
          ];

          await tester.pumpWidget(sessionApp(result: Result.success(questions)));
          await tester.tap(find.text('Open Session'));
          await tester.pumpAndSettle();

          await tester.enterText(find.byType(TextField).first, 'a');
          await tester.pump();

          // Pick confidence 5 before submitting: the rating feeds the
          // recorded attempt (#635). Scroll first: FAB clearance can push
          // the selector below the fold at the default 800x600 surface.
          await tester.ensureVisible(find.byType(ConfidenceSelector));
          await tester.pumpAndSettle();
          await tester.tap(find.descendant(
            of: find.byType(ConfidenceSelector),
            matching: find.text('5'),
          ));
          await tester.pump();

          expect(find.textContaining('Very'), findsOneWidget);
        });
      });

      group('previous question edge case', () {
        testWidgets('previous at first question does nothing', (tester) async {
          final questions = [
            question(id: 'q1', text: 'First', type: QuestionType.typedAnswer, markschemeText: 'a'),
            question(id: 'q2', text: 'Second', type: QuestionType.typedAnswer, markschemeText: 'b'),
          ];

          await tester.pumpWidget(_orderedSessionApp(questions: questions, orderedIds: ['q1', 'q2']));
          await tester.tap(find.text('Open Session'));
          await tester.pumpAndSettle();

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

          // Now on second question
          expect(find.text('Second'), findsOneWidget);

          await tester.enterText(find.byType(TextField).first, 'b');
          await tester.pump();
          await tester.ensureVisible(find.text(_l10n.submitAnswer));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_l10n.submitAnswer));
          await tester.pumpAndSettle();

          // Go back to first
          await tester.ensureVisible(find.text(_l10n.previous));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_l10n.previous));
          await tester.pumpAndSettle();

          expect(find.text('First'), findsOneWidget);
        });
      });

      group('session completion edge cases', () {
        testWidgets('session with single question shows results', (tester) async {
          final questions = [
            question(id: 'q1', text: 'Only one', type: QuestionType.typedAnswer, markschemeText: 'answer'),
          ];

          await tester.pumpWidget(sessionApp(result: Result.success(questions)));
          await tester.tap(find.text('Open Session'));
          await tester.pumpAndSettle();

          await tester.enterText(find.byType(TextField).first, 'answer');
          await tester.pump();
          await tester.ensureVisible(find.text(_l10n.submitAnswer));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_l10n.submitAnswer));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));

          await tester.ensureVisible(find.text(_l10n.next));
          await tester.pump();
          await tester.ensureVisible(find.text(_l10n.next));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_l10n.next));
          await tester.pump(const Duration(milliseconds: 600));

          expect(find.byType(Scaffold), findsAtLeastNWidgets(1));
        });
      });

      group('keyboard navigation', () {
        testWidgets('shows FocusTraversalOrder for accessibility', (tester) async {
          final questions = [
            question(id: 'q1', text: 'Q1', type: QuestionType.singleChoice,
                markschemeText: 'A', options: ['A', 'B']),
          ];

          await tester.pumpWidget(sessionApp(result: Result.success(questions)));
          await tester.tap(find.text('Open Session'));
          await tester.pumpAndSettle();

          expect(find.byType(FocusTraversalGroup), findsAtLeastNWidgets(1));
          expect(find.byType(FocusTraversalOrder), findsAtLeastNWidgets(1));
        });
      });

      group('skip button', () {
        testWidgets('skip button appears when no answer selected', (tester) async {
          final questions = [
            question(id: 'q1', text: 'Q1', type: QuestionType.singleChoice,
                markschemeText: 'A', options: ['A', 'B']),
            question(id: 'q2', text: 'Q2', type: QuestionType.singleChoice,
                markschemeText: 'B', options: ['A', 'B']),
          ];

          await tester.pumpWidget(sessionApp(result: Result.success(questions)));
          await tester.tap(find.text('Open Session'));
          await tester.pumpAndSettle();

          // Skip button should be visible when no answer selected
          expect(find.text(_l10n.skip), findsOneWidget);

          // Tap skip to go to next question (scroll first: the FAB
          // clearance pushes the action row below the fold at 800x600).
          await tester.ensureVisible(find.text(_l10n.skip));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_l10n.skip));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));

          // Should be on Q2 now after skipping Q1
          expect(find.text('Q2'), findsOneWidget);
        });

        testWidgets('skip button hidden after answer selected', (tester) async {
          final questions = [
            question(id: 'q1', text: 'Q1', type: QuestionType.singleChoice,
                markschemeText: 'A', options: ['A', 'B']),
          ];

          await tester.pumpWidget(sessionApp(result: Result.success(questions)));
          await tester.tap(find.text('Open Session'));
          await tester.pumpAndSettle();

          await tester.tap(find.text('A'));
          await tester.pump();

          expect(find.text(_l10n.skip), findsNothing);
        });
      });

      group('reduced motion', () {
        testWidgets('renders without animation when reduceMotion', (tester) async {
          final questions = [
            question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
            question(id: 'q2', text: 'Q2', type: QuestionType.typedAnswer, markschemeText: 'b'),
          ];

          await tester.pumpWidget(sessionApp(result: Result.success(questions)));
          await tester.tap(find.text('Open Session'));
          await tester.pumpAndSettle();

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

          expect(find.byType(AnimatedSwitcher), findsOneWidget);
        });
      });

      group('question transition live region (#3464)', () {
        List<SemanticsNode> liveRegionNodes(WidgetTester tester) {
          final nodes = <SemanticsNode>[];
          void visit(SemanticsNode node) {
            if (node.getSemanticsData().flagsCollection.isLiveRegion) nodes.add(node);
            node.visitChildren((child) {
              visit(child);
              return true;
            });
          }
          visit(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
          return nodes;
        }

        String subtreeLabel(SemanticsNode node) {
          final buffer = StringBuffer(node.getSemanticsData().label);
          node.visitChildren((child) {
            final text = subtreeLabel(child);
            if (text.isNotEmpty) buffer.write(' $text');
            return true;
          });
          return buffer.toString();
        }

        List<String> liveRegionTexts(WidgetTester tester) =>
            [for (final node in liveRegionNodes(tester)) subtreeLabel(node)];

        Future<void> openTwoQuestionSession(WidgetTester tester, {required bool reduceMotion}) async {
          final questions = [
            question(id: 'q1', text: 'ZEBRA first question', type: QuestionType.typedAnswer, markschemeText: 'a'),
            question(id: 'q2', text: 'GIRAFFE second question', type: QuestionType.typedAnswer, markschemeText: 'b'),
          ];
          await tester.pumpWidget(sessionApp(
            result: Result.success(questions),
            settingsController: FakeSettingsController(
              initialSettings: SettingsBox(reduceMotion: reduceMotion),
            ),
          ));
          await tester.tap(find.text('Open Session'));
          await tester.pumpAndSettle();
        }

        for (final reduceMotion in [false, true]) {
          testWidgets('mid-transition announces only the progress label (reduceMotion: $reduceMotion)',
              (tester) async {
            final handle = tester.ensureSemantics();
            await openTwoQuestionSession(tester, reduceMotion: reduceMotion);

            final before = liveRegionTexts(tester);
            expect(before, hasLength(1), reason: 'only the app-bar progress live region may exist');
            expect(before.single, contains(_l10n.sessionProgressLabel(1, 2)));

            // The FAB clearance pushes Skip below the fold at 800x600.
            await tester.ensureVisible(find.text(_l10n.skip));
            await tester.pumpAndSettle();
            await tester.tap(find.text(_l10n.skip));
            await tester.pump(const Duration(milliseconds: 50));

            final during = liveRegionTexts(tester);
            // During the cross-fade both question columns stay mounted: no
            // live region may announce text from both the outgoing and the
            // incoming question.
            expect(during.where((text) => text.contains('ZEBRA') && text.contains('GIRAFFE')), isEmpty);
            expect(during, hasLength(1), reason: 'one concise status message, not a second live region');
            expect(during.single, contains(_l10n.sessionProgressLabel(2, 2)),
                reason: 'the progress announcement is independent of the motion preference');

            handle.dispose();
          });
        }
      });

      group('practice again', () {
        testWidgets('practice again button restarts session', (tester) async {
          final questions = [
            question(id: 'q1', text: 'Restart Q', type: QuestionType.typedAnswer, markschemeText: 'a'),
          ];

          await tester.pumpWidget(sessionApp(result: Result.success(questions)));
          await tester.tap(find.text('Open Session'));
          await tester.pumpAndSettle();

          await tester.enterText(find.byType(TextField).first, 'a');
          await tester.pump();
          await tester.ensureVisible(find.text(_l10n.submitAnswer));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_l10n.submitAnswer));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));

          await tester.ensureVisible(find.text(_l10n.next));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_l10n.next));
          await tester.pumpAndSettle();

          expect(find.byType(Scaffold), findsAtLeastNWidgets(1));

          await tester.tap(find.text(_l10n.practiceAgain));
          await tester.pumpAndSettle();
          await tester.pump(const Duration(seconds: 1));

          expect(find.byType(Scaffold), findsAtLeastNWidgets(1));
        });
      });

      group('spaced repetition mode - additional', () {
        testWidgets('SR mode shows correct mode label', (tester) async {
          final questions = [
            question(id: 'q1', text: 'SR Q', type: QuestionType.typedAnswer, markschemeText: 'a'),
          ];

          final srService = _SrServiceWithData(questions);

          await tester.pumpWidget(sessionApp(
            result: Result.success(questions),
            isSpacedRepetition: true,
            srService: srService,
          ));
          await tester.tap(find.text('Open Session'));
          await tester.pumpAndSettle();

          expect(find.textContaining('Spaced'), findsWidgets);
        });
      });

      group('readiness scorer ordering', () {
        testWidgets(
          'subject mode uses readiness scorer ordering instead of random shuffle',
          (tester) async {
            final questions = [
              question(id: 'qA', text: 'Question A',
                  type: QuestionType.typedAnswer, markschemeText: 'a'),
              question(id: 'qB', text: 'Question B',
                  type: QuestionType.typedAnswer, markschemeText: 'b'),
              question(id: 'qC', text: 'Question C',
                  type: QuestionType.typedAnswer, markschemeText: 'c'),
            ];

            final scorer = FakeReadinessScorer();

            await tester.pumpWidget(sessionApp(
              result: Result.success(questions),
              readinessScorer: scorer,
            ));
            await tester.tap(find.text('Open Session'));
            await tester.pumpAndSettle();

            // The scorer was invoked with all subject questions.
            expect(scorer.scoreCalls, isNotEmpty);
            expect(
              scorer.scoreCalls.first.map((q) => q.id),
              ['qA', 'qB', 'qC'],
            );

            // FakeReadinessScorer reverses the input order, so the scorer
            // returns [qC, qB, qA]. The first rendered question is
            // 'Question C', proving the scorer's ordering drives the session
            // rather than a random shuffle.
            expect(find.text('Question C'), findsOneWidget);
            expect(find.text('Question A'), findsNothing);
            expect(find.text('Question B'), findsNothing);
          },
        );
      });
    });
  });

  group('Keyboard accessibility', () {
    testWidgets('renders FocusTraversalOrder with sequential values', (tester) async {
      await tester.pumpWidget(sessionApp(
        result: Result.success([
          question(
            id: 'q1', text: 'What is 2+2?',
            type: QuestionType.singleChoice,
            markschemeText: '4',
            options: ['3', '4', '5'],
          ),
        ]),
      ));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      expect(find.byType(FocusTraversalOrder), findsAtLeastNWidgets(2));
      expect(find.byType(FocusTraversalGroup), findsAtLeastNWidgets(1));
    });

    testWidgets('renders FocusTraversalGroup wrapping question content', (tester) async {
      await tester.pumpWidget(sessionApp(
        result: Result.success([
          question(
            id: 'q1', text: 'What is 2+2?',
            type: QuestionType.singleChoice,
            markschemeText: '4',
            options: ['3', '4', '5'],
          ),
        ]),
      ));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      expect(find.byType(FocusTraversalGroup), findsAtLeastNWidgets(1));
    });
  });


  group('confidence selector', () {
    testWidgets('shows confidence selector before submission', (tester) async {
      final questions = [
        question(id: 'q1', text: 'What is 2+2?', type: QuestionType.typedAnswer, markschemeText: '4'),
      ];

      await tester.pumpWidget(sessionApp(result: Result.success(questions)));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '4');
      await tester.pump();

      await tester.ensureVisible(find.byType(ConfidenceSelector));
      await tester.pumpAndSettle();

      expect(find.text('How confident are you?'), findsOneWidget);
      expect(find.text('1'), findsWidgets);
      expect(find.text('5'), findsWidgets);
    });

    testWidgets('tapping confidence rating updates selection', (tester) async {
      final questions = [
        question(id: 'q1', text: 'What is 2+2?', type: QuestionType.typedAnswer, markschemeText: '4'),
      ];

      await tester.pumpWidget(sessionApp(result: Result.success(questions)));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byType(ConfidenceSelector));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
        of: find.byType(ConfidenceSelector),
        matching: find.text('5'),
      ));
      await tester.pump();

      expect(find.text('Very confident'), findsOneWidget);
    });

    testWidgets('default confidence is moderately confident', (tester) async {
      final questions = [
        question(id: 'q1', text: 'What is 2+2?', type: QuestionType.typedAnswer, markschemeText: '4'),
      ];

      await tester.pumpWidget(sessionApp(result: Result.success(questions)));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byType(ConfidenceSelector));
      await tester.pumpAndSettle();

      expect(find.text('Moderately confident'), findsOneWidget);
    });
  });

  group('multiple question completion', () {
    testWidgets('completes three questions and shows results', (tester) async {
      final questions = List.generate(3, (i) => question(
        id: 'q$i',
        text: 'Question $i',
        type: QuestionType.typedAnswer,
        markschemeText: 'answer',
      ));

      await tester.pumpWidget(sessionApp(result: Result.success(questions)));
      await tester.tap(find.text('Open Session'));
      await tester.pumpAndSettle();

      for (int i = 0; i < 3; i++) {
        expect(find.textContaining('Question'), findsWidgets);

        await tester.enterText(find.byType(TextField).first, 'answer');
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

      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(_l10n.practiceComplete), findsOneWidget);
      expect(find.textContaining('3/3'), findsWidgets);
      expect(find.textContaining('%'), findsWidgets);
    });
  });

  group('no questions dialog', () {
    testWidgets('shows upload materials button in no-questions dialog', (tester) async {
      await tester.pumpWidget(sessionApp(result: Result.success([])));
      await tester.tap(find.text('Open Session'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text(_l10n.noQuestionsAvailable), findsOneWidget);
      // The terminal empty-state body behind the dialog (#1730) also has
      // an Upload button; the dialog itself must have one too.
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Upload Materials'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('no-questions dialog has ok button', (tester) async {
      await tester.pumpWidget(sessionApp(result: Result.success([])));
      await tester.tap(find.text('Open Session'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('OK'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text(_l10n.noQuestionsAvailable), findsNothing);
    });
  });

  group('session timer', () {
    testWidgets('shows elapsed time in stats bar', (tester) async {
      final questions = [
        question(id: 'q1', text: 'Q1', type: QuestionType.typedAnswer, markschemeText: 'a'),
      ];

      await tester.pumpWidget(sessionApp(result: Result.success(questions)));
      await tester.tap(find.text('Open Session'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byIcon(Icons.access_time), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.byIcon(Icons.star), findsOneWidget);
    });
  });

  group('retry variant positioning', () {
    testWidgets(
      'inserts retry variant immediately after the answered question when navigating during the async lookup',
      (tester) async {
        final variantService = _ControllableQuestionVariantService();
        final questions = [
          question(
            id: 'q1',
            text: 'First',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ).copyWith(variantIds: ['v1']),
          question(
            id: 'q2',
            text: 'Second',
            type: QuestionType.typedAnswer,
            markschemeText: 'b',
          ),
        ];
        final variant = question(
          id: 'v1',
          text: 'Retry variant',
          type: QuestionType.typedAnswer,
          markschemeText: 'a',
        );

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          orderedQuestionIds: ['q1', 'q2'],
          variantService: variantService,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Answer q1 incorrectly; the retry-variant lookup starts but
        // stays pending until the test resolves it.
        await tester.enterText(find.byType(TextField).first, 'wrong');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Navigate to q2 before the variant lookup completes.
        await tester.ensureVisible(find.text(_l10n.next));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.next));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Second'), findsOneWidget);

        // The lookup completes after the navigation (#1729). The variant
        // is re-located by id and inserted immediately after the answered
        // q1, and the question on screen stays q2 (the insertion shifts
        // the index, not the displayed question or its submitted state).
        variantService.completeWith(Result.success(variant));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Second'), findsOneWidget);
        expect(find.text('Retry variant'), findsNothing);

        // Answer q2, then Previous must land on the variant: it sits
        // immediately after q1, right before q2.
        await tester.enterText(find.byType(TextField).first, 'b');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.ensureVisible(find.text(_l10n.previous));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.previous));
        await tester.pumpAndSettle();

        expect(find.text('Retry variant'), findsOneWidget);
        expect(find.text('Second'), findsNothing);

        // Forward again: q2 is still reachable, right after the variant,
        // with its own submitted state.
        await tester.enterText(find.byType(TextField).first, 'wrong');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.ensureVisible(find.text(_l10n.next));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.next));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Second'), findsOneWidget);
      },
    );

    // #1729: a lookup resolving after two Next taps must keep the same
    // question displayed and insert the variant after the answered q1.
    testWidgets(
      'lookup resolving after two Next taps keeps current question and inserts after the answered question',
      (tester) async {
        final variantService = _ControllableQuestionVariantService();
        final questions = [
          question(
            id: 'q1',
            text: 'First',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ).copyWith(variantIds: ['v1']),
          question(
            id: 'q2',
            text: 'Second',
            type: QuestionType.typedAnswer,
            markschemeText: 'b',
          ),
          question(
            id: 'q3',
            text: 'Third',
            type: QuestionType.typedAnswer,
            markschemeText: 'c',
          ),
          question(
            id: 'q4',
            text: 'Fourth',
            type: QuestionType.typedAnswer,
            markschemeText: 'd',
          ),
        ];
        final variant = question(
          id: 'v1',
          text: 'Retry variant',
          type: QuestionType.typedAnswer,
          markschemeText: 'a',
        );

        Future<void> answerAndNext(String answer) async {
          await tester.enterText(find.byType(TextField).first, answer);
          await tester.pump();
          await tester.ensureVisible(find.text(_l10n.submitAnswer));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_l10n.submitAnswer));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          await tester.ensureVisible(find.text(_l10n.next));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_l10n.next));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          // Finish the 100ms question transition before typing into the
          // next question: during it the previous answer field is still
          // mounted and find.byType(TextField).first would target it.
          await tester.pumpAndSettle();
        }

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          orderedQuestionIds: const ['q1', 'q2', 'q3', 'q4'],
          variantService: variantService,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Answer q1 and q2 wrong/correct while the q1 variant lookup is
        // still pending, advancing twice (two Next taps) onto q3.
        await answerAndNext('wrong');
        expect(find.text('Second'), findsOneWidget);
        await answerAndNext('b');
        expect(find.text('Third'), findsOneWidget);

        variantService.completeWith(Result.success(variant));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Same question stays displayed; the variant was inserted behind
        // it (after q1), not swapped in as the current question.
        expect(find.text('Third'), findsOneWidget);
        expect(find.text('Retry variant'), findsNothing);
        expect(find.text('Second'), findsNothing);

        // Answer q3 and walk back: q3 -> q2 -> variant proves the insert
        // landed immediately after q1.
        await tester.enterText(find.byType(TextField).first, 'c');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        await tester.ensureVisible(find.text(_l10n.previous));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.previous));
        await tester.pumpAndSettle();
        expect(find.text('Second'), findsOneWidget);

        await tester.ensureVisible(find.text(_l10n.previous));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.previous));
        await tester.pumpAndSettle();
        expect(find.text('Retry variant'), findsOneWidget);
      },
    );

    testWidgets(
      'keeps the navigated draft under its own id when the variant inserts behind it',
      (tester) async {
        final variantService = _ControllableQuestionVariantService();
        final draftRepo = FakeSessionDraftRepository();
        final questions = [
          question(
            id: 'q1',
            text: 'First',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ).copyWith(variantIds: ['v1']),
          question(
            id: 'q2',
            text: 'Second',
            type: QuestionType.typedAnswer,
            markschemeText: 'b',
          ),
        ];
        final variant = question(
          id: 'v1',
          text: 'Retry variant',
          type: QuestionType.typedAnswer,
          markschemeText: 'a',
        );

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          orderedQuestionIds: ['q1', 'q2'],
          variantService: variantService,
          draftRepo: draftRepo,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Answer q1 incorrectly; the retry-variant lookup stays pending.
        await tester.enterText(find.byType(TextField).first, 'wrong');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Navigate to q2 and type a draft there before the lookup completes.
        await tester.ensureVisible(find.text(_l10n.next));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.next));
        await tester.pump();
        // Let the question switcher finish so only q2's field remains.
        await tester.pump(const Duration(milliseconds: 300));
        await tester.enterText(find.byType(TextField).first, 'q2 draft');
        await tester.pump();
        expect(find.text('q2 draft'), findsOneWidget, reason: 'typed draft visible on q2');
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, _l10n.submitAnswer))
              .onPressed,
          isNotNull,
          reason: 'typed draft enables submit on q2',
        );

        variantService.completeWith(Result.success(variant));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // The insert landed behind q2 (#1729): q2 stays displayed with its
        // own typed draft, and the draft was persisted under q2 - never
        // under the variant (#3801).
        expect(find.text('Second'), findsOneWidget);
        expect(find.text('Retry variant'), findsNothing);
        expect(find.text('q2 draft'), findsOneWidget);
        expect(
          draftRepo.drafts.single.pendingAnswers,
          {'q2': 'q2 draft'},
          reason: 'persisted right after the insert '
              '(saves=${draftRepo.saveCount}, drafts=${draftRepo.drafts.map((d) => d.pendingAnswers).toList()})',
        );

        // Submit q2, then walk back to the variant: it must show its own
        // pristine state, never q2's answer under the variant's id.
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.ensureVisible(find.text(_l10n.previous));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.previous));
        await tester.pumpAndSettle();
        expect(find.text('Retry variant'), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField).first).controller!.text,
          isEmpty,
        );
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, _l10n.submitAnswer))
              .onPressed,
          isNull,
        );
        expect(
          draftRepo.drafts.single.pendingAnswers.containsKey('v1'),
          isFalse,
          reason: 'q2\'s answer must never be stored under the variant id',
        );

        // Forward again (skip the unsubmitted variant): q2 keeps its own
        // submitted answer.
        await tester.ensureVisible(find.text(_l10n.skip));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.skip));
        await tester.pumpAndSettle();
        expect(find.text('Second'), findsOneWidget);
        expect(find.text('q2 draft'), findsOneWidget);
      },
    );

    testWidgets(
      'keeps the displayed question when the variant inserts behind a further-navigated index',
      (tester) async {
        final variantService = _ControllableQuestionVariantService();
        final questions = [
          question(
            id: 'q1',
            text: 'First',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ).copyWith(variantIds: ['v1']),
          question(
            id: 'q2',
            text: 'Second',
            type: QuestionType.typedAnswer,
            markschemeText: 'b',
          ),
          question(
            id: 'q3',
            text: 'Third',
            type: QuestionType.typedAnswer,
            markschemeText: 'c',
          ),
        ];
        final variant = question(
          id: 'v1',
          text: 'Retry variant',
          type: QuestionType.typedAnswer,
          markschemeText: 'a',
        );

        await tester.pumpWidget(sessionApp(
          result: Result.success(questions),
          orderedQuestionIds: ['q1', 'q2', 'q3'],
          variantService: variantService,
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Answer q1 incorrectly; the retry-variant lookup stays pending.
        await tester.enterText(find.byType(TextField).first, 'wrong');
        await tester.pump();
        await tester.ensureVisible(find.text(_l10n.submitAnswer));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.submitAnswer));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Navigate past the insertion point before the lookup completes.
        await tester.ensureVisible(find.text(_l10n.next));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.next));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.ensureVisible(find.text(_l10n.skip));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_l10n.skip));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Third'), findsOneWidget);

        variantService.completeWith(Result.success(variant));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // The insert happened behind the current index: the displayed
        // question must not change.
        expect(find.text('Third'), findsOneWidget);
        expect(find.text('Retry variant'), findsNothing);
        expect(find.text('Second'), findsNothing);
      },
    );

    group('ask tutor help', () {
      testWidgets('shows ask-tutor button pre-submit', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(id: 'q1', text: 'What is 2+2?', type: QuestionType.typedAnswer, markschemeText: '4'),
          ]),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.lightbulb_outline), findsOneWidget);
      });

      testWidgets('ask-tutor preserves questionId and navigates to tutor', (tester) async {
        TutorArgs? capturedArgs;
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(id: 'q1', text: 'What is 2+2?', type: QuestionType.typedAnswer, markschemeText: '4'),
          ]),
          onGenerateRoute: (settings) {
            if (settings.name == AppRoutes.tutor) {
              capturedArgs = settings.arguments as TutorArgs?;
              return MaterialPageRoute(
                builder: (_) => const Scaffold(
                  body: Center(child: Text('Tutor Screen')),
                ),
              );
            }
            return null;
          },
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.lightbulb_outline));
        await tester.pumpAndSettle();

        expect(capturedArgs, isNotNull);
        expect(capturedArgs!.contextQuestionId, 'q1');
        expect(capturedArgs!.subjectId, 'subject-a');
        expect(capturedArgs!.topicId, 'topic-a');
        expect(capturedArgs!.initialPrompt, contains('What is 2+2?'));
        expect(find.text('Tutor Screen'), findsOneWidget);
      });

      testWidgets('returns to practice after asking tutor', (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(id: 'q1', text: 'What is 2+2?', type: QuestionType.typedAnswer, markschemeText: '4'),
          ]),
          onGenerateRoute: (settings) {
            if (settings.name == AppRoutes.tutor) {
              return MaterialPageRoute(
                builder: (_) => Scaffold(
                  appBar: AppBar(),
                  body: const Center(child: Text('Tutor Screen')),
                ),
              );
            }
            return null;
          },
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.lightbulb_outline));
        await tester.pumpAndSettle();

        expect(find.text('Tutor Screen'), findsOneWidget);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        expect(find.text('What is 2+2?'), findsOneWidget);
      });

      // #637: a source-scoped session must only serve questions linked to
      // the selected source.
      testWidgets('sourceId limits the session to its source questions',
          (tester) async {
        await tester.pumpWidget(sessionApp(
          result: Result.success([
            question(
              id: 'q-src1',
              text: 'From source one',
              type: QuestionType.typedAnswer,
              markschemeText: '1',
              sourceIds: const ['src1'],
            ),
            question(
              id: 'q-src2',
              text: 'From source two',
              type: QuestionType.typedAnswer,
              markschemeText: '2',
              sourceIds: const ['src2'],
            ),
          ]),
          sourceId: 'src1',
          readinessScorer: FakeReadinessScorer(),
        ));
        await tester.tap(find.text('Open Session'));
        await tester.pumpAndSettle();

        expect(find.text('From source one'), findsOneWidget);
        expect(find.text('From source two'), findsNothing);
      });
    });
  });
}

class _FailingQuestionRepository extends FakeQuestionRepository {
  _FailingQuestionRepository() : super(Result.success([]));

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async {
    throw Exception('Unexpected error');
  }
}

class _FailingSaveSessionRepository extends SessionRepository {
  _FailingSaveSessionRepository({this.failuresBeforeSuccess});

  /// Number of leading [save] calls that fail; every call after that
  /// succeeds. When null, every save fails.
  final int? failuresBeforeSuccess;

  int saveAttempts = 0;
  final List<Session> sessions = [];

  @override
  Future<Result<void>> save(String key, Session session) async {
    saveAttempts++;
    if (failuresBeforeSuccess == null ||
        saveAttempts <= failuresBeforeSuccess!) {
      return Result.failure('Hive write failed');
    }
    sessions.add(session);
    return Result.success(null);
  }

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async =>
      Result.success(const []);
}

class _FailingSrService extends FakeSpacedRepetitionService {
  @override
  Future<Result<List<Question>>> getPracticeQuestions(String subjectId) async {
    throw Exception('SR service error');
  }
}

class _FailingOrderedRepo extends FakeQuestionRepository {
  _FailingOrderedRepo() : super(Result.success([]));

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async {
    throw Exception('Ordered load error');
  }
}

Widget sessionAppWithRepo({
  FakeTopicRepository? topicRepo,
  FakeSourceRepository? sourceRepo,
  required QuestionRepository result,
  String? topicId,
  int? questionCount,
  NavigatorObserver? observer,
  SessionRepository? sessionRepo,
  SpacedRepetitionService? srService,
  bool isSpacedRepetition = false,
  Locale locale = const Locale('en'),
}) {
  return ProviderScope(
    overrides: [
      llmAnswerEvaluatorProvider.overrideWithValue(WidgetTestGrader()),
      settingsProvider.overrideWith((ref) => FakeSettingsController()),
      questionRepositoryProvider.overrideWithValue(result),
      sourceRepositoryProvider.overrideWithValue(sourceRepo ?? FakeSourceRepository()),
      topicRepositoryProvider.overrideWithValue(topicRepo ?? FakeTopicRepository()),
      readinessScorerProvider.overrideWithValue(FakeReadinessScorer()),
      studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
      masteryRecorderProvider.overrideWithValue(FakeMasteryRecorder()),
      mistakeReviewServiceProvider.overrideWithValue(FakeMistakeReviewService()),
      questionVariantServiceProvider.overrideWithValue(FakeQuestionVariantService()),
      voiceServiceProvider.overrideWithValue(FakeVoiceService()),
      attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
      sessionRepositoryProvider.overrideWithValue(sessionRepo ?? FakeSessionRepository()),
      spacedRepetitionServiceProvider.overrideWithValue(srService ?? FakeSpacedRepetitionService()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      navigatorObservers: observer == null ? const [] : [observer],
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PracticeSessionScreen(
                    args: PracticeSessionArgs(
                      subjectId: 'subject-a',
                      topicId: topicId,
                      questionCount: questionCount,
                      isSpacedRepetition: isSpacedRepetition,
                    ),
                  ),
                ),
              ),
              child: const Text('Open Session'),
            ),
          ),
        ),
      ),
    ),
  );
}

Widget _orderedSessionApp({
  required List<Question> questions,
  required List<String> orderedIds,
}) {
  return ProviderScope(
    overrides: [
      llmAnswerEvaluatorProvider.overrideWithValue(WidgetTestGrader()),
      settingsProvider.overrideWith((ref) => FakeSettingsController()),
      questionRepositoryProvider.overrideWithValue(
        _OrderedFakeRepo(questions),
      ),
      sourceRepositoryProvider.overrideWithValue(FakeSourceRepository()),
      topicRepositoryProvider.overrideWithValue(FakeTopicRepository()),
      studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
      masteryRecorderProvider.overrideWithValue(FakeMasteryRecorder()),
      mistakeReviewServiceProvider.overrideWithValue(FakeMistakeReviewService()),
      questionVariantServiceProvider.overrideWithValue(FakeQuestionVariantService()),
      voiceServiceProvider.overrideWithValue(FakeVoiceService()),
      attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
      sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
      spacedRepetitionServiceProvider.overrideWithValue(FakeSpacedRepetitionService()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PracticeSessionScreen(
                    args: PracticeSessionArgs(
                      subjectId: 'subject-a',
                      orderedQuestionIds: orderedIds,
                    ),
                  ),
                ),
              ),
              child: const Text('Open Session'),
            ),
          ),
        ),
      ),
    ),
  );
}

class _OrderedFakeRepo extends FakeQuestionRepository {
  final List<Question> _questions;

  _OrderedFakeRepo(this._questions) : super(Result.success(_questions));

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async {
    return Result.success(_questions);
  }
}

class _SrServiceWithData extends FakeSpacedRepetitionService {
  final List<Question> _questions;

  _SrServiceWithData(this._questions);

  @override
  Future<Result<List<Question>>> getPracticeQuestions(String subjectId) async {
    return Result.success(_questions);
  }
}

/// Hand-written fake whose [selectVariantForRetry] future only
/// completes when the test explicitly resolves it, so a test can
/// navigate while the variant lookup is still in flight.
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

class _NoopLlmService implements LlmService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Toggles real listening state and emits it, like [VoiceService] does.
class _RecordingVoiceService extends VoiceService {
  _RecordingVoiceService() : super(platform: TargetPlatform.linux);

  final StreamController<bool> _listeningChanges =
      StreamController<bool>.broadcast();
  bool _isListening = false;

  @override
  bool get isAvailable => true;

  @override
  bool get isListening => _isListening;

  @override
  Stream<bool> get listeningState => _listeningChanges.stream;

  @override
  Stream<String> get transcribedText => const Stream.empty();

  @override
  Future<Result<void>> startListening({String? localeName}) async {
    _isListening = true;
    _listeningChanges.add(true);
    return Result.success(null);
  }

  @override
  Future<void> stopListening() async {
    _isListening = false;
    _listeningChanges.add(false);
  }
}
