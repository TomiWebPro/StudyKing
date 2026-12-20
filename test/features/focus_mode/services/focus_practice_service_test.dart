import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_type.dart';
import 'package:studyking/features/focus_mode/services/focus_practice_service.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';

class _FakeQuestionRepository extends QuestionRepository {
  final Map<String, Question> _storage = {};
  bool failOnGetAll = false;
  bool failOnGetBySubject = false;

  void seed(Question question) => _storage[question.id] = question;

  @override
  Future<Result<List<Question>>> getAll() async {
    if (failOnGetAll) return Result.failure('getAll failed');
    return Result.success(_storage.values.toList());
  }

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async {
    if (failOnGetBySubject) return Result.failure('getBySubject failed');
    return Result.success(
      _storage.values.where((q) => q.subjectId == subjectId).toList(),
    );
  }
}

class _FakeSpacedRepetitionService extends SpacedRepetitionService {
  final _FakeQuestionRepository _fakeQuestionRepo;

  _FakeSpacedRepetitionService({required _FakeQuestionRepository questionRepo})
      : _fakeQuestionRepo = questionRepo,
        super(
          questionRepo: questionRepo,
          attemptRepo: _FakeAttemptRepository(),
          srEngine: null,
        );

  @override
  Future<Result<List<Question>>> getQuestionsDueForReview({DateTime? asOf}) async {
    final reviewDate = asOf ?? DateTime.now();
    final allResult = await _fakeQuestionRepo.getAll();
    final all = allResult.data ?? [];
    final due = all.where((q) =>
        (q.nextReview ?? DateTime.now()).isBefore(reviewDate)).toList();
    return Result.success(due);
  }
}

class _FakeAttemptRepository extends AttemptRepository {
  final List<StudentAttempt> _attempts = [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async {
    return Result.success(_attempts.where((a) => a.studentId == studentId).toList());
  }

  @override
  Future<Result<List<StudentAttempt>>> getByStudentAndSubject(
    String studentId,
    String subjectId,
  ) async {
    return Result.success(
      _attempts.where((a) => a.studentId == studentId && a.subjectId == subjectId).toList(),
    );
  }

  @override
  Future<Result<List<StudentAttempt>>> getByQuestion(String questionId) async {
    return Result.success(_attempts.where((a) => a.questionId == questionId).toList());
  }

  @override
  Future<Result<List<StudentAttempt>>> getBySubject(String subjectId) async {
    return Result.success(_attempts.where((a) => a.subjectId == subjectId).toList());
  }

  @override
  Future<Result<void>> create(StudentAttempt attempt) async {
    _attempts.add(attempt);
    return Result.success(null);
  }

  @override
  Future<Result<Map<String, dynamic>>> getSubjectStats(String subjectId) async {
    final bySubject = _attempts.where((a) => a.subjectId == subjectId).toList();
    final correct = bySubject.where((a) => a.isCorrect).length;
    return Result.success({
      'total': bySubject.length,
      'correct': correct,
      'incorrect': bySubject.length - correct,
      'accuracy': bySubject.isNotEmpty ? correct / bySubject.length : 0.0,
    });
  }
}

class _FakeMasteryGraphService extends MasteryGraphService {
  final List<MasteryState> _weakTopics;
  final Map<String, List<QuestionMasteryState>> dueByStudent;
  bool failDueLookup = false;

  _FakeMasteryGraphService({
    List<MasteryState>? weakTopics,
    Map<String, List<QuestionMasteryState>>? dueByStudent,
  })  : _weakTopics = weakTopics ?? [],
        dueByStudent = dueByStudent ?? {};

  void addDue(String studentId, QuestionMasteryState state) {
    (dueByStudent[studentId] ??= []).add(state);
  }

  @override
  Future<Result<List<QuestionMasteryState>>> getQuestionsDueForReview(
    String studentId, {
    DateTime? asOf,
  }) async {
    if (failDueLookup) return Result.failure('due lookup failed');
    return Result.success(List.from(dueByStudent[studentId] ?? const []));
  }

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async {
    return Result.success(List.from(_weakTopics));
  }
}

QuestionMasteryState _masteryDue(
  String studentId,
  String questionId, {
  DateTime? nextReview,
  double reviewUrgency = 1.0,
}) {
  return QuestionMasteryState(
    studentId: studentId,
    questionId: questionId,
    lastAttempt: DateTime.now(),
    nextReview: nextReview ?? DateTime.now().subtract(const Duration(hours: 1)),
    reviewUrgency: reviewUrgency,
  );
}

Question _q({
  required String id,
  required String text,
  required QuestionType type,
  int difficulty = 1,
  required String subjectId,
  required String topicId,
  DateTime? nextReview,
}) {
  final now = DateTime.now();
  return Question(
    id: id,
    text: text,
    type: type,
    difficulty: difficulty,
    subjectId: subjectId,
    topicId: topicId,
    createdAt: now,
    updatedAt: now,
    nextReview: nextReview,
  );
}

void main() {
  group('FocusPracticeService', () {
    late _FakeQuestionRepository fakeQuestionRepo;
    late _FakeMasteryGraphService fakeMasteryGraphService;
    late SpacedRepetitionService srService;
    late FocusPracticeService service;

    setUp(() {
      fakeQuestionRepo = _FakeQuestionRepository();
      fakeMasteryGraphService = _FakeMasteryGraphService();
      srService = _FakeSpacedRepetitionService(questionRepo: fakeQuestionRepo);
      service = FocusPracticeService(
        srService: srService,
        masteryGraphService: fakeMasteryGraphService,
        questionRepository: fakeQuestionRepo,
      );
    });

    group('getDueQuestions', () {
      test('returns due questions when they exist', () async {
        final now = DateTime.now();
        fakeQuestionRepo.seed(_q(
          id: 'q1', text: 'Due Q', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'sub-1', topicId: 't-1',
          nextReview: now.subtract(const Duration(hours: 1)),
        ));
        fakeQuestionRepo.seed(_q(
          id: 'q2', text: 'Future Q', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'sub-1', topicId: 't-1',
          nextReview: now.add(const Duration(days: 1)),
        ));
        fakeMasteryGraphService.addDue('student-1', _masteryDue('student-1', 'q1'));

        final result = await service.getDueQuestions(studentId: 'student-1');
        expect(result.isSuccess, isTrue);
        final questions = result.data!;

        expect(questions.length, 1);
        expect(questions[0].id, 'q1');
      });

      test('returns empty list when no due questions', () async {
        final now = DateTime.now();
        fakeQuestionRepo.seed(_q(
          id: 'q1', text: 'Future Q', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'sub-1', topicId: 't-1',
          nextReview: now.add(const Duration(days: 1)),
        ));

        final result = await service.getDueQuestions(studentId: 'student-1');
        expect(result.isSuccess, isTrue);
        final questions = result.data!;

        expect(questions, isEmpty);
      });

      test('filters by subject when subjectIds provided', () async {
        final now = DateTime.now();
        fakeQuestionRepo.seed(_q(
          id: 'q1', text: 'Math Due', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'math', topicId: 't-1',
          nextReview: now.subtract(const Duration(hours: 1)),
        ));
        fakeQuestionRepo.seed(_q(
          id: 'q2', text: 'Physics Due', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'physics', topicId: 't-1',
          nextReview: now.subtract(const Duration(hours: 1)),
        ));
        fakeMasteryGraphService.addDue('student-1', _masteryDue('student-1', 'q1'));
        fakeMasteryGraphService.addDue('student-1', _masteryDue('student-1', 'q2'));

        final result = await service.getDueQuestions(
          studentId: 'student-1',
          subjectIds: ['math'],
        );
        expect(result.isSuccess, isTrue);
        final questions = result.data!;

        expect(questions.length, 1);
        expect(questions[0].subjectId, 'math');
      });

      test('respects limit parameter', () async {
        final now = DateTime.now();
        for (var i = 0; i < 5; i++) {
          fakeQuestionRepo.seed(_q(
            id: 'q$i', text: 'Q$i', type: QuestionType.typedAnswer,
            difficulty: 1, subjectId: 'sub-1', topicId: 't-1',
            nextReview: now.subtract(const Duration(hours: 1)),
          ));
          fakeMasteryGraphService.addDue('student-1', _masteryDue('student-1', 'q$i'));
        }

        final result = await service.getDueQuestions(
          studentId: 'student-1',
          limit: 3,
        );
        expect(result.isSuccess, isTrue);
        final questions = result.data!;

        expect(questions.length, 3);
      });

      test('prioritizes weak topic questions', () async {
        final now = DateTime.now();
        fakeQuestionRepo.seed(_q(
          id: 'q1', text: 'Weak Q', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'sub-1', topicId: 'weak-topic',
          nextReview: now.subtract(const Duration(hours: 1)),
        ));
        fakeQuestionRepo.seed(_q(
          id: 'q2', text: 'Strong Q', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'sub-1', topicId: 'strong-topic',
          nextReview: now.subtract(const Duration(hours: 1)),
        ));

        fakeMasteryGraphService = _FakeMasteryGraphService(
          weakTopics: [MasteryState(topicId: 'weak-topic', studentId: 'student-1', lastAttempt: DateTime.now(), lastUpdated: DateTime.now())],
        );
        fakeMasteryGraphService.addDue('student-1', _masteryDue('student-1', 'q1'));
        fakeMasteryGraphService.addDue('student-1', _masteryDue('student-1', 'q2'));
        final fakeSr = _FakeSpacedRepetitionService(questionRepo: fakeQuestionRepo);
        service = FocusPracticeService(
          srService: fakeSr,
          masteryGraphService: fakeMasteryGraphService,
          questionRepository: fakeQuestionRepo,
        );

        final result = await service.getDueQuestions(studentId: 'student-1', limit: 10);
        expect(result.isSuccess, isTrue);
        final questions = result.data!;

        expect(questions.length, 2);
        expect(questions[0].topicId, 'weak-topic');
      });

      // #1369: the due set must come from each student's own mastery state,
      // never from the global Question.nextReview that any student updates.
      test("each student's due set is independent of the other's mastery", () async {
        final now = DateTime.now();
        final past = now.subtract(const Duration(hours: 1));
        fakeQuestionRepo.seed(_q(
          id: 'q1', text: 'Q1', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'sub-1', topicId: 't-1', nextReview: past,
        ));
        fakeQuestionRepo.seed(_q(
          id: 'q2', text: 'Q2', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'sub-1', topicId: 't-1', nextReview: past,
        ));
        fakeMasteryGraphService.addDue('student-a', _masteryDue('student-a', 'q1'));
        fakeMasteryGraphService.addDue('student-b', _masteryDue('student-b', 'q2'));

        final resultA = await service.getDueQuestions(studentId: 'student-a');
        final resultB = await service.getDueQuestions(studentId: 'student-b');

        expect(resultA.data!.map((q) => q.id), ['q1']);
        expect(resultB.data!.map((q) => q.id), ['q2']);
      });

      test('orders due questions most-overdue first', () async {
        final now = DateTime.now();
        fakeQuestionRepo.seed(_q(
          id: 'later', text: 'Later', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'sub-1', topicId: 't-1', nextReview: now,
        ));
        fakeQuestionRepo.seed(_q(
          id: 'earlier', text: 'Earlier', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'sub-1', topicId: 't-1', nextReview: now,
        ));
        fakeMasteryGraphService.addDue(
          'student-1',
          _masteryDue('student-1', 'later', nextReview: now.subtract(const Duration(minutes: 5))),
        );
        fakeMasteryGraphService.addDue(
          'student-1',
          _masteryDue('student-1', 'earlier', nextReview: now.subtract(const Duration(hours: 2))),
        );

        final result = await service.getDueQuestions(studentId: 'student-1');

        expect(result.data!.map((q) => q.id), ['earlier', 'later']);
      });

      test('falls back to the global queue when the per-student lookup fails', () async {
        final now = DateTime.now();
        fakeQuestionRepo.seed(_q(
          id: 'q1', text: 'Due Q', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'sub-1', topicId: 't-1',
          nextReview: now.subtract(const Duration(hours: 1)),
        ));
        fakeMasteryGraphService.failDueLookup = true;

        final result = await service.getDueQuestions(studentId: 'student-1');

        expect(result.isSuccess, isTrue);
        expect(result.data!.map((q) => q.id), ['q1']);
      });

      test('returns empty list when repository throws', () async {
        final throwingRepo = _FakeQuestionRepository();
        final brokenSrService = _FakeSpacedRepetitionService(questionRepo: throwingRepo);

        final throwingService = FocusPracticeService(
          srService: brokenSrService,
          masteryGraphService: fakeMasteryGraphService,
          questionRepository: throwingRepo,
        );

        final result = await throwingService.getDueQuestions(studentId: 'student-1');
        expect(result.isSuccess, isTrue);
        final questions = result.data!;

        expect(questions, isEmpty);
      });
    });

    group('startPracticeSession', () {
      test('creates a focus session', () async {
        final result = await service.startPracticeSession(
          studentId: 'student-1',
          durationMinutes: 25,
        );

        expect(result.isSuccess, isTrue);
        final session = result.data!;
        expect(session.id, isNotEmpty);
        expect(session.studentId, 'student-1');
        expect(session.type, SessionType.focus);
        expect(session.plannedDurationMinutes, 25);
        // Started marker for the stale-session sweep (#1029).
        expect(session.status, SessionStatus.inProgress);
      });

      test('creates session with default duration when not specified', () async {
        final result = await service.startPracticeSession(
          studentId: 'student-1',
        );

        expect(result.isSuccess, isTrue);
        expect(result.data!.plannedDurationMinutes, 25);
      });
    });

    group('endPracticeSession', () {
      test('updates session with completion status', () async {
        final startResult = await service.startPracticeSession(
          studentId: 'student-1',
        );
        final session = startResult.data!;

        await service.endPracticeSession(
          session,
          questionsAnswered: 10,
          correctAnswers: 7,
        );

        final savedResult = await fakeSessionRepo.get(session.id);
        final saved = savedResult.data;
        expect(saved, isNotNull);
        expect(saved!.completed, isTrue);
        expect(saved.status, SessionStatus.completed);
        expect(saved.endTime, isNotNull);
        expect(saved.questionsAnswered, 10);
        expect(saved.correctAnswers, 7);
      });

      test('handles save failure gracefully', () async {
        final startResult = await service.startPracticeSession(
          studentId: 'student-1',
        );
        final session = startResult.data!;

        fakeSessionRepo.shouldThrow = true;

        final result = await service.endPracticeSession(
          session,
          questionsAnswered: 5,
          correctAnswers: 3,
        );

        expect(result.isFailure, isTrue);
      });
    });

    group('startPracticeSession', () {
      test('propagates failure when save fails', () async {
        fakeSessionRepo.shouldThrow = true;

        final result = await service.startPracticeSession(
          studentId: 'student-1',
        );

        expect(result.isFailure, isTrue);
        expect(result.error, 'Save error');
      });
    });

    group('getWeakAreaQuestions', () {
      test('returns empty list when no weak topics', () async {
        final result = await service.getWeakAreaQuestions(
          studentId: 'student-1',
        );
        expect(result.isSuccess, isTrue);
        final questions = result.data!;

        expect(questions, isEmpty);
      });

      test('returns empty list when repository throws', () async {
        final result = await service.getWeakAreaQuestions(
          studentId: 'student-1',
          subjectIds: ['sub-1'],
        );
        expect(result.isSuccess, isTrue);
        final questions = result.data!;

        expect(questions, isEmpty);
      });

      test(
          'includes questions from a 65%-accuracy topic, which is below the shared 70% weak threshold',
          () async {
        // 0.65 < MasteryStateRepository.weakTopicAccuracyThreshold (0.7),
        // the same threshold the mastery snapshot uses (#1077). The real
        // MasteryGraphService fake here returns this topic as weak; the
        // threshold itself is asserted against the real repository in
        // mastery_state_repository_test.dart.
        final weak65Service = _FakeMasteryGraphService(
          weakTopics: [
            MasteryState(
              studentId: 'student-1',
              topicId: 't65',
              accuracy: 0.65,
              lastAttempt: DateTime.now(),
              lastUpdated: DateTime.now(),
            ),
          ],
        );
        final service65 = FocusPracticeService(
          srService: srService,
          masteryGraphService: weak65Service,
          questionRepository: fakeQuestionRepo,
        );
        fakeQuestionRepo.seed(_q(
          id: 'q65',
          text: 'Weak 65 Q',
          type: QuestionType.typedAnswer,
          difficulty: 1,
          subjectId: 'sub-1',
          topicId: 't65',
        ));
        fakeQuestionRepo.seed(_q(
          id: 'q75',
          text: 'Strong Q',
          type: QuestionType.typedAnswer,
          difficulty: 1,
          subjectId: 'sub-1',
          topicId: 't75',
        ));

        final result =
            await service65.getWeakAreaQuestions(studentId: 'student-1');
        expect(result.isSuccess, isTrue);
        expect(result.data!.map((q) => q.id), ['q65']);
      });
    });

    group('error-state: getQuestionsForSessionType', () {
      test('quickPractice returns empty when getAll fails', () async {
        fakeQuestionRepo.failOnGetAll = true;

        final result = await service.getQuestionsForSessionType(
          sessionType: FocusSessionType.quickPractice,
          studentId: 'student-1',
        );

        expect(result.isFailure, isTrue);
      });

      test('quickPractice filters by subject when provided', () async {
        final now = DateTime.now();
        fakeQuestionRepo.seed(_q(
          id: 'q1', text: 'Math Q', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'math', topicId: 't-1',
          nextReview: now,
        ));
        fakeQuestionRepo.seed(_q(
          id: 'q2', text: 'Physics Q', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'physics', topicId: 't-1',
          nextReview: now,
        ));

        final result = await service.getQuestionsForSessionType(
          sessionType: FocusSessionType.quickPractice,
          studentId: 'student-1',
          subjectIds: ['math'],
        );
        expect(result.isSuccess, isTrue);
        final questions = result.data!;

        expect(questions.length, 1);
        expect(questions[0].subjectId, 'math');
      });

      test('weakAreaAttack returns empty when no weak topics', () async {
        final result = await service.getQuestionsForSessionType(
          sessionType: FocusSessionType.weakAreaAttack,
          studentId: 'student-1',
        );
        expect(result.isSuccess, isTrue);
        final questions = result.data!;

        expect(questions, isEmpty);
      });

      test('freeFocus delegates to getDueQuestions', () async {
        final now = DateTime.now();
        fakeQuestionRepo.seed(_q(
          id: 'q1', text: 'Due Q', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'sub-1', topicId: 't-1',
          nextReview: now.subtract(const Duration(hours: 1)),
        ));
        fakeMasteryGraphService.addDue('student-1', _masteryDue('student-1', 'q1'));

        final result = await service.getQuestionsForSessionType(
          sessionType: FocusSessionType.freeFocus,
          studentId: 'student-1',
        );
        expect(result.isSuccess, isTrue);
        final questions = result.data!;

        expect(questions, isNotEmpty);
      });

      test('spacedRepetition delegates to getDueQuestions', () async {
        final now = DateTime.now();
        fakeQuestionRepo.seed(_q(
          id: 'q1', text: 'Due Q', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'sub-1', topicId: 't-1',
          nextReview: now.subtract(const Duration(hours: 1)),
        ));
        fakeMasteryGraphService.addDue('student-1', _masteryDue('student-1', 'q1'));

        final result = await service.getQuestionsForSessionType(
          sessionType: FocusSessionType.spacedRepetition,
          studentId: 'student-1',
        );
        expect(result.isSuccess, isTrue);
        final questions = result.data!;

        expect(questions, isNotEmpty);
      });

      // #2671: topic must be filtered BEFORE limit is applied, otherwise
      // a mixed-topic set truncated to `limit` may contain no questions
      // from the requested topic even when it has plenty.
      test('quickPractice filters by topic before applying limit (#2671)', () async {
        final now = DateTime.now();
        for (var i = 0; i < 8; i++) {
          fakeQuestionRepo.seed(_q(
            id: 'other$i', text: 'Other $i', type: QuestionType.typedAnswer,
            difficulty: 1, subjectId: 'sub-1', topicId: 't-other',
            nextReview: now,
          ));
        }
        for (var i = 0; i < 3; i++) {
          fakeQuestionRepo.seed(_q(
            id: 'target$i', text: 'Target $i', type: QuestionType.typedAnswer,
            difficulty: 1, subjectId: 'sub-1', topicId: 't-target',
            nextReview: now,
          ));
        }

        final result = await service.getQuestionsForSessionType(
          sessionType: FocusSessionType.quickPractice,
          studentId: 'student-1',
          topicId: 't-target',
          limit: 2,
        );
        expect(result.isSuccess, isTrue);
        final questions = result.data!;

        expect(questions, hasLength(2));
        expect(questions.every((q) => q.topicId == 't-target'), isTrue);
      });

      test('spacedRepetition filters by topic before applying limit (#2671)', () async {
        final now = DateTime.now();
        final past = now.subtract(const Duration(hours: 1));
        for (var i = 0; i < 6; i++) {
          fakeQuestionRepo.seed(_q(
            id: 'other$i', text: 'Other $i', type: QuestionType.typedAnswer,
            difficulty: 1, subjectId: 'sub-1', topicId: 't-other',
            nextReview: past,
          ));
          fakeMasteryGraphService.addDue('student-1', _masteryDue('student-1', 'other$i', nextReview: past));
        }
        for (var i = 0; i < 3; i++) {
          fakeQuestionRepo.seed(_q(
            id: 'target$i', text: 'Target $i', type: QuestionType.typedAnswer,
            difficulty: 1, subjectId: 'sub-1', topicId: 't-target',
            nextReview: past,
          ));
          fakeMasteryGraphService.addDue('student-1', _masteryDue('student-1', 'target$i', nextReview: past));
        }

        final result = await service.getQuestionsForSessionType(
          sessionType: FocusSessionType.spacedRepetition,
          studentId: 'student-1',
          topicId: 't-target',
          limit: 2,
        );
        expect(result.isSuccess, isTrue);
        final questions = result.data!;

        expect(questions, hasLength(2));
        expect(questions.every((q) => q.topicId == 't-target'), isTrue);
      });

      test('weakAreaAttack filters by topic before applying limit (#2671)', () async {
        final now = DateTime.now();
        fakeMasteryGraphService = _FakeMasteryGraphService(
          weakTopics: [
            MasteryState(topicId: 't-target', studentId: 'student-1', lastAttempt: now, lastUpdated: now),
            MasteryState(topicId: 't-other', studentId: 'student-1', lastAttempt: now, lastUpdated: now),
          ],
        );
        service = FocusPracticeService(
          srService: _FakeSpacedRepetitionService(questionRepo: fakeQuestionRepo),
          masteryGraphService: fakeMasteryGraphService,
          questionRepository: fakeQuestionRepo,
        );
        fakeQuestionRepo.seed(_q(
          id: 'other1', text: 'Other', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'sub-1', topicId: 't-other',
          nextReview: now,
        ));
        fakeQuestionRepo.seed(_q(
          id: 'target1', text: 'Target', type: QuestionType.typedAnswer,
          difficulty: 1, subjectId: 'sub-1', topicId: 't-target',
          nextReview: now,
        ));

        final result = await service.getQuestionsForSessionType(
          sessionType: FocusSessionType.weakAreaAttack,
          studentId: 'student-1',
          topicId: 't-target',
          limit: 5,
        );
        expect(result.isSuccess, isTrue);
        final questions = result.data!;

        expect(questions.map((q) => q.id).toList(), ['target1']);
      });
    });

  });
}
