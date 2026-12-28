
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/errors/spaced_repetition_error_codes.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';

/// In-memory [Box] implementation that backs the fake repositories.
class _FakeBox<T> implements Box<T> {
  final Map<dynamic, T> _storage = {};

  @override
  Iterable<T> get values => _storage.values;

  @override
  T? get(dynamic key, {T? defaultValue}) => _storage[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, T value) async {
    _storage[key.toString()] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    _storage.remove(key.toString());
  }

  @override
  Future<int> clear() async {
    final count = _storage.length;
    _storage.clear();
    return count;
  }

  Map<dynamic, T> get debugMap => _storage;

  @override
  int get length => _storage.length;

  @override
  bool get isOpen => true;

  @override
  String get name => 'fakeBox';

  @override
  bool get isNotEmpty => _storage.isNotEmpty;

  @override
  bool get isEmpty => _storage.isEmpty;

  @override
  bool containsKey(dynamic key) => _storage.containsKey(key.toString());

  @override
  Stream<BoxEvent> watch({dynamic key}) => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeQuestionRepository extends QuestionRepository {
  final _FakeBox<Question> _box = _FakeBox<Question>();

  @override
  Future<Result<Question?>> get(String key) async {
    return Result.success(_box.get(key));
  }

  @override
  Future<Result<void>> save(String key, Question item) async {
    await _box.put(key, item);
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    await _box.delete(key);
    return Result.success(null);
  }

  @override
  Box<Question> get box => _box;

  @override
  bool get isOpen => _box.isOpen;

  Map<dynamic, Question> get _storage => _box._storage;
}

/// Repository whose writes always fail (box not open / disk full),
/// while reads still succeed — used to assert that write failures
/// are propagated instead of being masked as success.
class _FailingWriteQuestionRepository extends QuestionRepository {
  final _FakeBox<Question> _box = _FakeBox<Question>();

  Map<dynamic, Question> get _storage => _box._storage;

  @override
  Future<Result<Question?>> get(String key) async {
    return Result.success(_box.get(key));
  }

  @override
  Future<Result<void>> save(String key, Question item) async {
    return Result.failure('questions box not writable');
  }

  @override
  Future<Result<void>> delete(String key) async {
    return Result.failure('questions box not writable');
  }

  @override
  Box<Question> get box => _box;

  @override
  bool get isOpen => _box.isOpen;
}

/// Repository mimicking a real closed box: the non-throwing [isOpen]
/// reports false and the throwing [box] getter raises StateError,
/// exactly like `Repository._requireBox()`.
class _ClosedBoxQuestionRepository extends QuestionRepository {
  @override
  bool get isOpen => false;

  @override
  Box<Question> get box => throw StateError(
        'Box "questions" is not open. Ensure HiveInitializer.initialize() has been called.',
      );
}

/// Repository whose reads fail like a closed or corrupt Hive box:
/// `Result.failure` with null data, the shape #2466 confused with notFound.
class _FailingReadQuestionRepository extends QuestionRepository {
  @override
  Future<Result<Question?>> get(String key) async {
    return Result.failure('questions box read failed');
  }

  @override
  Box<Question> get box => _FakeBox<Question>();

  @override
  bool get isOpen => true;
}

class FakeAttemptRepository extends AttemptRepository {
  final _FakeBox<StudentAttempt> _box = _FakeBox<StudentAttempt>();

  @override
  Future<Result<void>> create(StudentAttempt attempt) async {
    await _box.put(attempt.id, attempt);
    return Result.success(null);
  }

  @override
  Future<Result<StudentAttempt?>> get(String key) async {
    return Result.success(_box.get(key));
  }

  @override
  Future<Result<List<StudentAttempt>>> getByQuestion(String questionId) async {
    final matches =
        _box.values.where((a) => a.questionId == questionId).toList();
    return Result.success(matches);
  }

  Map<dynamic, StudentAttempt> get _storage => _box._storage;
}

/// Attempt repository whose reads always fail (closed box / storage error),
/// used to assert that a read failure is propagated instead of being
/// reported as `notFound`.
class _FailingReadAttemptRepository extends AttemptRepository {
  @override
  Future<Result<List<StudentAttempt>>> getByQuestion(String questionId) async {
    return Result.failure('attempts box not available');
  }
}

/// Spy engine that records whether the service delegated to it.
class _SpyEngine extends SpacedRepetitionEngine {
  bool scheduleCalled = false;
  String? lastQuestionId;
  int? lastGrade;
  Duration? lastMinInterval;
  Duration? lastMaxInterval;
  double? lastMinEaseFactor;

  @override
  SM2Result scheduleReview({
    required String questionId,
    required int grade,
    QuestionSRData? currentData,
    DateTime? now,
    Duration? minInterval,
    Duration? maxInterval,
    double? minEaseFactor,
  }) {
    scheduleCalled = true;
    lastQuestionId = questionId;
    lastGrade = grade;
    lastMinInterval = minInterval;
    lastMaxInterval = maxInterval;
    lastMinEaseFactor = minEaseFactor;
    return super.scheduleReview(
      questionId: questionId,
      grade: grade,
      currentData: currentData,
      now: now,
      minInterval: minInterval,
      maxInterval: maxInterval,
      minEaseFactor: minEaseFactor,
    );
  }
}

Question _makeQuestion(String id,
    {DateTime? nextReview, String? srDataJson, String subjectId = 'math'}) {
  final now = DateTime(2026, 1, 1);
  return Question(
    id: id,
    text: 'What is 2+2?',
    type: QuestionType.typedAnswer,
    subjectId: subjectId,
    topicId: 'arithmetic',
    createdAt: now,
    updatedAt: now,
    nextReview: nextReview,
    srDataJson: srDataJson,
  );
}

void main() {
  group('SpacedRepetitionService.updateNextReviewDate', () {
    late FakeQuestionRepository questionRepo;
    late FakeAttemptRepository attemptRepo;
    late _SpyEngine spyEngine;
    late SpacedRepetitionService service;

    setUp(() {
      questionRepo = FakeQuestionRepository();
      attemptRepo = FakeAttemptRepository();
      spyEngine = _SpyEngine();
      service = SpacedRepetitionService(
        questionRepo: questionRepo,
        attemptRepo: attemptRepo,
        srEngine: spyEngine,
      );
    });

    test('delegates scheduling to the engine and persists the new state',
        () async {
      questionRepo._storage['q1'] = _makeQuestion('q1');

      final result = await service.updateNextReviewDate('q1', 0.95);

      expect(result.isSuccess, isTrue);
      expect(spyEngine.scheduleCalled, isTrue);
      expect(spyEngine.lastQuestionId, 'q1');
      expect(spyEngine.lastGrade, 5);

      final updated = questionRepo._storage['q1']!;
      expect(updated.nextReview, isNotNull);
      expect(updated.nextReview!.isAfter(DateTime(2026, 1, 1)), isTrue);
      expect(updated.srDataJson, isNotNull);
      expect(updated.srDataJson!.isNotEmpty, isTrue);
      // The review log must travel with the persisted payload so scheduling
      // decisions survive a restart (regression guard for the dropped-log bug).
      expect(updated.srDataJson!, contains('"log"'));
    });

    test('passes the persisted SR interval bounds to the engine', () async {
      questionRepo._storage['q1'] = _makeQuestion('q1');

      final result = await service.updateNextReviewDate('q1', 0.95);

      expect(result.isSuccess, isTrue);
      expect(spyEngine.scheduleCalled, isTrue);
      // No settings box is open in this test, so the engine receives the
      // SrConfig defaults; with a box open it receives the stored values.
      expect(spyEngine.lastMinInterval, const Duration(days: 1));
      expect(spyEngine.lastMaxInterval, const Duration(days: 200));
      expect(spyEngine.lastMinEaseFactor, 1.3);
    });

    test('returns a failure when the question does not exist', () async {
      final result = await service.updateNextReviewDate('missing', 0.9);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('notFound'));
    });

    test('propagates a storage read failure instead of reporting notFound',
        () async {
      final failingService = SpacedRepetitionService(
        questionRepo: _FailingReadQuestionRepository(),
        attemptRepo: attemptRepo,
      );

      final result = await failingService.updateNextReviewDate('q1', 0.9);

      expect(result.isFailure, isTrue);
      expect(result.error, 'questions box read failed');
      expect(result.error, isNot(contains('notFound')));
    });
  });

  group('SpacedRepetitionService.isQuestionDueForReview', () {
    late FakeQuestionRepository questionRepo;
    late SpacedRepetitionService service;

    setUp(() {
      questionRepo = FakeQuestionRepository();
      service = SpacedRepetitionService(
        questionRepo: questionRepo,
        attemptRepo: FakeAttemptRepository(),
      );
    });

    test('an overdue question is due', () async {
      questionRepo._storage['q1'] =
          _makeQuestion('q1', nextReview: DateTime(2020, 1, 1));
      final result = await service.isQuestionDueForReview(
          questionRepo._storage['q1']!,
          asOf: DateTime(2026, 1, 1));
      expect(result.data, isTrue);
    });

    test('a future question is not due', () async {
      questionRepo._storage['q1'] =
          _makeQuestion('q1', nextReview: DateTime(2099, 1, 1));
      final result = await service.isQuestionDueForReview(
          questionRepo._storage['q1']!,
          asOf: DateTime(2026, 1, 1));
      expect(result.data, isFalse);
    });
  });

  group('SpacedRepetitionService.getQuestionsDueForReview', () {
    late FakeQuestionRepository questionRepo;
    late SpacedRepetitionService service;

    setUp(() {
      questionRepo = FakeQuestionRepository();
      service = SpacedRepetitionService(
        questionRepo: questionRepo,
        attemptRepo: FakeAttemptRepository(),
      );
    });

    test('returns only questions whose nextReview is before the cutoff',
        () async {
      questionRepo._storage['due'] =
          _makeQuestion('due', nextReview: DateTime(2020, 1, 1));
      questionRepo._storage['future'] =
          _makeQuestion('future', nextReview: DateTime(2099, 1, 1));

      final result = await service.getQuestionsDueForReview(
          asOf: DateTime(2026, 1, 1));
      expect(result.isSuccess, isTrue);
      expect(result.data!.map((q) => q.id), ['due']);
    });

    test('includes never-practiced questions (null nextReview)', () async {
      questionRepo._storage['new'] = _makeQuestion('new');
      questionRepo._storage['future'] =
          _makeQuestion('future', nextReview: DateTime(2099, 1, 1));

      final result = await service.getQuestionsDueForReview(
          asOf: DateTime(2026, 1, 1));
      expect(result.isSuccess, isTrue);
      expect(result.data!.map((q) => q.id), contains('new'));
      expect(result.data!.map((q) => q.id), isNot(contains('future')));
    });

    test('sorts by nextReview ascending with a fixed timestamp', () async {
      questionRepo._storage['later'] =
          _makeQuestion('later', nextReview: DateTime(2020, 2, 1));
      questionRepo._storage['earlier'] =
          _makeQuestion('earlier', nextReview: DateTime(2020, 1, 1));

      final first = await service.getQuestionsDueForReview(
          asOf: DateTime(2026, 1, 1));
      final second = await service.getQuestionsDueForReview(
          asOf: DateTime(2026, 1, 1));

      expect(first.data!.map((q) => q.id), ['earlier', 'later']);
      expect(second.data!.map((q) => q.id), ['earlier', 'later']);
    });

    test('daily review limit bounds the queue to the most overdue (#2773)',
        () async {
      questionRepo._storage['newest'] =
          _makeQuestion('newest', nextReview: DateTime(2020, 3, 1));
      questionRepo._storage['oldest'] =
          _makeQuestion('oldest', nextReview: DateTime(2020, 1, 1));
      questionRepo._storage['middle'] =
          _makeQuestion('middle', nextReview: DateTime(2020, 2, 1));

      final limited = SpacedRepetitionService(
        questionRepo: questionRepo,
        attemptRepo: FakeAttemptRepository(),
        dailyReviewLimit: () => 2,
      );
      final result =
          await limited.getQuestionsDueForReview(asOf: DateTime(2026, 1, 1));

      expect(result.isSuccess, isTrue);
      expect(result.data!.map((q) => q.id), ['oldest', 'middle']);
    });

    test('zero daily review limit leaves the queue unbounded (#2773)',
        () async {
      for (var i = 0; i < 5; i++) {
        questionRepo._storage['q$i'] =
            _makeQuestion('q$i', nextReview: DateTime(2020, 1, i + 1));
      }
      final result = await service.getQuestionsDueForReview(
          asOf: DateTime(2026, 1, 1));
      expect(result.data, hasLength(5));
    });
  });

  group('SpacedRepetitionService due agreement', () {
    late FakeQuestionRepository questionRepo;
    late SpacedRepetitionService service;

    setUp(() {
      questionRepo = FakeQuestionRepository();
      service = SpacedRepetitionService(
        questionRepo: questionRepo,
        attemptRepo: FakeAttemptRepository(),
      );
    });

    test('badge count equals due-list length at the same instant', () async {
      questionRepo._storage['old'] =
          _makeQuestion('old', nextReview: DateTime(2020, 1, 1));
      questionRepo._storage['new'] = _makeQuestion('new');
      questionRepo._storage['future'] =
          _makeQuestion('future', nextReview: DateTime(2099, 1, 1));
      questionRepo._storage['other'] = _makeQuestion(
        'other',
        nextReview: DateTime(2020, 1, 1),
        subjectId: 'physics',
      );

      final dueResult =
          await service.getQuestionsDueForReview(asOf: DateTime.now());
      final badgeResult = await service.getSubjectDueCount('math');

      final dueIds = dueResult.data!
          .where((q) => q.subjectId == 'math')
          .map((q) => q.id)
          .toList();
      expect(badgeResult.isSuccess, isTrue);
      expect(badgeResult.data, dueIds.length);
      expect(dueIds, containsAll(['old', 'new']));
      expect(dueIds, isNot(contains('future')));
    });

    test('isQuestionDueForReview treats null nextReview as due', () async {
      final result = await service.isQuestionDueForReview(
        _makeQuestion('new'),
        asOf: DateTime(2026, 1, 1),
      );
      expect(result.data, isTrue);
    });

    test('isQuestionDueForReview agrees with the due list', () async {
      questionRepo._storage['due'] =
          _makeQuestion('due', nextReview: DateTime(2020, 1, 1));
      questionRepo._storage['future'] =
          _makeQuestion('future', nextReview: DateTime(2099, 1, 1));
      final asOf = DateTime(2026, 1, 1);

      final dueResult = await service.getQuestionsDueForReview(asOf: asOf);
      final dueIds = dueResult.data!.map((q) => q.id).toSet();
      for (final entry in questionRepo._storage.values) {
        final check =
            await service.isQuestionDueForReview(entry, asOf: asOf);
        expect(check.data, dueIds.contains(entry.id),
            reason: 'queue and single check disagree on ${entry.id}');
      }
    });

    test('isDue boundary: exactly now and past are due, future is not',
        () {
      final now = DateTime(2026, 6, 1, 12);
      expect(SpacedRepetitionService.isDue(now, now), isTrue,
          reason: 'scheduled time reached');
      expect(
          SpacedRepetitionService.isDue(
              now.subtract(const Duration(hours: 1)), now),
          isTrue,
          reason: 'one hour overdue');
      expect(
          SpacedRepetitionService.isDue(
              now.add(const Duration(minutes: 1)), now),
          isFalse,
          reason: 'one minute in the future');
      expect(SpacedRepetitionService.isDue(null, now), isTrue,
          reason: 'never practiced');
    });

    test(
        'a question 30 minutes overdue is counted by the badge and served by the session',
        () async {
      final now = DateTime.now();
      questionRepo._storage['soon'] = _makeQuestion('soon',
          nextReview: now.subtract(const Duration(minutes: 30)));
      questionRepo._storage['future'] = _makeQuestion('future',
          nextReview: now.add(const Duration(days: 1)));
      questionRepo._storage['new'] = _makeQuestion('new');

      final badge = await service.getSubjectDueCount('math');
      final session = await service.getPracticeQuestions('math');
      final counts = await service.getPracticeCountsBySubject(['math']);

      expect(badge.data, 2,
          reason: '30-minute-overdue + never practiced');
      expect(session.data!.map((q) => q.id).toSet(), {'soon', 'new'});
      expect(counts.data!['math'], 2);
    });
  });

  group('SpacedRepetitionService.removeDueQuestions', () {
    late FakeQuestionRepository questionRepo;
    late SpacedRepetitionService service;

    setUp(() {
      questionRepo = FakeQuestionRepository();
      service = SpacedRepetitionService(
        questionRepo: questionRepo,
        attemptRepo: FakeAttemptRepository(),
      );
    });

    test('clears the review state but keeps the question in the bank',
        () async {
      questionRepo._storage['q1'] = _makeQuestion(
        'q1',
        nextReview: DateTime(2026, 1, 2),
        srDataJson: '{"repetitions": 3}',
      );

      final result = await service.removeDueQuestions('q1');

      expect(result.isSuccess, isTrue);
      expect(questionRepo._storage.containsKey('q1'), isTrue);
      final kept = questionRepo._storage['q1']!;
      expect(kept.id, 'q1');
      expect(kept.text, 'What is 2+2?');
      expect(kept.nextReview, isNull);
      expect(kept.srDataJson, isNull);
    });

    test('returns notFound when the question does not exist', () async {
      final result = await service.removeDueQuestions('missing');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('notFound'));
    });
  });

  group('SpacedRepetitionService write-failure propagation', () {
    test(
        'updateNextReviewDate propagates a failed save instead of masking it as success',
        () async {
      final questionRepo = _FailingWriteQuestionRepository();
      questionRepo._storage['q1'] = _makeQuestion('q1');
      final spyEngine = _SpyEngine();
      final service = SpacedRepetitionService(
        questionRepo: questionRepo,
        attemptRepo: FakeAttemptRepository(),
        srEngine: spyEngine,
      );

      final result = await service.updateNextReviewDate('q1', 0.95);

      expect(result.isFailure, isTrue);
      expect(result.error, contains('not writable'));
      // The SM-2 schedule was computed but nothing was persisted:
      // the stored question keeps its pre-update state.
      expect(spyEngine.scheduleCalled, isTrue);
      expect(questionRepo._storage['q1']!.nextReview, isNull);
      expect(questionRepo._storage['q1']!.srDataJson, isNull);
    });

    test(
        'removeDueQuestions propagates a failed save instead of masking it as success',
        () async {
      final questionRepo = _FailingWriteQuestionRepository();
      questionRepo._storage['q1'] = _makeQuestion(
        'q1',
        nextReview: DateTime(2026, 1, 2),
        srDataJson: '{"repetitions": 3}',
      );
      final service = SpacedRepetitionService(
        questionRepo: questionRepo,
        attemptRepo: FakeAttemptRepository(),
      );

      final result = await service.removeDueQuestions('q1');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('not writable'));
      // The failed save must not have removed the question nor cleared
      // its review state in the stored copy.
      final kept = questionRepo._storage['q1']!;
      expect(kept.nextReview, DateTime(2026, 1, 2));
      expect(kept.srDataJson, '{"repetitions": 3}');
    });
  });

  group('SpacedRepetitionService.getQuestionDueTimes', () {
    late FakeQuestionRepository questionRepo;
    late FakeAttemptRepository attemptRepo;
    late SpacedRepetitionService service;

    setUp(() {
      questionRepo = FakeQuestionRepository();
      attemptRepo = FakeAttemptRepository();
      service = SpacedRepetitionService(
        questionRepo: questionRepo,
        attemptRepo: attemptRepo,
      );
    });

    test('returns the attempt due time when the attempt exists', () async {
      // Attempts are persisted under their attempt id (a v4 uuid in
      // production), not under the question id.
      const attemptId = '3f2b8c1e-9d4a-4c7b-8e2f-1a5d6c9b0e3f';
      attemptRepo._storage[attemptId] = StudentAttempt(
        id: attemptId,
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'math',
        timestamp: DateTime(2026, 1, 1),
        lastDueDate: DateTime(2026, 1, 2),
      );
      final result = await service.getQuestionDueTimes('q1');
      expect(result.isSuccess, isTrue);
      expect(result.data!, [DateTime(2026, 1, 2)]);
    });

    test('returns every due time of the question, sorted ascending', () async {
      attemptRepo._storage['q1_2'] = StudentAttempt(
        id: 'q1_2',
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'math',
        timestamp: DateTime(2026, 1, 2),
        lastDueDate: DateTime(2026, 1, 5),
      );
      attemptRepo._storage['q1_1'] = StudentAttempt(
        id: 'q1_1',
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'math',
        timestamp: DateTime(2026, 1, 1),
        lastDueDate: DateTime(2026, 1, 3),
      );
      attemptRepo._storage['q1_3'] = StudentAttempt(
        id: 'q1_3',
        studentId: 's1',
        questionId: 'q1',
        subjectId: 'math',
        timestamp: DateTime(2026, 1, 3),
      );
      attemptRepo._storage['q2_1'] = StudentAttempt(
        id: 'q2_1',
        studentId: 's1',
        questionId: 'q2',
        subjectId: 'math',
        timestamp: DateTime(2026, 1, 1),
        lastDueDate: DateTime(2026, 2, 1),
      );

      final result = await service.getQuestionDueTimes('q1');

      expect(result.isSuccess, isTrue);
      expect(result.data!, [DateTime(2026, 1, 3), DateTime(2026, 1, 5)]);
    });

    test('returns a failure when no attempt exists', () async {
      final result = await service.getQuestionDueTimes('q1');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('notFound'));
    });

    test('propagates a failed attempt read instead of reporting notFound',
        () async {
      final failingService = SpacedRepetitionService(
        questionRepo: questionRepo,
        attemptRepo: _FailingReadAttemptRepository(),
      );

      final result = await failingService.getQuestionDueTimes('q1');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('attempts box not available'));
      expect(result.error, isNot(contains('notFound')));
    });
  });

  group('SpacedRepetitionService.getQuestionsDue', () {
    late FakeQuestionRepository questionRepo;
    late SpacedRepetitionService service;

    setUp(() {
      questionRepo = FakeQuestionRepository();
      service = SpacedRepetitionService(
        questionRepo: questionRepo,
        attemptRepo: FakeAttemptRepository(),
      );
    });

    test('propagates failure when inner getQuestionsDueForReview fails', () async {
      final failingService = _FailingSpacedRepetitionService(
        questionRepo: questionRepo,
        attemptRepo: FakeAttemptRepository(),
      );
      final result = await failingService.getQuestionsDue();
      expect(result.isFailure, isTrue);
    });

    test('returns empty success when inner succeeds with empty list', () async {
      final result = await service.getQuestionsDue(asOf: DateTime(2026, 1, 1));
      expect(result.isSuccess, isTrue);
      expect(result.data, isEmpty);
    });

    test('returns due questions when inner succeeds with data', () async {
      questionRepo._storage['due'] = _makeQuestion('due', nextReview: DateTime(2020, 1, 1));
      questionRepo._storage['future'] = _makeQuestion('future', nextReview: DateTime(2099, 1, 1));
      final result = await service.getQuestionsDue(asOf: DateTime(2026, 1, 1));
      expect(result.isSuccess, isTrue);
      expect(result.data!.map((q) => q.id), contains('due'));
    });
  });

  group('SpacedRepetitionService.getPracticeQuestions', () {
    late FakeQuestionRepository questionRepo;
    late SpacedRepetitionService service;

    setUp(() {
      questionRepo = FakeQuestionRepository();
      service = SpacedRepetitionService(
        questionRepo: questionRepo,
        attemptRepo: FakeAttemptRepository(),
      );
    });

    test('includes never-practiced questions (null nextReview)', () async {
      questionRepo._storage['new'] = _makeQuestion('new');

      final result = await service.getPracticeQuestions('math');

      expect(result.isSuccess, isTrue);
      expect(result.data!.map((q) => q.id), ['new']);
    });

    test('includes due and new questions but excludes future-scheduled ones',
        () async {
      questionRepo._storage['new'] = _makeQuestion('new');
      questionRepo._storage['due'] =
          _makeQuestion('due', nextReview: DateTime(2020, 1, 1));
      questionRepo._storage['future'] =
          _makeQuestion('future', nextReview: DateTime(2099, 1, 1));

      final result = await service.getPracticeQuestions('math');

      expect(result.isSuccess, isTrue);
      final ids = result.data!.map((q) => q.id).toList();
      expect(ids, containsAll(['new', 'due']));
      expect(ids, isNot(contains('future')));
    });

    test('excludes questions belonging to another subject', () async {
      questionRepo._storage['other'] = _makeQuestion('other', subjectId: 'physics');

      final result = await service.getPracticeQuestions('math');

      expect(result.isSuccess, isTrue);
      expect(result.data, isEmpty);
    });
  });

  group('SpacedRepetitionService.getQuestionsDueForReview daily limit', () {
    late FakeQuestionRepository questionRepo;

    SpacedRepetitionService serviceWithLimit(int limit) =>
        SpacedRepetitionService(
          questionRepo: questionRepo,
          attemptRepo: FakeAttemptRepository(),
          dailyReviewLimit: () => limit,
        );

    setUp(() {
      questionRepo = FakeQuestionRepository();
    });

    void seedDue(int count) {
      for (var i = 0; i < count; i++) {
        questionRepo._storage['q$i'] =
            _makeQuestion('q$i', nextReview: DateTime(2020, 1, i + 1));
      }
    }

    test('caps the due queue at the injected daily review limit', () async {
      seedDue(8);
      final result = await serviceWithLimit(5)
          .getQuestionsDueForReview(asOf: DateTime(2026, 1, 1));

      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(5));
      // Most-overdue first: the cap keeps the most urgent reviews.
      expect(result.data!.first.id, 'q0');
      expect(result.data!.last.id, 'q4');
    });

    test('returns the whole queue when the limit is 0 (unlimited)', () async {
      seedDue(8);
      final result = await serviceWithLimit(0)
          .getQuestionsDueForReview(asOf: DateTime(2026, 1, 1));

      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(8));
    });
  });


  group('SpacedRepetitionService.getPracticeCountsBySubject', () {
    late FakeQuestionRepository questionRepo;
    late SpacedRepetitionService service;

    setUp(() {
      questionRepo = FakeQuestionRepository();
      service = SpacedRepetitionService(
        questionRepo: questionRepo,
        attemptRepo: FakeAttemptRepository(),
      );
    });

    test('counts match per-subject getPracticeQuestions lengths (#2673)',
        () async {
      questionRepo._storage['new'] = _makeQuestion('new');
      questionRepo._storage['due'] =
          _makeQuestion('due', nextReview: DateTime(2020, 1, 1));
      questionRepo._storage['future'] =
          _makeQuestion('future', nextReview: DateTime(2099, 1, 1));
      questionRepo._storage['phys-due'] = _makeQuestion(
        'phys-due',
        subjectId: 'physics',
        nextReview: DateTime(2020, 1, 1),
      );

      final grouped =
          await service.getPracticeCountsBySubject(['math', 'physics', 'empty']);
      final mathCount = (await service.getPracticeQuestions('math'))
          .data!
          .length;
      final physicsCount = (await service.getPracticeQuestions('physics'))
          .data!
          .length;

      expect(grouped.isSuccess, isTrue);
      expect(grouped.data, {
        'math': mathCount,
        'physics': physicsCount,
        'empty': 0,
      });
      expect(grouped.data!['math'], 2);
    });
  });

  group('SpacedRepetitionService closed-box guard', () {
    late SpacedRepetitionService service;

    setUp(() {
      service = SpacedRepetitionService(
        questionRepo: _ClosedBoxQuestionRepository(),
        attemptRepo: FakeAttemptRepository(),
      );
    });

    test('getQuestionsDue returns typed boxClosed instead of StateError',
        () async {
      final result = await service.getQuestionsDue(asOf: DateTime(2026, 1, 1));
      expect(result.isFailure, isTrue);
      expect(result.error, SpacedRepetitionErrorCode.boxClosed.name);
    });

    test('getPracticeQuestions returns typed boxClosed instead of StateError',
        () async {
      final result = await service.getPracticeQuestions('math');
      expect(result.isFailure, isTrue);
      expect(result.error, SpacedRepetitionErrorCode.boxClosed.name);
    });

    test('getTopicTimeDue returns typed boxClosed instead of StateError',
        () async {
      final result = await service.getTopicTimeDue('arithmetic');
      expect(result.isFailure, isTrue);
      expect(result.error, SpacedRepetitionErrorCode.boxClosed.name);
    });

    test('getSubjectDueCount returns typed boxClosed instead of StateError',
        () async {
      final result = await service.getSubjectDueCount('math');
      expect(result.isFailure, isTrue);
      expect(result.error, SpacedRepetitionErrorCode.boxClosed.name);
    });

    test('getPracticeCountsBySubject returns typed boxClosed (#2673)',
        () async {
      final result = await service.getPracticeCountsBySubject(['math']);
      expect(result.isFailure, isTrue);
      expect(result.error, SpacedRepetitionErrorCode.boxClosed.name);
    });
  });
}

class _FailingSpacedRepetitionService extends SpacedRepetitionService {
  _FailingSpacedRepetitionService({
    required super.questionRepo,
    required super.attemptRepo,
  });

  @override
  Future<Result<List<Question>>> getQuestionsDueForReview({DateTime? asOf}) async {
    return Result.failure('inner failure');
  }
}

