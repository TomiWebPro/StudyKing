import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/features/teaching/data/models/lesson_feedback_model.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_feedback_repository.dart';
import 'package:studyking/features/teaching/providers/lesson_feedback_providers.dart';

class _FakeRepo extends LessonFeedbackRepository {
  final List<LessonFeedbackModel> _store = [];

  @override
  Future<Result<List<LessonFeedbackModel>>> getReported() async {
    return Result.success(
        _store.where((f) => f.reportedIncorrect).toList());
  }

  @override
  Future<Result<List<LessonFeedbackModel>>> getReportedByStudent(
      String studentId) async {
    return Result.success(_store
        .where((f) => f.reportedIncorrect && f.studentId == studentId)
        .toList());
  }

  @override
  Future<Result<List<LessonFeedbackModel>>> getByStudent(
      String studentId) async {
    return Result.success(
        _store.where((f) => f.studentId == studentId).toList());
  }

  void add(LessonFeedbackModel f) => _store.add(f);
}

class _FailingRepo extends LessonFeedbackRepository {
  @override
  Future<Result<List<LessonFeedbackModel>>> getReported() async {
    return Result.failure('boom');
  }

  @override
  Future<Result<List<LessonFeedbackModel>>> getReportedByStudent(
      String studentId) async {
    return Result.failure('boom');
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

    test('reportedLessonFeedbackProvider degrades gracefully on failure',
        () async {
      final failing = _FailingRepo();
      final container = ProviderContainer(
        overrides: [
          lessonFeedbackRepositoryProvider.overrideWithValue(failing),
          studentIdValueProvider.overrideWithValue('s1'),
        ],
      );
      final reported =
          await container.read(reportedLessonFeedbackProvider.future);
      expect(reported, isEmpty);
      container.dispose();
    });
  });
}
