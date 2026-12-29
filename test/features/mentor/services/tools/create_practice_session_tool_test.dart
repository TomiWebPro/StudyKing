import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/features/mentor/services/tools/create_practice_session_tool.dart';
import 'test_helpers.dart';

Question _q(String id, String subjectId, String topicId, int difficulty) {
  final now = DateTime.now();
  return Question(
    id: id,
    text: 'Q $id',
    type: QuestionType.singleChoice,
    subjectId: subjectId,
    topicId: topicId,
    difficulty: difficulty,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('CreatePracticeSessionTool', () {
    late FakeStudentIdService studentIdService;
    late FakeQuestionRepository questionRepo;
    late FakeMasteryGraphService mastery;
    late FakeReadinessScorer scorer;
    late FakeExamSessionService examSession;

    setUp(() {
      studentIdService = FakeStudentIdService('student-1');
      questionRepo = FakeQuestionRepository();
      mastery = FakeMasteryGraphService();
      scorer = FakeReadinessScorer();
      examSession = FakeExamSessionService();
    });

    test('spaced_repetition mode returns due question ids', () async {
      final due = [_q('q1', 's1', 't1', 1), _q('q2', 's1', 't1', 2)];
      final sr = FakeSpacedRepetitionService(due);
      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: sr,
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({
        'mode': 'spaced_repetition',
        'subjectId': 's1',
      });

      expect(result['success'], isTrue);
      expect(result['mode'], equals('spaced_repetition'));
      expect(result['questionCount'], equals(2));
      expect(result['questionIds'], equals(['q1', 'q2']));
      expect(result['topicsCovered'], equals(['t1']));
    });

    test('spaced_repetition mode requires subjectId', () async {
      final sr = FakeSpacedRepetitionService(const []);
      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: sr,
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'mode': 'spaced_repetition'});
      expect(result['success'], isFalse);
      expect(result['error'], contains('subjectId is required'));
    });

    test('parses a stringified questionCount without throwing',
        () async {
      final due = [
        _q('q1', 's1', 't1', 1),
        _q('q2', 's1', 't1', 2),
        _q('q3', 's1', 't1', 3),
      ];
      final sr = FakeSpacedRepetitionService(due);
      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: sr,
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      // The LLM emitted "2" as a string; the parsed value
      // must cap the session at 2 questions.
      final result = await tool.execute({
        'mode': 'spaced_repetition',
        'subjectId': 's1',
        'questionCount': '2',
      });

      expect(result['success'], isTrue);
      expect(result['questionCount'], equals(2));
      expect(result['questionIds'], equals(['q1', 'q2']));
    });

    test('parses stringified exam arguments without throwing',
        () async {
      questionRepo.setQuestions([
        _q('q1', 's1', 't1', 1),
        _q('q2', 's1', 't1', 2),
        _q('q3', 's1', 't1', 3),
      ]);
      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: FakeSpacedRepetitionService(const []),
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({
        'mode': 'exam',
        'subjectId': 's1',
        'questionCount': '3',
        'durationMinutes': '30',
        'easyCount': '1',
        'mediumCount': '1',
        'hardCount': '1',
      });

      expect(result['success'], isTrue);
      expect(result['questionCount'], equals(3));
      expect(result['durationMinutes'], equals(30));
      final breakdown = result['difficultyBreakdown'] as Map;
      expect(breakdown['easy'], equals(1));
      expect(breakdown['medium'], equals(1));
      expect(breakdown['hard'], equals(1));
    });

    test('weak_areas mode targets weak topics in the subject', () async {
      final weak = [
        MasteryState.initial(studentId: 'student-1', topicId: 't1', subjectId: 's1')
            .copyWith(accuracy: 0.3, readinessScore: 0.2),
      ];
      mastery.weakTopics = weak;
      questionRepo.setQuestions([
        _q('q1', 's1', 't1', 1),
        _q('q2', 's1', 't2', 1),
      ]);

      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: FakeSpacedRepetitionService(const []),
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({
        'mode': 'weak_areas',
        'subjectId': 's1',
      });

      expect(result['success'], isTrue);
      expect(result['questionIds'], equals(['q1']));
    });

    test('at_risk mode matches at-risk question ids to the bank', () async {
      final atRisk = [
        QuestionMasteryState.initial(
          studentId: 'student-1',
          questionId: 'qA',
          now: DateTime.now(),
        ),
      ];
      mastery.atRisk = atRisk;
      questionRepo.setQuestions([_q('qA', 's1', 't1', 3)]);

      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: FakeSpacedRepetitionService(const []),
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'mode': 'at_risk'});
      expect(result['success'], isTrue);
      expect(result['questionIds'], equals(['qA']));
    });

    test('at_risk mode scopes to subjectId when provided — no cross-syllabus bleed',
        () async {
      // Two subjects each have an at-risk question in the mastery graph.
      final atRisk = [
        QuestionMasteryState.initial(
          studentId: 'student-1',
          questionId: 'qMath',
          now: DateTime.now(),
        ),
        QuestionMasteryState.initial(
          studentId: 'student-1',
          questionId: 'qHist',
          now: DateTime.now(),
        ),
      ];
      mastery.atRisk = atRisk;
      questionRepo.setQuestions([
        _q('qMath', 'math', 'algebra', 3),
        _q('qHist', 'history', 'rome', 3),
      ]);

      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: FakeSpacedRepetitionService(const []),
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({
        'mode': 'at_risk',
        'subjectId': 'math',
      });
      expect(result['success'], isTrue);
      expect(result['mode'], equals('at_risk'));
      // Only the math question is returned; the history question is excluded
      // even though it is also at-risk, preserving multi-syllabus isolation.
      expect(result['questionIds'], equals(['qMath']));
      expect(result['topicsCovered'], equals(['algebra']));
    });

    test(
        'at_risk mode without subjectId returns at-risk questions across all subjects',
        () async {
      final atRisk = [
        QuestionMasteryState.initial(
          studentId: 'student-1',
          questionId: 'qMath',
          now: DateTime.now(),
        ),
        QuestionMasteryState.initial(
          studentId: 'student-1',
          questionId: 'qHist',
          now: DateTime.now(),
        ),
      ];
      mastery.atRisk = atRisk;
      questionRepo.setQuestions([
        _q('qMath', 'math', 'algebra', 3),
        _q('qHist', 'history', 'rome', 3),
      ]);

      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: FakeSpacedRepetitionService(const []),
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'mode': 'at_risk'});
      expect(result['success'], isTrue);
      // Backward-compatible: without subjectId, all at-risk questions match.
      expect(result['questionIds'], unorderedEquals(['qMath', 'qHist']));
    });

    test('at_risk with empty subjectId behaves like omitted (#1044)',
        () async {
      final atRisk = [
        QuestionMasteryState.initial(
          studentId: 'student-1',
          questionId: 'qMath',
          now: DateTime.now(),
        ),
        QuestionMasteryState.initial(
          studentId: 'student-1',
          questionId: 'qHist',
          now: DateTime.now(),
        ),
      ];
      mastery.atRisk = atRisk;
      questionRepo.setQuestions([
        _q('qMath', 'math', 'algebra', 3),
        _q('qHist', 'history', 'rome', 3),
      ]);
      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: FakeSpacedRepetitionService(const []),
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      for (final value in ['', '   ']) {
        final result = await tool.execute({
          'mode': 'at_risk',
          'subjectId': value,
        });
        expect(result['success'], isTrue, reason: 'subjectId="$value"');
        expect(result['questionIds'],
            unorderedEquals(['qMath', 'qHist']),
            reason: 'subjectId="$value" must not filter to a literal empty subject');
      }

      // A real (padded) subjectId still scopes.
      final scoped = await tool.execute({
        'mode': 'at_risk',
        'subjectId': ' MATH ',
      });
      expect(scoped['questionIds'], equals(['qMath']));
    });

    test('topic_focus mode filters by topic and subject', () async {
      questionRepo.setQuestions([
        _q('q1', 's1', 't1', 1),
        _q('q2', 's1', 't2', 1),
      ]);
      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: FakeSpacedRepetitionService(const []),
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({
        'mode': 'topic_focus',
        'subjectId': 's1',
        'topicId': 't1',
      });
      expect(result['success'], isTrue);
      expect(result['questionIds'], equals(['q1']));
    });

    test('exam mode returns a difficulty breakdown', () async {
      questionRepo.setQuestions([
        _q('q1', 's1', 't1', 1),
        _q('q2', 's1', 't1', 2),
        _q('q3', 's1', 't1', 3),
      ]);
      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: FakeSpacedRepetitionService(const []),
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({
        'mode': 'exam',
        'subjectId': 's1',
        'durationMinutes': 30,
      });
      expect(result['success'], isTrue);
      expect(result['questionCount'], equals(3));
      final breakdown = result['difficultyBreakdown'] as Map;
      expect(breakdown['easy'], equals(1));
      expect(breakdown['medium'], equals(1));
      expect(breakdown['hard'], equals(1));
    });

    test('weak_areas degrades gracefully when there are no weak topics',
        () async {
      mastery.weakTopics = const [];
      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: FakeSpacedRepetitionService(const []),
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({
        'mode': 'weak_areas',
        'subjectId': 's1',
      });
      expect(result['success'], isTrue);
      expect(result['questionCount'], equals(0));
      expect(result['questionIds'], equals([]));
      expect(result['message'], contains('No weak areas'));
    });

    test('spaced_repetition read failure is not praised as nothing to review',
        () async {
      final sr = FakeSpacedRepetitionService(const [])..failure = 'sr box closed';
      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: sr,
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({
        'mode': 'spaced_repetition',
        'subjectId': 's1',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('sr box closed'));
      expect(result['message'], isNull);
    });

    test('spaced_repetition empty success keeps the friendly message',
        () async {
      final sr = FakeSpacedRepetitionService(const []);
      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: sr,
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({
        'mode': 'spaced_repetition',
        'subjectId': 's1',
      });

      expect(result['success'], isTrue);
      expect(result['message'], contains('No questions are due'));
    });

    test('weak_areas mastery read failure returns an error', () async {
      mastery.weakTopicsFailure = 'mastery graph unavailable';
      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: FakeSpacedRepetitionService(const []),
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({
        'mode': 'weak_areas',
        'subjectId': 's1',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('mastery graph unavailable'));
      expect(result['message'], isNull);
    });

    test('weak_areas question-bank read failure returns an error', () async {
      mastery.weakTopics = [
        MasteryState.initial(studentId: 'student-1', topicId: 't1', subjectId: 's1'),
      ];
      questionRepo.failure = 'questions box closed';
      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: FakeSpacedRepetitionService(const []),
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({
        'mode': 'weak_areas',
        'subjectId': 's1',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('questions box closed'));
    });

    test('at_risk mastery read failure returns an error', () async {
      mastery.atRiskFailure = 'at-risk read failed';
      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: FakeSpacedRepetitionService(const []),
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'mode': 'at_risk'});

      expect(result['success'], isFalse);
      expect(result['error'], contains('at-risk read failed'));
      expect(result['message'], isNull);
    });

    test('exam question-bank read failure returns an error', () async {
      questionRepo.failure = 'question bank read failed';
      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: FakeSpacedRepetitionService(const []),
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({
        'mode': 'exam',
        'subjectId': 's1',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('question bank read failed'));
      expect(result['message'], isNull);
    });

    test('reports an error when no mode is supplied', () async {
      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: FakeSpacedRepetitionService(const []),
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});
      expect(result['success'], isFalse);
      expect(result['error'], contains('required'));
    });

    group('repository failures surface as explicit errors', () {
      CreatePracticeSessionTool buildTool({
        FakeSpacedRepetitionService? sr,
      }) =>
          CreatePracticeSessionTool(
            questionRepo: questionRepo,
            srService: sr ?? FakeSpacedRepetitionService(const []),
            masteryService: mastery,
            scorer: scorer,
            examSessionService: examSession,
            studentIdService: studentIdService,
          );

      test('spaced_repetition read failure is not an empty success',
          () async {
        final tool = buildTool(
          sr: FakeSpacedRepetitionService(
            const [],
            failure: 'Hive read failed',
          ),
        );

        final result = await tool.execute({
          'mode': 'spaced_repetition',
          'subjectId': 's1',
        });

                expect(result['success'], isFalse);
        expect(result['error'], contains('Hive read failed'));
        // A failed read must not look like a verified-empty session.
        expect(result['message'], isNull);
      });

      test('weak_areas mastery read failure is not "no weak areas"',
          () async {
        mastery.weakTopicsFailure = 'Mastery read failed';
        final tool = buildTool();

        final result = await tool.execute({
          'mode': 'weak_areas',
          'subjectId': 's1',
        });

                expect(result['success'], isFalse);
        expect(result['error'], contains('Mastery read failed'));
        expect(result['message'], isNull);
      });

      test('weak_areas question read failure is not "no questions"',
          () async {
        mastery.weakTopics = [
          MasteryState.initial(
            studentId: 'student-1',
            topicId: 't1',
            subjectId: 's1',
          ),
        ];
        questionRepo.failure = 'Question bank read failed';
        final tool = buildTool();

        final result = await tool.execute({
          'mode': 'weak_areas',
          'subjectId': 's1',
        });

                expect(result['success'], isFalse);
        expect(result['error'], contains('Question bank read failed'));
        expect(result['message'], isNull);
      });

      test('topic_focus question read failure is not "no questions"',
          () async {
        questionRepo.failure = 'Question bank read failed';
        final tool = buildTool();

        final result = await tool.execute({
          'mode': 'topic_focus',
          'subjectId': 's1',
          'topicId': 't1',
        });

                expect(result['success'], isFalse);
        expect(result['error'], contains('Question bank read failed'));
        expect(result['message'], isNull);
      });

      test('at_risk mastery read failure is not "no at-risk questions"',
          () async {
        mastery.atRiskFailure = 'Mastery read failed';
        final tool = buildTool();

        final result = await tool.execute({'mode': 'at_risk'});

                expect(result['success'], isFalse);
        expect(result['error'], contains('Mastery read failed'));
        expect(result['message'], isNull);
      });

      test('at_risk question read failure is not "no matching questions"',
          () async {
        mastery.atRisk = [
          QuestionMasteryState.initial(
            studentId: 'student-1',
            questionId: 'qA',
            now: DateTime.now(),
          ),
        ];
        questionRepo.failure = 'Question bank read failed';
        final tool = buildTool();

        final result = await tool.execute({'mode': 'at_risk'});

                expect(result['success'], isFalse);
        expect(result['error'], contains('Question bank read failed'));
        expect(result['message'], isNull);
      });

      test('exam question read failure is not "no questions available"',
          () async {
        questionRepo.failure = 'Question bank read failed';
        final tool = buildTool();

        final result = await tool.execute({
          'mode': 'exam',
          'subjectId': 's1',
        });

                expect(result['success'], isFalse);
        expect(result['error'], contains('Question bank read failed'));
        expect(result['message'], isNull);
      });

      test('student id read failure is not queried with an empty id',
          () async {
        studentIdService = FakeStudentIdService('', 'Student id unavailable');
        final tool = buildTool();

        final result = await tool.execute({
          'mode': 'weak_areas',
          'subjectId': 's1',
        });

                expect(result['success'], isFalse);
        expect(result['error'], contains('Student id unavailable'));
        expect(result['message'], isNull);
        expect(mastery.weakTopicsCallCount, isZero);
      });

      test('an empty student id is not queried', () async {
        studentIdService = FakeStudentIdService('');
        final tool = buildTool();

        final result = await tool.execute({
          'mode': 'weak_areas',
          'subjectId': 's1',
        });

                expect(result['success'], isFalse);
        expect(result['error'], contains('student id was empty'));
        expect(result['message'], isNull);
        expect(mastery.weakTopicsCallCount, isZero);
      });
    });
  });

  // #2058 / #2063: no mode may return a sessionId for a session that was
  // never created or persisted, and the description must not promise one.
  group('payload contract (#2058, #2063)', () {
    late FakeStudentIdService studentIdService;
    late FakeQuestionRepository questionRepo;
    late FakeMasteryGraphService mastery;
    late FakeReadinessScorer scorer;
    late FakeExamSessionService examSession;

    setUp(() {
      studentIdService = FakeStudentIdService('student-1');
      questionRepo = FakeQuestionRepository([
        _q('q1', 's1', 't1', 1),
        _q('q2', 's1', 't1', 2),
        _q('q3', 's1', 't1', 3),
      ]);
      mastery = FakeMasteryGraphService(
        weakTopics: [
          MasteryState.initial(
            studentId: 'student-1',
            topicId: 't1',
            subjectId: 's1',
          ).copyWith(accuracy: 0.3, readinessScore: 0.2),
        ],
        atRisk: [
          QuestionMasteryState.initial(
            studentId: 'student-1',
            questionId: 'q1',
            now: DateTime.now(),
          ),
        ],
      );
      scorer = FakeReadinessScorer();
      examSession = FakeExamSessionService();
    });

    CreatePracticeSessionTool buildTool() => CreatePracticeSessionTool(
          questionRepo: questionRepo,
          srService: FakeSpacedRepetitionService([
            _q('q1', 's1', 't1', 1),
            _q('q2', 's1', 't1', 2),
          ]),
          masteryService: mastery,
          scorer: scorer,
          examSessionService: examSession,
          studentIdService: studentIdService,
        );

    test('every mode returns real question ids and no fabricated sessionId',
        () async {
      final tool = buildTool();

      final payloads = <String, Map<String, dynamic>>{
        'spaced_repetition': await tool.execute(
            {'mode': 'spaced_repetition', 'subjectId': 's1'}),
        'weak_areas':
            await tool.execute({'mode': 'weak_areas', 'subjectId': 's1'}),
        'topic_focus': await tool.execute(
            {'mode': 'topic_focus', 'subjectId': 's1', 'topicId': 't1'}),
        'at_risk': await tool.execute({'mode': 'at_risk'}),
        'exam': await tool.execute({'mode': 'exam', 'subjectId': 's1'}),
      };

      final expectedKeys = <String, Set<String>>{
        'spaced_repetition': {
          'mode',
          'questionCount',
          'topicsCovered',
          'isSpacedRepetition',
          'questionIds',
        },
        'weak_areas': {'mode', 'questionCount', 'topicsCovered', 'questionIds'},
        'topic_focus': {'mode', 'questionCount', 'topicsCovered', 'questionIds'},
        'at_risk': {'mode', 'questionCount', 'topicsCovered', 'questionIds'},
        'exam': {
          'mode',
          'questionCount',
          'durationMinutes',
          'topicsCovered',
          'difficultyBreakdown',
          'questionIds',
        },
      };

      for (final entry in payloads.entries) {
        final mode = entry.key;
        final payload = entry.value;
        expect(payload['success'], isTrue, reason: mode);
        expect(payload['mode'], equals(mode), reason: mode);
        expect(payload.containsKey('sessionId'), isFalse,
            reason: '$mode must not return a sessionId for a session that '
                'is never created or persisted');
        expect(payload['questionIds'], isA<List<String>>(), reason: mode);
        expect(payload['questionIds'], isNotEmpty, reason: mode);
        expect(payload['questionCount'], isA<int>(), reason: mode);
        expect(payload.keys.toSet(), containsAll(expectedKeys[mode]!),
            reason: mode);
      }
    });

    test('empty spaced_repetition result carries no sessionId', () async {
      final tool = CreatePracticeSessionTool(
        questionRepo: questionRepo,
        srService: FakeSpacedRepetitionService(const []),
        masteryService: mastery,
        scorer: scorer,
        examSessionService: examSession,
        studentIdService: studentIdService,
      );

      final result = await tool.execute(
          {'mode': 'spaced_repetition', 'subjectId': 's1'});

      expect(result['success'], isTrue);
      expect(result['questionCount'], equals(0));
      expect(result['questionIds'], equals(<String>[]));
      expect(result['isSpacedRepetition'], isTrue);
      expect(result.containsKey('sessionId'), isFalse);
    });

    test('description promises question selection, not a created session',
        () {
      final tool = buildTool();

      expect(tool.description, contains('question IDs'));
      expect(tool.description, isNot(contains('launch the session')));
      expect(tool.description, isNot(contains('session details')));
    });
  });

  // #2064: LLM-supplied integers are untrusted; out-of-range values must be
  // rejected with a structured error instead of reaching the services
  // (negative counts throw RangeError in `take`, negative durations were
  // echoed back as valid).
  group('argument bounds (#2064)', () {
    late FakeStudentIdService studentIdService;
    late FakeQuestionRepository questionRepo;
    late FakeMasteryGraphService mastery;
    late FakeReadinessScorer scorer;
    late FakeExamSessionService examSession;
    late FakeSpacedRepetitionService sr;

    setUp(() {
      studentIdService = FakeStudentIdService('student-1');
      questionRepo = FakeQuestionRepository([
        _q('q1', 's1', 't1', 1),
        _q('q2', 's1', 't1', 2),
        _q('q3', 's1', 't1', 3),
      ]);
      mastery = FakeMasteryGraphService();
      scorer = FakeReadinessScorer();
      examSession = FakeExamSessionService();
      sr = FakeSpacedRepetitionService([_q('q1', 's1', 't1', 1)]);
    });

    CreatePracticeSessionTool buildTool() => CreatePracticeSessionTool(
          questionRepo: questionRepo,
          srService: sr,
          masteryService: mastery,
          scorer: scorer,
          examSessionService: examSession,
          studentIdService: studentIdService,
        );

    test('negative questionCount returns a structured error before services',
        () async {
      final result = await buildTool().execute({
        'mode': 'spaced_repetition',
        'subjectId': 's1',
        'questionCount': -1,
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('questionCount'));
      expect(result['error'], contains('between 1 and 50'));
      expect(sr.getPracticeQuestionsCallCount, equals(0));
    });

    test('oversized questionCount returns a structured error', () async {
      final result = await buildTool().execute({
        'mode': 'spaced_repetition',
        'subjectId': 's1',
        'questionCount': 51,
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('questionCount'));
      expect(sr.getPracticeQuestionsCallCount, equals(0));
    });

    test('negative durationMinutes never reaches selectQuestions', () async {
      final result = await buildTool().execute({
        'mode': 'exam',
        'subjectId': 's1',
        'durationMinutes': -30,
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('durationMinutes'));
      expect(result['error'], contains('between 1 and 240'));
      expect(examSession.receivedConfigs, isEmpty);
    });

    test('oversized durationMinutes returns a structured error', () async {
      final result = await buildTool().execute({
        'mode': 'exam',
        'subjectId': 's1',
        'durationMinutes': 241,
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('durationMinutes'));
      expect(examSession.receivedConfigs, isEmpty);
    });

    test('negative difficulty counts return a structured error', () async {
      for (final key in ['easyCount', 'mediumCount', 'hardCount']) {
        final result = await buildTool().execute({
          'mode': 'exam',
          'subjectId': 's1',
          key: -1,
        });

        expect(result['success'], isFalse, reason: key);
        expect(result['error'], contains(key), reason: key);
        expect(examSession.receivedConfigs, isEmpty, reason: key);
      }
    });

    test('oversized difficulty counts return a structured error', () async {
      final result = await buildTool().execute({
        'mode': 'exam',
        'subjectId': 's1',
        'easyCount': 51,
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('easyCount'));
      expect(examSession.receivedConfigs, isEmpty);
    });

    test('boundary values are accepted', () async {
      final minResult = await buildTool().execute({
        'mode': 'exam',
        'subjectId': 's1',
        'questionCount': 1,
        'durationMinutes': 1,
        'easyCount': 0,
        'mediumCount': 0,
        'hardCount': 0,
      });
      expect(minResult['success'], isTrue);
      expect(minResult['durationMinutes'], equals(1));

      final maxResult = await buildTool().execute({
        'mode': 'exam',
        'subjectId': 's1',
        'questionCount': 50,
        'durationMinutes': 240,
        'easyCount': 50,
        'mediumCount': 50,
        'hardCount': 50,
      });
      expect(maxResult['success'], isTrue);
      expect(maxResult['durationMinutes'], equals(240));
    });
  });
}
