import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/features/planner/services/mastery_remaining_lessons_estimator.dart';
import 'package:studyking/features/dashboard/providers/dashboard_data_providers.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show attemptRepositoryProvider, masteryGraphServiceProvider, spacedRepetitionServiceProvider;
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart'
    show topicRepositoryProvider;

class FakeMasteryGraphService extends MasteryGraphService {
  final List<MasteryState> states;
  final List<QuestionMasteryState> dueQuestions;
  final bool throwOnMastery;

  FakeMasteryGraphService(
    this.states,
    this.dueQuestions, {
    this.throwOnMastery = false,
  }) : super();

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) {
    if (throwOnMastery) throw Exception('mastery read failed');
    return Future.value(Result.success(states));
  }

  @override
  Future<Result<List<QuestionMasteryState>>> getQuestionsDueForReview(
    String studentId, {
    DateTime? asOf,
  }) =>
      Future.value(Result.success(dueQuestions));
}

class FailingMasteryGraphService extends MasteryGraphService {
  FailingMasteryGraphService() : super();

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) =>
      Future.value(Result.failure('mastery read failed'));
}

class FakeSpacedRepetitionService extends SpacedRepetitionService {
  final List<Question> dueQuestions;

  FakeSpacedRepetitionService(this.dueQuestions)
      : super(
          questionRepo: QuestionRepository(),
          attemptRepo: AttemptRepository(),
        );

  @override
  Future<Result<List<Question>>> getQuestionsDueForReview({DateTime? asOf}) =>
      Future.value(Result.success(dueQuestions));
}

class FakeAttemptsRepository extends AttemptRepository {
  final List<StudentAttempt> attempts;

  FakeAttemptsRepository(this.attempts);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async =>
      Result.success(
        attempts.where((a) => a.studentId == studentId).toList(),
      );
}

class FakeTopicRepository extends TopicRepository {
  final int topicCount;

  FakeTopicRepository(this.topicCount);

  @override
  Future<Result<List<Topic>>> getAll() => Future.value(Result.success(
        List.generate(
          topicCount,
          (i) => Topic(
            id: 'topic-$i',
            subjectId: 'sub1',
            title: 'Topic $i',
            description: '',
            syllabusText: '',
          ),
        ),
      ));

  @override
  Future<Result<void>> init() => Future.value(Result.success(null));
}

void main() {
  group('dashboardMasteryRemainingLessonsProvider', () {
    test('computes remaining lessons from injected mastery + due signals',
        () async {
      final state = MasteryState(
        studentId: 's1',
        topicId: 't1',
        masteryLevel: MasteryLevel.developing,
        accuracy: 0.5,
        lastAttempt: DateTime.now(),
        lastUpdated: DateTime.now(),
      );
      final dueQuestion = Question(
        id: 'q1',
        text: 'q',
        type: QuestionType.singleChoice,
        subjectId: 'sub1',
        topicId: 't1',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final container = ProviderContainer(overrides: [
        dashboardInitProvider.overrideWith((ref) => Future.value()),
        masteryGraphServiceProvider
            .overrideWith((ref) => FakeMasteryGraphService([state], [])),
        spacedRepetitionServiceProvider
            .overrideWith((ref) => FakeSpacedRepetitionService([dueQuestion])),
        topicRepositoryProvider.overrideWith((ref) => FakeTopicRepository(3)),
      ]);

      final estimate =
          await container.read(dashboardMasteryRemainingLessonsProvider('s1').future);

      // developing base = 8; low accuracy (0.5) adds 2; due question t1 adds
      // ceil(1/5)=1 -> 11 for the covered topic. 1 of 3 topics covered ->
      // 2 uncovered novice topics * 16 = 32. Total = 11 + 32 = 43.
      expect(estimate.lessonsRemaining, 43);
      expect(estimate.masteryProgress, greaterThan(0.0));
      container.dispose();
    });

    test('returns zero lessons when no mastery and no syllabus topics',
        () async {
      final container = ProviderContainer(overrides: [
        dashboardInitProvider.overrideWith((ref) => Future.value()),
        masteryGraphServiceProvider
            .overrideWith((ref) => FakeMasteryGraphService([], [])),
        spacedRepetitionServiceProvider
            .overrideWith((ref) => FakeSpacedRepetitionService([])),
        topicRepositoryProvider.overrideWith((ref) => FakeTopicRepository(0)),
      ]);

      final estimate =
          await container.read(dashboardMasteryRemainingLessonsProvider('s1').future);
      expect(estimate.lessonsRemaining, 0);
      container.dispose();
    });

    test('propagates a mastery read failure as an async error, not a zero '
        'estimate', () async {
      final container = ProviderContainer(overrides: [
        dashboardInitProvider.overrideWith((ref) => Future.value()),
        masteryGraphServiceProvider
            .overrideWith((ref) => FailingMasteryGraphService()),
        spacedRepetitionServiceProvider
            .overrideWith((ref) => FakeSpacedRepetitionService([])),
        topicRepositoryProvider.overrideWith((ref) => FakeTopicRepository(0)),
      ]);


      final provider = dashboardMasteryRemainingLessonsProvider('s1');
      await expectLater(
        container.read(provider.future),
        throwsA(isA<StateError>()),
      );
      expect(container.read(provider).hasError, isTrue);
      expect(container.read(provider).hasValue, isFalse);
      container.dispose();
    });

    test('lesson duration changes the due-question conversion at a fixed pace',
        () async {
      final now = DateTime.now();
      final state = MasteryState(
        studentId: 's1',
        topicId: 't1',
        masteryLevel: MasteryLevel.developing,
        accuracy: 0.5,
        lastAttempt: now,
        lastUpdated: now,
      );
      final dueQuestions = [
        for (var i = 0; i < 40; i++)
          Question(
            id: 'q$i',
            text: 'q',
            type: QuestionType.singleChoice,
            subjectId: 'sub1',
            topicId: 't1',
            createdAt: now,
            updatedAt: now,
          ),
      ];
      final attempts = [
        for (var i = 0; i < 12; i++)
          StudentAttempt(
            id: 'a$i',
            studentId: 's1',
            questionId: 'q$i',
            subjectId: 'sub1',
            timeSpentMs: 60 * 1000,
            timestamp: now,
          ),
      ];

      Future<RemainingLessonsEstimate> estimateFor(int duration) {
        final container = ProviderContainer(overrides: [
          dashboardInitProvider.overrideWith((ref) => Future.value()),
          masteryGraphServiceProvider
              .overrideWith((ref) => FakeMasteryGraphService([state], [])),
          spacedRepetitionServiceProvider
              .overrideWith((ref) => FakeSpacedRepetitionService(dueQuestions)),
          topicRepositoryProvider.overrideWith((ref) => FakeTopicRepository(1)),
          attemptRepositoryProvider
              .overrideWith((ref) => FakeAttemptsRepository(attempts)),
          dashboardLessonDurationProvider.overrideWithValue(duration),
        ]);
        addTearDown(container.dispose);
        return container
            .read(dashboardMasteryRemainingLessonsProvider('s1').future);
      }

      final short = await estimateFor(15);
      final long = await estimateFor(60);

      // developing base 8 + low accuracy 2 + due questions:
      // 15 min / 1 min per question = 15 per lesson -> ceil(40/15) = 3;
      // 60 min -> 60 per lesson -> ceil(40/60) = 1.
      expect(short.lessonsRemaining, 13);
      expect(long.lessonsRemaining, 11);
      expect(short.lessonsRemaining, greaterThan(long.lessonsRemaining));
      expect(short.paceIsAssumed, isFalse);
      expect(short.paceSampleSize, 12);
    });

    test('flags the assumed pace for a new learner', () async {
      final now = DateTime.now();
      final state = MasteryState(
        studentId: 's1',
        topicId: 't1',
        masteryLevel: MasteryLevel.developing,
        lastAttempt: now,
        lastUpdated: now,
      );
      final container = ProviderContainer(overrides: [
        dashboardInitProvider.overrideWith((ref) => Future.value()),
        masteryGraphServiceProvider
            .overrideWith((ref) => FakeMasteryGraphService([state], [])),
        spacedRepetitionServiceProvider.overrideWith(
          (ref) => FakeSpacedRepetitionService([
            Question(
              id: 'q1',
              text: 'q',
              type: QuestionType.singleChoice,
              subjectId: 'sub1',
              topicId: 't1',
              createdAt: now,
              updatedAt: now,
            ),
          ]),
        ),
        topicRepositoryProvider.overrideWith((ref) => FakeTopicRepository(1)),
        attemptRepositoryProvider
            .overrideWith((ref) => FakeAttemptsRepository([])),
        dashboardLessonDurationProvider.overrideWithValue(30),
      ]);
      addTearDown(container.dispose);

      final estimate = await container
          .read(dashboardMasteryRemainingLessonsProvider('s1').future);

      expect(estimate.paceIsAssumed, isTrue);
      expect(estimate.paceSampleSize, 0);
    });
  });
}
