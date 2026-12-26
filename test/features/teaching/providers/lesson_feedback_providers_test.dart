import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/features/teaching/data/models/lesson_feedback_model.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_feedback_repository.dart';
import 'package:studyking/features/teaching/providers/lesson_feedback_providers.dart';

class _FakeRepo extends LessonFeedbackRepository {
  final List<LessonFeedbackModel> _store = [];
  bool failReported = false;
  bool failAll = false;

  @override
  Future<Result<List<LessonFeedbackModel>>> getReported() async {
    if (failReported) return Result.failure('reported read failed');
    return Result.success(
        _store.where((f) => f.reportedIncorrect).toList());
  }

  @override
  Future<Result<List<LessonFeedbackModel>>> getReportedByStudent(
      String studentId) async {
    if (failReported) return Result.failure('reported read failed');
    return Result.success(_store
        .where((f) => f.reportedIncorrect && f.studentId == studentId)
        .toList());
  }

  @override
  Future<Result<List<LessonFeedbackModel>>> getByStudent(
      String studentId) async {
    if (failAll) return Result.failure('all read failed');
    return Result.success(
        _store.where((f) => f.studentId == studentId).toList());
  }

  @override
  Future<Result<List<LessonFeedbackModel>>> getAll() async {
    if (failAll) return Result.failure('all read failed');
    return Result.success(List.of(_store));
  }

  void add(LessonFeedbackModel f) => _store.add(f);
}

class _FailingRepo extends LessonFeedbackRepository {
  @override
  Future<Result<List<LessonFeedbackModel>>> getReported() async {
    return Result.failure('boom', errorKind: ResultErrorKind.timeout);
  }

  @override
  Future<Result<List<LessonFeedbackModel>>> getReportedByStudent(
      String studentId) async {
    return Result.failure('boom', errorKind: ResultErrorKind.timeout);
  }
}

void main() {
  group('lesson feedback providers', () {
    test('lessonFeedbackRepositoryProvider returns a repository instance', () {
      final container = ProviderContainer();
      final repo = container.read(lessonFeedbackRepositoryProvider);
      expect(repo, isA<LessonFeedbackRepository>());
      container.dispose();
    });

    test('reportedLessonFeedbackProvider surfaces reported feedback '
        '(dependency wiring via override)', () async {
      final fake = _FakeRepo();
      fake.add(LessonFeedbackModel(
        id: 'r1',
        studentId: 's1',
        targetType: 'explanation',
        reportedIncorrect: true,
      ));
      fake.add(LessonFeedbackModel(
        id: 'r2',
        studentId: 's1',
        targetType: 'explanation',
        reportedIncorrect: false,
      ));

      final container = ProviderContainer(
        overrides: [
          lessonFeedbackRepositoryProvider.overrideWithValue(fake),
          studentIdValueProvider.overrideWithValue('s1'),
        ],
      );

      final reported =
          await container.read(reportedLessonFeedbackProvider.future);
      expect(reported, hasLength(1));
      expect(reported.first.id, 'r1');
      container.dispose();
    });

    test('reportedLessonFeedbackProvider only lists the active student '
        '(#2818)', () async {
      final fake = _FakeRepo();
      fake.add(LessonFeedbackModel(
        id: 'mine',
        studentId: 's1',
        targetType: 'explanation',
        reportedIncorrect: true,
      ));
      fake.add(LessonFeedbackModel(
        id: 'theirs',
        studentId: 's2',
        targetType: 'explanation',
        reportedIncorrect: true,
      ));

      final container = ProviderContainer(
        overrides: [
          lessonFeedbackRepositoryProvider.overrideWithValue(fake),
          studentIdValueProvider.overrideWithValue('s1'),
        ],
      );

      final reported =
          await container.read(reportedLessonFeedbackProvider.future);
      expect(reported.map((f) => f.id), ['mine']);
      container.dispose();
    });

    test('lessonFeedbackNeedsReviewProvider only lists the active student '
        '(#2818)', () async {
      final fake = _FakeRepo();
      fake.add(LessonFeedbackModel(
        id: 'mine-reported',
        studentId: 's1',
        targetType: 'explanation',
        reportedIncorrect: true,
      ));
      fake.add(LessonFeedbackModel(
        id: 'theirs-reported',
        studentId: 's2',
        targetType: 'explanation',
        reportedIncorrect: true,
      ));
      fake.add(LessonFeedbackModel(
        id: 'mine-low',
        studentId: 's1',
        targetType: 'lesson',
        starRating: 1,
      ));
      fake.add(LessonFeedbackModel(
        id: 'theirs-low',
        studentId: 's2',
        targetType: 'lesson',
        starRating: 1,
      ));

      final container = ProviderContainer(
        overrides: [
          lessonFeedbackRepositoryProvider.overrideWithValue(fake),
          studentIdValueProvider.overrideWithValue('s1'),
        ],
      );

      final needsReview =
          await container.read(lessonFeedbackNeedsReviewProvider.future);
      expect(needsReview.map((f) => f.id).toSet(),
          {'mine-reported', 'mine-low'});
      container.dispose();
    });

    test('reportedLessonFeedbackProvider propagates a failed read as an '
        'error instead of an empty list', () async {
      final failing = _FailingRepo();
      final container = ProviderContainer(
        overrides: [
          lessonFeedbackRepositoryProvider.overrideWithValue(failing),
          studentIdValueProvider.overrideWithValue('s1'),
        ],
      );
      await expectLater(
        container.read(reportedLessonFeedbackProvider.future),
        throwsA(
          isA<ResultReadError>()
              .having((e) => e.message, 'message', 'boom')
              .having((e) => e.errorKind, 'errorKind',
                  ResultErrorKind.timeout),
        ),
      );
      expect(container.read(reportedLessonFeedbackProvider).hasError, isTrue);
      container.dispose();
    });

    test('lessonFeedbackNeedsReviewProvider merges reported and low-rated '
        'feedback', () async {
      final fake = _FakeRepo();
      fake.add(LessonFeedbackModel(
        id: 'r1',
        studentId: 's1',
        targetType: 'explanation',
        reportedIncorrect: true,
        starRating: 4,
      ));
      fake.add(LessonFeedbackModel(
        id: 'l1',
        studentId: 's1',
        targetType: 'lesson',
        starRating: 2,
      ));
      fake.add(LessonFeedbackModel(
        id: 'ok1',
        studentId: 's1',
        targetType: 'lesson',
        starRating: 5,
      ));

      final container = ProviderContainer(
        overrides: [
          lessonFeedbackRepositoryProvider.overrideWithValue(fake),
          studentIdValueProvider.overrideWithValue('s1'),
        ],
      );

      final merged =
          await container.read(lessonFeedbackNeedsReviewProvider.future);
      expect(merged.map((f) => f.id), containsAll(['r1', 'l1']));
      expect(merged.map((f) => f.id), isNot(contains('ok1')));
      container.dispose();
    });

    test('lessonFeedbackNeedsReviewProvider propagates a failed reported '
        'read as an error', () async {
      final fake = _FakeRepo()..failReported = true;
      final container = ProviderContainer(
        overrides: [
          lessonFeedbackRepositoryProvider.overrideWithValue(fake),
          studentIdValueProvider.overrideWithValue('s1'),
        ],
      );
      await expectLater(
        container.read(lessonFeedbackNeedsReviewProvider.future),
        throwsA(isA<StateError>()),
      );
      expect(
        container.read(lessonFeedbackNeedsReviewProvider).hasError,
        isTrue,
      );
      container.dispose();
    });

    test('lessonFeedbackNeedsReviewProvider propagates a failed full read '
        'as an error', () async {
      final fake = _FakeRepo()..failAll = true;
      final container = ProviderContainer(
        overrides: [
          lessonFeedbackRepositoryProvider.overrideWithValue(fake),
          studentIdValueProvider.overrideWithValue('s1'),
        ],
      );
      await expectLater(
        container.read(lessonFeedbackNeedsReviewProvider.future),
        throwsA(isA<StateError>()),
      );
      container.dispose();
    });
  });
}
