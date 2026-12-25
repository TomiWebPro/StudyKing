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

  void add(LessonFeedbackModel f) => _store.add(f);
}

void main() {
  group('lesson feedback providers', () {
    test('lessonFeedbackRepositoryProvider returns a repository instance',
        () async {
      final container = ProviderContainer();
      final repo = container.read(lessonFeedbackRepositoryProvider);
      expect(repo, isA<LessonFeedbackRepository>());
      container.dispose();
    });

    test('reportedLessonFeedbackProvider surfaces reported feedback (behavioral)',
        () async {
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

      final reported = await container.read(reportedLessonFeedbackProvider.future);
      expect(reported, hasLength(1));
      expect(reported.first.id, 'r1');
      container.dispose();
    });

    test('reportedLessonFeedbackProvider hides other students (#2818)',
        () async {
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

      final reported = await container.read(reportedLessonFeedbackProvider.future);
      expect(reported.map((f) => f.id), ['mine']);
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
  });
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
