import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/features/planner/services/mastery_remaining_lessons_estimator.dart';
import 'package:studyking/features/dashboard/providers/dashboard_data_providers.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart'
    show plannerServiceProvider;
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show attemptRepositoryProvider, masteryGraphServiceProvider, spacedRepetitionServiceProvider;
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart'
    show sessionRepositoryProvider;
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart'
    show topicRepositoryProvider;

class FakeMasteryGraphService extends MasteryGraphService {
  final List<MasteryState> states;
  final List<QuestionMasteryState> dueQuestions;

  FakeMasteryGraphService(this.states, this.dueQuestions) : super();

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) =>
      Future.value(Result.success(states));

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
  final List<Topic> topics;

  FakeTopicRepository(this.topics);

  @override
  Future<Result<void>> init() => Future.value(Result.success(null));

  @override
  Future<Result<List<Topic>>> getAll() =>
      Future.value(Result.success(topics));

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) =>
      Future.value(Result.success(
        topics.where((t) => t.subjectId == subjectId).toList(),
      ));
}

class FakePlannerService extends PlannerService {
  final PersonalLearningPlan? plan;

  FakePlannerService(this.plan) : super();

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async =>
      Result.success(plan);
}

class FakeSessionRepository extends SessionRepository {
  @override
  Future<Result<List<Session>>> getAll() async => Result.success(const []);
}

Topic _topic(String id, String subjectId) => Topic(
      id: id,
      subjectId: subjectId,
      title: id,
      description: '',
      syllabusText: '',
    );

PersonalLearningPlan _planWithGoals(List<SyllabusGoal> goals) =>
    PersonalLearningPlan(
      studentId: 's1',
      generatedAt: DateTime(2026, 1, 1),
      dailyPlans: const [],
      summary: PlanSummary(
        totalQuestions: 0,
        totalMinutes: 0,
        newTopics: 0,
        reviewTopics: 0,
        estimatedCoverage: 0,
        focusAreas: const [],
      ),
      recommendations: const [],
      metadata: {
        'syllabus_goals': goals.map((g) => g.toJson()).toList(),
      },
    );

void main() {
  group('dashboardMasteryRemainingLessonsProvider', () {
    test(
        'ignores topics and mastery from subjects outside the active plan '
        'syllabus', () async {
      final now = DateTime.now();
      // Mastery in the student's own syllabus (sub1) and in an unrelated
      // subject (sub2) that the student used to study.
      final ownState = MasteryState(
        studentId: 's1',
        topicId: 't1',
        masteryLevel: MasteryLevel.developing,
        accuracy: 0.5,
        lastAttempt: now,
        lastUpdated: now,
      );
      final unrelatedState = MasteryState(
        studentId: 's1',
        topicId: 'x2',
        masteryLevel: MasteryLevel.expert,
        accuracy: 0.9,
        lastAttempt: now,
        lastUpdated: now,
      );
      final dueQuestion = Question(
        id: 'q1',
        text: 'q',
        type: QuestionType.singleChoice,
        subjectId: 'sub1',
        topicId: 't1',
        createdAt: now,
        updatedAt: now,
      );

      final container = ProviderContainer(overrides: [
        dashboardInitProvider.overrideWith((ref) => Future.value()),
        masteryGraphServiceProvider.overrideWith(
          (ref) => FakeMasteryGraphService([ownState, unrelatedState], []),
        ),
        spacedRepetitionServiceProvider
            .overrideWith((ref) => FakeSpacedRepetitionService([dueQuestion])),
        sessionRepositoryProvider
            .overrideWith((ref) => FakeSessionRepository()),
        // sub1: 3 topics (the student's syllabus). sub2/sub3: 6 unrelated
        // topics that must not inflate the estimate any more (#2550).
        topicRepositoryProvider.overrideWith(
          (ref) => FakeTopicRepository([
            _topic('t1', 'sub1'),
            _topic('t2', 'sub1'),
            _topic('t3', 'sub1'),
            _topic('x1', 'sub2'),
            _topic('x2', 'sub2'),
            _topic('y1', 'sub3'),
            _topic('y2', 'sub3'),
            _topic('y3', 'sub3'),
            _topic('y4', 'sub3'),
          ]),
        ),
        plannerServiceProvider.overrideWith(
          (ref) => FakePlannerService(_planWithGoals([
            SyllabusGoal(subjectId: 'sub1', subjectTitle: 'Math'),
          ])),
        ),
      ]);

      final estimate = await container
          .read(dashboardMasteryRemainingLessonsProvider('s1').future);

      // Same arithmetic as a single-subject world: developing base = 8; low
      // accuracy (0.5) adds 2; due question t1 adds ceil(1/5)=1 -> 11 for the
      // covered topic. 2 uncovered novice topics * 16 = 32. Total = 43.
      // The sub2/sub3 topics and the sub2 mastery state are ignored.
      expect(estimate.lessonsRemaining, 43);
      expect(estimate.masteryProgress, greaterThan(0.0));
      container.dispose();
    });

    test('returns zero lessons when no plan is active', () async {
      final container = ProviderContainer(overrides: [
        dashboardInitProvider.overrideWith((ref) => Future.value()),
        masteryGraphServiceProvider
            .overrideWith((ref) => FakeMasteryGraphService([], [])),
        spacedRepetitionServiceProvider
            .overrideWith((ref) => FakeSpacedRepetitionService([])),
        sessionRepositoryProvider
            .overrideWith((ref) => FakeSessionRepository()),
        topicRepositoryProvider.overrideWith(
          (ref) => FakeTopicRepository([_topic('t1', 'sub1')]),
        ),
        plannerServiceProvider
            .overrideWith((ref) => FakePlannerService(null)),
      ]);

      final estimate = await container
          .read(dashboardMasteryRemainingLessonsProvider('s1').future);
      expect(estimate.lessonsRemaining, 0);
      expect(estimate.masteryProgress, 0.0);
      container.dispose();
    });

    test('counts syllabus topics with no mastery yet as uncovered', () async {
      final container = ProviderContainer(overrides: [
        dashboardInitProvider.overrideWith((ref) => Future.value()),
        masteryGraphServiceProvider
            .overrideWith((ref) => FakeMasteryGraphService([], [])),
        spacedRepetitionServiceProvider
            .overrideWith((ref) => FakeSpacedRepetitionService([])),
        sessionRepositoryProvider
            .overrideWith((ref) => FakeSessionRepository()),
        topicRepositoryProvider.overrideWith(
          (ref) => FakeTopicRepository([
            _topic('t1', 'sub1'),
            _topic('t2', 'sub1'),
          ]),
        ),
        plannerServiceProvider.overrideWith(
          (ref) => FakePlannerService(_planWithGoals([
            SyllabusGoal(subjectId: 'sub1', subjectTitle: 'Math'),
          ])),
        ),
      ]);

      final estimate = await container
          .read(dashboardMasteryRemainingLessonsProvider('s1').future);
      // 2 uncovered novice topics * (4 levels * 4 lessons) = 32.
      expect(estimate.lessonsRemaining, 32);
      expect(estimate.masteryProgress, 0.0);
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
        topicRepositoryProvider.overrideWith((ref) => FakeTopicRepository(const [])),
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
          topicRepositoryProvider.overrideWith(
            (ref) => FakeTopicRepository([_topic('t1', 'sub1')]),
          ),
          plannerServiceProvider.overrideWith(
            (ref) => FakePlannerService(_planWithGoals([
              SyllabusGoal(subjectId: 'sub1', subjectTitle: 'Math'),
            ])),
          ),
          sessionRepositoryProvider
              .overrideWith((ref) => FakeSessionRepository()),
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
        topicRepositoryProvider.overrideWith(
            (ref) => FakeTopicRepository([_topic('t1', 'sub1')]),
          ),
          plannerServiceProvider.overrideWith(
            (ref) => FakePlannerService(_planWithGoals([
              SyllabusGoal(subjectId: 'sub1', subjectTitle: 'Math'),
            ])),
          ),
          sessionRepositoryProvider
              .overrideWith((ref) => FakeSessionRepository()),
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
