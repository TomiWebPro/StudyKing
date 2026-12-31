import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/practice/services/mistake_review_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';

class _FakeAttemptRepository extends AttemptRepository {
  final List<StudentAttempt> _attempts = [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  void addAttempt(StudentAttempt attempt) {
    _attempts.add(attempt);
  }

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async {
    return Result.success(
      _attempts.where((a) => a.studentId == studentId).toList(),
    );
  }

  @override
  Future<Result<List<StudentAttempt>>> getByStudentAndSubject(
    String studentId,
    String subjectId,
  ) async {
    return Result.success(
      _attempts
          .where((a) => a.studentId == studentId && a.subjectId == subjectId)
          .toList(),
    );
  }

  @override
  Future<Result<List<StudentAttempt>>> getByQuestion(String questionId) async {
    return Result.success(
      _attempts.where((a) => a.questionId == questionId).toList(),
    );
  }
}

class _FakeQuestionRepository extends QuestionRepository {
  final Map<String, Question> _questions = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  void addQuestion(Question q) {
    _questions[q.id] = q;
  }

  @override
  Future<Result<Question?>> get(String id) async {
    return Result.success(_questions[id]);
  }
}

Question _createQuestion({
  String id = 'q1',
  String subjectId = 'sub1',
}) {
  return Question(
    id: id,
    text: 'Test question?',
    type: QuestionType.singleChoice,
    subjectId: subjectId,
    topicId: 't1',
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
    markscheme: null,
  );
}

void main() {
  group('MistakeReviewService', () {
    late _FakeAttemptRepository attemptRepo;
    late _FakeQuestionRepository questionRepo;
    late MistakeReviewService service;

    setUp(() {
      attemptRepo = _FakeAttemptRepository();
      questionRepo = _FakeQuestionRepository();
      service = MistakeReviewService(
        attemptRepo: attemptRepo,
        questionRepo: questionRepo,
      );
    });

    group('getMistakesFromSession', () {
      test('returns mistakes for incorrect attempts', () async {
        questionRepo.addQuestion(_createQuestion(id: 'q1'));
        questionRepo.addQuestion(_createQuestion(id: 'q2'));

        attemptRepo.addAttempt(StudentAttempt(
          id: 'a1',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: false,
          timestamp: DateTime(2026, 1, 1),
          userAnswer: 'wrong',
        ));
        attemptRepo.addAttempt(StudentAttempt(
          id: 'a2',
          studentId: 's1',
          questionId: 'q2',
          subjectId: 'sub1',
          isCorrect: true,
          timestamp: DateTime(2026, 1, 1),
          userAnswer: 'correct',
        ));

        final mistakes = await service.getMistakesFromSession(
          studentId: 's1',
          subjectId: 'sub1',
        );

        expect(mistakes.isSuccess, isTrue);
        expect(mistakes.data, hasLength(1));
        expect(mistakes.data!.first.attempt!.questionId, 'q1');
      });

      test('returns empty when no incorrect attempts', () async {
        attemptRepo.addAttempt(StudentAttempt(
          id: 'a1',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: true,
          timestamp: DateTime(2026, 1, 1),
          userAnswer: 'correct',
        ));

        final mistakes = await service.getMistakesFromSession(
          studentId: 's1',
          subjectId: 'sub1',
        );

        expect(mistakes.isSuccess, isTrue);
        expect(mistakes.data, isEmpty);
      });

      test('applies date filter', () async {
        questionRepo.addQuestion(_createQuestion(id: 'q1'));

        attemptRepo.addAttempt(StudentAttempt(
          id: 'a1',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: false,
          timestamp: DateTime(2025, 1, 1),
          userAnswer: 'wrong',
        ));

        final mistakes = await service.getMistakesFromSession(
          studentId: 's1',
          subjectId: 'sub1',
          after: DateTime(2026, 1, 1),
        );

        expect(mistakes.isSuccess, isTrue);
        expect(mistakes.data, isEmpty);
      });

      test('deduplicates repeated mistakes for same question', () async {
        questionRepo.addQuestion(_createQuestion(id: 'q1'));

        attemptRepo.addAttempt(StudentAttempt(
          id: 'a1',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: false,
          timestamp: DateTime(2026, 1, 1),
          userAnswer: 'wrong1',
        ));
        attemptRepo.addAttempt(StudentAttempt(
          id: 'a2',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: false,
          timestamp: DateTime(2026, 1, 2),
          userAnswer: 'wrong2',
        ));

        final mistakes = await service.getMistakesFromSession(
          studentId: 's1',
          subjectId: 'sub1',
        );

        expect(mistakes.isSuccess, isTrue);
        expect(mistakes.data, hasLength(1));
      });
    });

    group('getPendingMistakes', () {
      test('returns mistakes not yet corrected', () async {
        questionRepo.addQuestion(_createQuestion(id: 'q1'));

        attemptRepo.addAttempt(StudentAttempt(
          id: 'a1',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: false,
          timestamp: DateTime(2026, 1, 1),
          userAnswer: 'wrong',
        ));

        final pending = await service.getPendingMistakes(
          studentId: 's1',
          subjectId: 'sub1',
        );

        expect(pending.isSuccess, isTrue);
        expect(pending.data, hasLength(1));
      });

      test('excludes questions corrected after mistake', () async {
        questionRepo.addQuestion(_createQuestion(id: 'q1'));

        attemptRepo.addAttempt(StudentAttempt(
          id: 'a1',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: false,
          timestamp: DateTime(2026, 1, 1),
          userAnswer: 'wrong',
        ));
        attemptRepo.addAttempt(StudentAttempt(
          id: 'a2',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: true,
          timestamp: DateTime(2026, 1, 2),
          userAnswer: 'correct',
        ));

        final pending = await service.getPendingMistakes(
          studentId: 's1',
          subjectId: 'sub1',
        );

        expect(pending.isSuccess, isTrue);
        expect(pending.data, isEmpty);
      });

      test('keeps a mistake pending when the latest attempt is wrong after an '
          'older correct attempt (#450)', () async {
        questionRepo.addQuestion(_createQuestion(id: 'q1'));

        attemptRepo.addAttempt(StudentAttempt(
          id: 'a1',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: true,
          timestamp: DateTime(2026, 1, 1),
          userAnswer: 'correct',
        ));
        attemptRepo.addAttempt(StudentAttempt(
          id: 'a2',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: false,
          timestamp: DateTime(2026, 1, 2),
          userAnswer: 'wrong',
        ));

        final pending = await service.getPendingMistakes(
          studentId: 's1',
          subjectId: 'sub1',
        );

        expect(pending.isSuccess, isTrue);
        expect(pending.data, hasLength(1));
        expect(pending.data!.first.attempt!.id, 'a2');
      });

      test('keeps a mistake pending after a relapse following a correction',
          () async {
        questionRepo.addQuestion(_createQuestion(id: 'q1'));

        attemptRepo.addAttempt(StudentAttempt(
          id: 'a1',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: false,
          timestamp: DateTime(2026, 1, 1),
          userAnswer: 'wrong',
        ));
        attemptRepo.addAttempt(StudentAttempt(
          id: 'a2',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: true,
          timestamp: DateTime(2026, 1, 2),
          userAnswer: 'correct',
        ));
        attemptRepo.addAttempt(StudentAttempt(
          id: 'a3',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: false,
          timestamp: DateTime(2026, 1, 3),
          userAnswer: 'wrong again',
        ));

        final pending = await service.getPendingMistakes(
          studentId: 's1',
          subjectId: 'sub1',
        );

        expect(pending.isSuccess, isTrue);
        expect(pending.data, hasLength(1));
        expect(pending.data!.first.attempt!.id, 'a3');
      });

      test('clears a mistake corrected again after a relapse', () async {
        questionRepo.addQuestion(_createQuestion(id: 'q1'));

        for (final (id, isCorrect, day) in [
          ('a1', false, 1),
          ('a2', true, 2),
          ('a3', false, 3),
          ('a4', true, 4),
        ]) {
          attemptRepo.addAttempt(StudentAttempt(
            id: id,
            studentId: 's1',
            questionId: 'q1',
            subjectId: 'sub1',
            isCorrect: isCorrect,
            timestamp: DateTime(2026, 1, day),
            userAnswer: isCorrect ? 'correct' : 'wrong',
          ));
        }

        final pending = await service.getPendingMistakes(
          studentId: 's1',
          subjectId: 'sub1',
        );

        expect(pending.isSuccess, isTrue);
        expect(pending.data, isEmpty);
      });

      test('treats a correct attempt at the same timestamp as the latest '
          'wrong one as corrected', () async {
        questionRepo.addQuestion(_createQuestion(id: 'q1'));

        attemptRepo.addAttempt(StudentAttempt(
          id: 'a1',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: false,
          timestamp: DateTime(2026, 1, 1, 12),
          userAnswer: 'wrong',
        ));
        attemptRepo.addAttempt(StudentAttempt(
          id: 'a2',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: true,
          timestamp: DateTime(2026, 1, 1, 12),
          userAnswer: 'correct',
        ));

        final pending = await service.getPendingMistakes(
          studentId: 's1',
          subjectId: 'sub1',
        );

        expect(pending.isSuccess, isTrue);
        expect(pending.data, isEmpty);
      });
    });

    group('isQuestionCorrected', () {
      test('returns true when question has been answered correctly', () async {
        attemptRepo.addAttempt(StudentAttempt(
          id: 'a1',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: true,
          timestamp: DateTime(2026, 1, 1),
          userAnswer: 'correct',
        ));

        final corrected = await service.isQuestionCorrected('q1', studentId: 's1');
        expect(corrected.isSuccess, isTrue);
        expect(corrected.data, isTrue);
      });

      test('returns false when question never answered correctly', () async {
        attemptRepo.addAttempt(StudentAttempt(
          id: 'a1',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: false,
          timestamp: DateTime(2026, 1, 1),
          userAnswer: 'wrong',
        ));

        final corrected = await service.isQuestionCorrected('q1', studentId: 's1');
        expect(corrected.isSuccess, isTrue);
        expect(corrected.data, isFalse);
      });

      test('another student\'s correct attempt does not mark the mistake corrected', () async {
        attemptRepo.addAttempt(StudentAttempt(
          id: 'a1',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: false,
          timestamp: DateTime(2026, 1, 1),
          userAnswer: 'wrong',
        ));
        attemptRepo.addAttempt(StudentAttempt(
          id: 'a2',
          studentId: 's2',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: true,
          timestamp: DateTime(2026, 1, 2),
          userAnswer: 'correct',
        ));

        final forS1 = await service.isQuestionCorrected('q1', studentId: 's1');
        final forS2 = await service.isQuestionCorrected('q1', studentId: 's2');
        expect(forS1.isSuccess, isTrue);
        expect(forS1.data, isFalse);
        expect(forS2.isSuccess, isTrue);
        expect(forS2.data, isTrue);
      });
    });

    group('extractRedoQuestions', () {
      test('extracts questions from mistake entries', () async {
        questionRepo.addQuestion(_createQuestion(id: 'q1'));
        questionRepo.addQuestion(_createQuestion(id: 'q2'));

        attemptRepo.addAttempt(StudentAttempt(
          id: 'a1',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: false,
          timestamp: DateTime(2026, 1, 1),
          userAnswer: 'wrong',
        ));

        final mistakes = await service.getMistakesFromSession(
          studentId: 's1',
          subjectId: 'sub1',
        );

        final redoQuestions = service.extractRedoQuestions(mistakes.data!);
        expect(redoQuestions, hasLength(1));
        expect(redoQuestions.first.id, 'q1');
      });
    });

    test('returns empty for student with no attempts', () async {
      final mistakes = await service.getMistakesFromSession(
        studentId: 'nonexistent',
        subjectId: 'sub1',
      );
      expect(mistakes.isSuccess, isTrue);
      expect(mistakes.data, isEmpty);
    });

    group('error-state: repository failures', () {
      test('getMistakesFromSession propagates attemptRepo failure', () async {
        final failingRepo = _FailingAttemptRepository();
        final localService = MistakeReviewService(
          attemptRepo: failingRepo,
          questionRepo: questionRepo,
        );
        final mistakes = await localService.getMistakesFromSession(
          studentId: 's1',
          subjectId: 'sub1',
        );
        expect(mistakes.isFailure, isTrue);
      });

      test('getMistakesFromSession propagates questionRepo failure', () async {
        attemptRepo.addAttempt(StudentAttempt(
          id: 'a1',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: false,
          timestamp: DateTime(2026, 1, 1),
          userAnswer: 'wrong',
        ));
        final failingRepo = _FailingQuestionRepository();
        final localService = MistakeReviewService(
          attemptRepo: attemptRepo,
          questionRepo: failingRepo,
        );
        final mistakes = await localService.getMistakesFromSession(
          studentId: 's1',
          subjectId: 'sub1',
        );
        expect(mistakes.isFailure, isTrue);
      });

      test('getPendingMistakes propagates questionRepo failure', () async {
        attemptRepo.addAttempt(StudentAttempt(
          id: 'a1',
          studentId: 's1',
          questionId: 'q1',
          subjectId: 'sub1',
          isCorrect: false,
          timestamp: DateTime(2026, 1, 1),
          userAnswer: 'wrong',
        ));
        final failingRepo = _FailingQuestionRepository();
        final localService = MistakeReviewService(
          attemptRepo: attemptRepo,
          questionRepo: failingRepo,
        );
        final pending = await localService.getPendingMistakes(
          studentId: 's1',
          subjectId: 'sub1',
        );
        expect(pending.isFailure, isTrue);
      });

      test('getPendingMistakes propagates attemptRepo failure', () async {
        final failingRepo = _FailingAttemptRepository();
        final localService = MistakeReviewService(
          attemptRepo: failingRepo,
          questionRepo: questionRepo,
        );
        final pending = await localService.getPendingMistakes(
          studentId: 's1',
          subjectId: 'sub1',
        );
        expect(pending.isFailure, isTrue);
      });

      test('isQuestionCorrected propagates attemptRepo failure', () async {
        final failingRepo = _FailingAttemptRepository();
        final localService = MistakeReviewService(
          attemptRepo: failingRepo,
          questionRepo: questionRepo,
        );
        final corrected = await localService.isQuestionCorrected('q1', studentId: 's1');
        expect(corrected.isFailure, isTrue);
      });
    });
  });


  group('MistakeEntry derived metadata', () {
    Question questionWith({
      String? topic,
      String topicId = 't1',
      List<String> variantIds = const [],
    }) {
      return Question(
        id: 'q1',
        text: 'Test?',
        type: QuestionType.singleChoice,
        subjectId: 'sub1',
        topicId: topicId,
        topic: topic,
        variantIds: variantIds,
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
    }

    MistakeEntry entryFor(Question q) =>
        MistakeEntry(question: q, correctAnswer: 'A');

    test('conceptLabel prefers the human topic label', () {
      expect(entryFor(questionWith(topic: 'Algebra')).conceptLabel, 'Algebra');
    });

    test('conceptLabel falls back to topicId when topic is empty', () {
      expect(entryFor(questionWith(topic: '')).conceptLabel, 't1');
    });

    test('conceptLabel falls back to topicId when topic is null', () {
      expect(entryFor(questionWith(topic: null)).conceptLabel, 't1');
    });

    test('conceptLabel is null when both topic and topicId are empty', () {
      final entry = entryFor(questionWith(topic: '', topicId: ''));
      expect(entry.conceptLabel, isNull);
    });

    test('variantCount mirrors question.variantIds length', () {
      expect(entryFor(questionWith(variantIds: [])).variantCount, 0);
      expect(entryFor(questionWith(variantIds: ['v1'])).variantCount, 1);
      expect(
        entryFor(questionWith(variantIds: ['v1', 'v2', 'v3'])).variantCount,
        3,
      );
    });
  });

  group('MistakeReviewService - coverage gaps', () {
  late _FakeAttemptRepo3 attemptRepo;
  late _FakeQuestionRepo3 questionRepo;
  late MistakeReviewService service;

  setUp(() {
    attemptRepo = _FakeAttemptRepo3();
    questionRepo = _FakeQuestionRepo3();
    service = MistakeReviewService(
      attemptRepo: attemptRepo,
      questionRepo: questionRepo,
    );
  });

  test('getMistakesFromSession skips when question not found', () async {
    attemptRepo.addAttempt(StudentAttempt(
      id: 'a1',
      studentId: 's1',
      questionId: 'nonexistent',
      subjectId: 'sub1',
      isCorrect: false,
      timestamp: DateTime(2026, 1, 1),
      userAnswer: 'wrong',
    ));

    final mistakes = await service.getMistakesFromSession(
      studentId: 's1',
      subjectId: 'sub1',
    );

    expect(mistakes.isSuccess, isTrue);
    expect(mistakes.data, isEmpty);
  });

  test('getMistakesFromSession handles exception gracefully', () async {
    attemptRepo.shouldThrow = true;

    final mistakes = await service.getMistakesFromSession(
      studentId: 's1',
      subjectId: 'sub1',
    );

    // Exception caught, returns failure result
    expect(mistakes.isFailure, isTrue);
  });

  test('getPendingMistakes handles exception gracefully', () async {
    attemptRepo.shouldThrow = true;

    final pending = await service.getPendingMistakes(
      studentId: 's1',
      subjectId: 'sub1',
    );

    // Exception caught, returns failure result
    expect(pending.isFailure, isTrue);
  });

  test('isQuestionCorrected handles exception gracefully', () async {
    attemptRepo.shouldThrow = true;

    final corrected = await service.isQuestionCorrected('q1', studentId: 's1');
    // Exception caught, returns failure result
    expect(corrected.isFailure, isTrue);
  });

  test('extractRedoQuestions returns empty for empty input', () {
    final result = service.extractRedoQuestions([]);
    expect(result, isEmpty);
  });

  test('extractRedoQuestions extracts all questions', () {
    final mistakes = [
      MistakeEntry(
        question: _createQ(id: 'q1'),
        correctAnswer: 'A',
      ),
      MistakeEntry(
        question: _createQ(id: 'q2'),
        correctAnswer: 'B',
      ),
    ];
    final result = service.extractRedoQuestions(mistakes);
    expect(result, hasLength(2));
    expect(result[0].id, 'q1');
    expect(result[1].id, 'q2');
  });

  test('getMistakesFromSession uses markscheme for correct answer', () async {
    questionRepo.addQuestion(Question(
      id: 'q1',
      text: 'Test?',
      type: QuestionType.singleChoice,
      subjectId: 'sub1',
      topicId: 't1',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
      markscheme: Markscheme(
        questionId: 'q1',
        correctAnswer: 'Correct Answer',
        explanation: 'Exp',
      ),
    ));

    attemptRepo.addAttempt(StudentAttempt(
      id: 'a1',
      studentId: 's1',
      questionId: 'q1',
      subjectId: 'sub1',
      isCorrect: false,
      timestamp: DateTime(2026, 1, 1),
      userAnswer: 'wrong',
    ));

    final mistakes = await service.getMistakesFromSession(
      studentId: 's1',
      subjectId: 'sub1',
    );

    expect(mistakes.isSuccess, isTrue);
    expect(mistakes.data, hasLength(1));
    expect(mistakes.data!.first.correctAnswer, 'Correct Answer');
    expect(mistakes.data!.first.explanation, 'Exp');
  });
});

  test('reviews the newest wrong answer across subjects of the session '
      '(#1725, #4232)', () async {
    final attempts = _FakeAttemptRepository();
    final questions = _FakeQuestionRepository()
      ..addQuestion(_createQuestion(id: 'math'))
      ..addQuestion(_createQuestion(id: 'physics', subjectId: 'B'));
    for (final (id, question, subject, day) in [
      ('a1', 'math', 'sub1', 1),
      ('a2', 'math', 'sub1', 3),
      ('a3', 'physics', 'B', 2),
    ]) {
      attempts.addAttempt(StudentAttempt(
        id: id,
        studentId: 's1',
        questionId: question,
        subjectId: subject,
        isCorrect: false,
        timestamp: DateTime(2026, 1, day),
        userAnswer: id,
      ));
    }
    final service = MistakeReviewService(
      attemptRepo: attempts,
      questionRepo: questions,
    );

    final result = await service.getMistakesFromSession(
      studentId: 's1',
      subjectId: 'sub1',
      questionIds: {'math', 'physics'},
    );

    expect(result.data!.map((m) => m.attempt!.id), ['a2', 'a3']);
  });
}

class _FailingAttemptRepository extends AttemptRepository {
  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async {
    return Result.failure('Storage error');
  }

  @override
  Future<Result<List<StudentAttempt>>> getByStudentAndSubject(
    String studentId,
    String subjectId,
  ) async {
    return Result.failure('Storage error');
  }

  @override
  Future<Result<List<StudentAttempt>>> getByQuestion(String questionId) async {
    return Result.failure('Storage error');
  }
}

class _FailingQuestionRepository extends QuestionRepository {
  @override
  Future<Result<Question?>> get(String id) async {
    return Result.failure('Storage error');
  }
}

class _FakeAttemptRepo3 extends AttemptRepository {
  final List<StudentAttempt> _attempts = [];
  bool shouldThrow = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  void addAttempt(StudentAttempt attempt) {
    _attempts.add(attempt);
  }

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async {
    if (shouldThrow) throw Exception('Error');
    return Result.success(
        _attempts.where((a) => a.studentId == studentId).toList());
  }

  @override
  Future<Result<List<StudentAttempt>>> getByStudentAndSubject(
    String studentId,
    String subjectId,
  ) async {
    if (shouldThrow) throw Exception('Error');
    return Result.success(_attempts
        .where((a) => a.studentId == studentId && a.subjectId == subjectId)
        .toList());
  }

  @override
  Future<Result<List<StudentAttempt>>> getByQuestion(String questionId) async {
    if (shouldThrow) throw Exception('Error');
    return Result.success(
        _attempts.where((a) => a.questionId == questionId).toList());
  }
}

class _FakeQuestionRepo3 extends QuestionRepository {
  final Map<String, Question> _questions = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  void addQuestion(Question q) {
    _questions[q.id] = q;
  }

  @override
  Future<Result<Question?>> get(String id) async {
    return Result.success(_questions[id]);
  }
}

Question _createQ({
  String id = 'q1',
  String subjectId = 'sub1',
  String topicId = 't1',
  int difficulty = 1,
  String? srDataJson,
}) {
  return Question(
    id: id,
    text: 'Sample question?',
    type: QuestionType.singleChoice,
    subjectId: subjectId,
    topicId: topicId,
    difficulty: difficulty,
    createdAt: DateTime(2026, 5, 12),
    updatedAt: DateTime(2026, 5, 12),
    srDataJson: srDataJson,
  );
}
