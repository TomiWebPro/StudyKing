import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/services/flashcard_review_service.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';

class _FakeFlashcardRepository extends FlashcardRepository {
  final Map<String, Flashcard> _storage = {};

  /// When non-null, [save] fails with this error without persisting,
  /// simulating a failed Hive write (e.g. box not open / disk full).
  String? saveFailure;

  /// When true, [save] fails with a null error, simulating a repository
  /// that reports failure without a cause.
  bool saveFailsWithNullError = false;

  /// When non-null, [get] fails with this error, simulating an
  /// unreadable deck (e.g. box not open).
  String? getFailure;

  /// When non-null, [getAll] fails with this error without returning cards,
  /// simulating an unavailable deck (e.g. box not open).
  String? getAllFailure;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Flashcard>>> getAll() async {
    if (getAllFailure != null) {
      return Result.failure(getAllFailure);
    }
    return Result.success(_storage.values.toList());
  }

  @override
  Future<Result<Flashcard?>> get(String id) async {
    if (getFailure != null) {
      return Result.failure(getFailure);
    }
    return Result.success(_storage[id]);
  }

  @override
  Future<Result<void>> save(String key, Flashcard item) async {
    if (saveFailsWithNullError) {
      return Result.failure(null);
    }
    if (saveFailure != null) {
      return Result.failure(saveFailure);
    }
    _storage[key] = item;
    return Result.success(null);
  }

  @override
  Future<Result<void>> create(Flashcard flashcard) async {
    _storage[flashcard.id] = flashcard;
    return Result.success(null);
  }

  @override
  Future<Result<List<Flashcard>>> getBySource(String sourceId) async {
    return Result.success(
      _storage.values.where((f) => f.sourceId == sourceId).toList(),
    );
  }

  @override
  Future<Result<List<Flashcard>>> getByTopic(String topicId) async {
    return Result.success(
      _storage.values.where((f) => f.topicId == topicId).toList(),
    );
  }

  @override
  Future<Result<List<Flashcard>>> getBySubject(String subjectId) async {
    return Result.success(
      _storage.values.where((f) => f.subjectId == subjectId).toList(),
    );
  }

  @override
  Future<Result<List<Flashcard>>> getDueForReview({DateTime? asOf}) async {
    final reviewDate = asOf ?? DateTime.now();
    return Result.success(
      _storage.values.where((f) {
        final nextReview = f.nextReview;
        return nextReview == null || nextReview.isBefore(reviewDate);
      }).toList(),
    );
  }
}

Flashcard _createFlashcard({
  String id = 'fc_1',
  String sourceId = 'src_1',
  String topicId = 'topic_1',
  String subjectId = 'sub_1',
  DateTime? nextReview,
  String? srDataJson,
}) {
  final now = DateTime(2026, 7, 23);
  return Flashcard(
    id: id,
    sourceId: sourceId,
    topicId: topicId,
    subjectId: subjectId,
    front: 'What is $id?',
    back: 'Answer for $id',
    createdAt: now,
    updatedAt: now,
    nextReview: nextReview,
    srDataJson: srDataJson,
  );
}

class _MasteryCall {
  final String studentId;
  final String topicId;
  final String? subjectId;
  final bool isCorrect;
  final int confidence;
  final int timeSpentMs;

  const _MasteryCall({
    required this.studentId,
    required this.topicId,
    required this.subjectId,
    required this.isCorrect,
    required this.confidence,
    required this.timeSpentMs,
  });
}

/// Hand-written fake that captures every topic-mastery write, so tests can
/// assert the flashcard review feeds the shared mastery graph.
class _FakeMasteryService extends MasteryGraphService {
  final List<_MasteryCall> calls = [];
  bool shouldFail = false;

  @override
  Future<Result<void>> recordTopicAttempt({
    required String studentId,
    required String topicId,
    required bool isCorrect,
    required int confidence,
    required int timeSpentMs,
    String? subtopicId,
    String? subjectId,
  }) async {
    calls.add(_MasteryCall(
      studentId: studentId,
      topicId: topicId,
      subjectId: subjectId,
      isCorrect: isCorrect,
      confidence: confidence,
      timeSpentMs: timeSpentMs,
    ));
    if (shouldFail) return Result.failure('mastery write failed');
    return Result.success(null);
  }
}

class _FakeSessionRepository extends SessionRepository {
  final Map<String, Session> saved = {};
  bool shouldFail = false;

  @override
  Future<Result<void>> save(String key, Session session) async {
    if (shouldFail) return Result.failure('session save failed');
    saved[key] = session;
    return Result.success(null);
  }
}

class _FakeStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.success('student-1');
}

class _CountingEngine extends SpacedRepetitionEngine {
  int scheduleCalls = 0;

  @override
  SM2Result scheduleReview({
    required String questionId,
    required int grade,
    QuestionSRData? currentData,
    DateTime? now,
  }) {
    scheduleCalls++;
    return super.scheduleReview(
      questionId: questionId,
      grade: grade,
      currentData: currentData,
      now: now,
    );
  }
}

class _FixedClock implements Clock {
  DateTime _now;
  _FixedClock(this._now);

  @override
  DateTime now() => _now;

  void advance(Duration d) => _now = _now.add(d);
}

void main() {
  group('FlashcardReviewService', () {
    late _FakeFlashcardRepository repo;
    late _FakeMasteryService masteryService;
    late _FakeSessionRepository sessionRepo;
    late _CountingEngine engine;
    late _FixedClock clock;
    late FlashcardReviewService service;

    setUp(() {
      repo = _FakeFlashcardRepository();
      masteryService = _FakeMasteryService();
      sessionRepo = _FakeSessionRepository();
      engine = _CountingEngine();
      clock = _FixedClock(DateTime(2026, 7, 23, 12));
      service = FlashcardReviewService(
        flashcardRepository: repo,
        srEngine: engine,
        masteryService: masteryService,
        sessionRepository: sessionRepo,
        studentIdService: _FakeStudentIdService(),
        clock: clock,
      );
    });

    group('getDueFlashcards', () {
      test('returns all flashcards when none have nextReview', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        await repo.create(_createFlashcard(id: 'fc_2'));

        final result = await service.getDueFlashcards();
        expect(result.isSuccess, isTrue);
        expect(result.data?.length, 2);
      });

      test('returns only due flashcards', () async {
        await repo.create(
          _createFlashcard(id: 'fc_1', nextReview: DateTime(2020, 1, 1)),
        );
        await repo.create(
          _createFlashcard(id: 'fc_2', nextReview: DateTime(2099, 1, 1)),
        );

        final result = await service.getDueFlashcards(
          asOf: DateTime(2026, 7, 23),
        );
        expect(result.isSuccess, isTrue);
        expect(result.data?.length, 1);
        expect(result.data?.first.id, 'fc_1');
      });

      test('filters by subjectId', () async {
        await repo.create(_createFlashcard(id: 'fc_1', subjectId: 'sub_1'));
        await repo.create(_createFlashcard(id: 'fc_2', subjectId: 'sub_2'));

        final result = await service.getDueFlashcards(subjectId: 'sub_1');
        expect(result.data?.length, 1);
        expect(result.data?.first.subjectId, 'sub_1');
      });

      test('filters by topicId', () async {
        await repo.create(_createFlashcard(id: 'fc_1', topicId: 't_1'));
        await repo.create(_createFlashcard(id: 'fc_2', topicId: 't_2'));

        final result = await service.getDueFlashcards(topicId: 't_1');
        expect(result.data?.length, 1);
        expect(result.data?.first.topicId, 't_1');
      });

      test('sorts by nextReview ascending', () async {
        await repo.create(
          _createFlashcard(id: 'fc_1', nextReview: DateTime(2026, 8, 1)),
        );
        await repo.create(
          _createFlashcard(id: 'fc_2', nextReview: DateTime(2026, 7, 1)),
        );

        final result = await service.getDueFlashcards(
          asOf: DateTime(2026, 9, 1),
        );
        expect(result.data?.first.id, 'fc_2');
        expect(result.data?.last.id, 'fc_1');
      });

      test(
        'propagates a deck read failure instead of reporting no cards due',
        () async {
          repo.getAllFailure = 'Failed to open flashcards box';

          final result = await service.getDueFlashcards();

          expect(result.isFailure, isTrue);
          expect(result.error, contains('box'));
          expect(
            result.data,
            isNull,
            reason: 'a broken deck must not look like an empty deck',
          );
        },
      );
    });

    group('recordReview', () {
      test('updates SR data and nextReview on flashcard', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));

        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 4,
        );
        expect(result.isSuccess, isTrue);

        final updated = (await repo.get('fc_1')).data!;
        expect(updated.nextReview, isNotNull);
        expect(updated.nextReview!.isAfter(clock.now()), isTrue);
        expect(updated.srDataJson, isNotNull);
      });

      test('uses the injected shared SM-2 engine', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));

        await service.recordReview(flashcardId: 'fc_1', grade: 4);

        expect(engine.scheduleCalls, 1);
      });

      test('feeds the review into topic mastery (weak-area input)', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));

        await service.recordReview(
          flashcardId: 'fc_1',
          grade: 4,
          timeSpentMs: 12000,
        );

        expect(masteryService.calls, hasLength(1));
        final call = masteryService.calls.single;
        expect(call.studentId, 'student-1');
        expect(call.topicId, 'topic_1');
        expect(call.subjectId, 'sub_1');
        expect(call.isCorrect, isTrue);
        expect(call.confidence, 4);
        expect(call.timeSpentMs, 12000);
      });

      test('records a failed recall as an incorrect mastery attempt',
          () async {
        await repo.create(_createFlashcard(id: 'fc_1'));

        await service.recordReview(flashcardId: 'fc_1', grade: 0);

        final call = masteryService.calls.single;
        expect(call.isCorrect, isFalse);
        expect(call.confidence, 1, reason: 'grade 0 clamps to the 1-5 scale');
      });

      test('writes a completed study session with the review duration',
          () async {
        await repo.create(_createFlashcard(id: 'fc_1'));

        await service.recordReview(
          flashcardId: 'fc_1',
          grade: 4,
          timeSpentMs: 30000,
        );

        expect(sessionRepo.saved, hasLength(1));
        final session = sessionRepo.saved.values.single;
        expect(session.studentId, 'student-1');
        expect(session.subjectId, 'sub_1');
        expect(session.topicId, 'topic_1');
        expect(session.actualDurationMs, 30000);
        expect(session.questionsAnswered, 1);
        expect(session.correctAnswers, 1);
        expect(session.completed, isTrue);
        expect(session.type, SessionType.practice);
      });

      test('counts a failed recall as an unanswered-correctly session',
          () async {
        await repo.create(_createFlashcard(id: 'fc_1'));

        await service.recordReview(flashcardId: 'fc_1', grade: 1);

        expect(sessionRepo.saved.values.single.correctAnswers, 0);
      });

      test('no longer writes the legacy write-only card mastery field',
          () async {
        await repo.create(_createFlashcard(id: 'fc_1'));

        await service.recordReview(flashcardId: 'fc_1', grade: 5);

        final updated = (await repo.get('fc_1')).data!;
        expect(updated.mastery, 0.0);
        expect(
          masteryService.calls,
          hasLength(1),
          reason: 'mastery now lives in the mastery graph, not on the card',
        );
      });

      test('a failed mastery write does not fail the persisted review',
          () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        masteryService.shouldFail = true;

        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 4,
        );

        expect(result.isSuccess, isTrue);
        expect((await repo.get('fc_1')).data!.nextReview, isNotNull);
      });

      test('a failed session write does not fail the persisted review',
          () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        sessionRepo.shouldFail = true;

        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 4,
        );

        expect(result.isSuccess, isTrue);
        expect((await repo.get('fc_1')).data!.nextReview, isNotNull);
      });

      test('returns failure for non-existent flashcard', () async {
        final result = await service.recordReview(
          flashcardId: 'none',
          grade: 3,
        );
        expect(result.isFailure, isTrue);
      });

      test(
        'propagates save failure instead of masking it as success',
        () async {
          await repo.create(_createFlashcard(id: 'fc_1'));
          repo.saveFailure = 'Failed to put: box not open';

          final result = await service.recordReview(
            flashcardId: 'fc_1',
            grade: 4,
          );

          expect(result.isFailure, isTrue);
          expect(result.error, contains('box not open'));
        },
      );

      test('does not persist SR state when the save fails', () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        final before = (await repo.get('fc_1')).data!;

        repo.saveFailure = 'Failed to put: disk full';
        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 5,
        );

        expect(result.isFailure, isTrue);
        final after = (await repo.get('fc_1')).data!;
        expect(after.nextReview, before.nextReview);
        expect(after.srDataJson, before.srDataJson);
        expect(after.mastery, before.mastery);
      });

      test('preserves the existing review log and appends the new entry',
          () async {
        final seededAt = DateTime(2026, 7, 17);
        final seedEntry = ReviewLogEntry(
          questionId: 'fc_1',
          timestamp: seededAt,
          grade: 4,
          easeFactor: 2.5,
          interval: const Duration(days: 6),
          nextReview: seededAt.add(const Duration(days: 6)),
        );
        final seedData = QuestionSRData(
          repetitions: 1,
          easeFactor: 2.5,
          previousInterval: const Duration(days: 6),
          lastReview: seededAt,
          reviewLog: [seedEntry],
        );
        await repo.create(
          _createFlashcard(
            id: 'fc_1',
            srDataJson: jsonEncode(seedData.toJson()),
          ),
        );

        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 5,
        );
        expect(result.isSuccess, isTrue);

        final updated = (await repo.get('fc_1')).data!;
        final reloaded = QuestionSRData.fromJson(
          jsonDecode(updated.srDataJson!) as Map<String, dynamic>,
        );
        expect(reloaded.reviewLog, hasLength(2));
        expect(reloaded.reviewLog.first.grade, 4);
        expect(reloaded.reviewLog.first.timestamp, seededAt);
        expect(reloaded.reviewLog.last.grade, 5);
      });

      test('loads a legacy payload without a log as an empty log', () async {
        await repo.create(
          _createFlashcard(
            id: 'fc_1',
            srDataJson: '{"r":1,"ef":2.5,"pi":86400000,"lr":1750000000000}',
          ),
        );

        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 4,
        );
        expect(result.isSuccess, isTrue);

        final updated = (await repo.get('fc_1')).data!;
        final reloaded = QuestionSRData.fromJson(
          jsonDecode(updated.srDataJson!) as Map<String, dynamic>,
        );
        expect(reloaded.repetitions, greaterThanOrEqualTo(1));
        expect(reloaded.reviewLog, hasLength(1));
      });

      test('surfaces the repository error when the read fails', () async {
        repo.getFailure = 'flashcards box not open';

        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 4,
        );

        expect(result.isFailure, isTrue);
        expect(result.error, contains('box not open'));
      });

      test('returns a failure instead of throwing on a null-error save failure',
          () async {
        await repo.create(_createFlashcard(id: 'fc_1'));
        repo.saveFailsWithNullError = true;

        final result = await service.recordReview(
          flashcardId: 'fc_1',
          grade: 4,
        );

        expect(result.isFailure, isTrue);
        expect(result.error, isNotNull);
      });
    });

    group('getDueCount', () {
      test('returns correct count', () async {
        await repo.create(
          _createFlashcard(
            id: 'fc_1',
            subjectId: 'sub_1',
            nextReview: DateTime(2020, 1, 1),
          ),
        );
        await repo.create(
          _createFlashcard(
            id: 'fc_2',
            subjectId: 'sub_1',
            nextReview: DateTime(2099, 1, 1),
          ),
        );

        final result = await service.getDueCount(subjectId: 'sub_1');
        expect(result.isSuccess, isTrue);
        expect(result.data, 1);
      });

      test('returns zero when no due flashcards', () async {
        final result = await service.getDueCount(subjectId: 'empty');
        expect(result.data, 0);
      });
    });
  });
}
