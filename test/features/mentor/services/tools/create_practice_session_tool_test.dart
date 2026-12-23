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

      void expectError(Map<String, dynamic> result, String errorPart) {
        expect(result['success'], isFalse);
        expect(result['error'], contains(errorPart));
        // A failed read must not look like a verified-empty session.
        expect(result['message'], isNull);
      }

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

        expectError(result, 'Hive read failed');
      });

      test('weak_areas mastery read failure is not "no weak areas"',
          () async {
        mastery.weakTopicsFailure = 'Mastery read failed';
        final tool = buildTool();

        final result = await tool.execute({
          'mode': 'weak_areas',
          'subjectId': 's1',
        });

        expectError(result, 'Mastery read failed');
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

        expectError(result, 'Question bank read failed');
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

        expectError(result, 'Question bank read failed');
      });

      test('at_risk mastery read failure is not "no at-risk questions"',
          () async {
        mastery.atRiskFailure = 'Mastery read failed';
        final tool = buildTool();

        final result = await tool.execute({'mode': 'at_risk'});

        expectError(result, 'Mastery read failed');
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

        expectError(result, 'Question bank read failed');
      });

      test('exam question read failure is not "no questions available"',
          () async {
        questionRepo.failure = 'Question bank read failed';
        final tool = buildTool();

        final result = await tool.execute({
          'mode': 'exam',
          'subjectId': 's1',
        });

        expectError(result, 'Question bank read failed');
      });

      test('student id read failure is not queried with an empty id',
          () async {
        studentIdService = FakeStudentIdService('', 'Student id unavailable');
        final tool = buildTool();

        final result = await tool.execute({
          'mode': 'weak_areas',
          'subjectId': 's1',
        });

        expectError(result, 'Student id unavailable');
        expect(mastery.weakTopicsCallCount, isZero);
      });

      test('an empty student id is not queried', () async {
        studentIdService = FakeStudentIdService('');
        final tool = buildTool();

        final result = await tool.execute({
          'mode': 'weak_areas',
          'subjectId': 's1',
        });

        expectError(result, 'student id was empty');
        expect(mastery.weakTopicsCallCount, isZero);
      });
    });
  });
}
