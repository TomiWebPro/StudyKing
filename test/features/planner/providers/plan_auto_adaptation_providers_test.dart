import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/features/planner/providers/plan_auto_adaptation_providers.dart';
import 'package:studyking/features/planner/services/plan_auto_adaptation_service.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider, spacedRepetitionServiceProvider;
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';

class _FakeAutoService extends PlanAutoAdaptationService {
  int buildCalls = 0;

  _FakeAutoService() : super();

  @override
  Future<Result<PlanAutoProposal?>> buildProposal({
    deviation,
    int missedMinutes = 0,
    int missedLessonsCount = 0,
    int? daysSinceLastActivity,
  }) async {
    buildCalls++;
    return Result.success(const PlanAutoProposal(
      kind: PlanAutoProposalKind.redistribute,
      missedMinutes: 60,
      missedDays: 0,
      strategy: 'days:3',
      reasonCode: 'missedWorkload',
    ));
  }
}

class _FailingMasteryService extends MasteryGraphService {
  _FailingMasteryService() : super();

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(
    String studentId,
  ) async {
    return Result.failure('mastery fetch failed');
  }
}

class _EmptySpacedRepetitionService extends SpacedRepetitionService {
  _EmptySpacedRepetitionService()
      : super(
          questionRepo: QuestionRepository(),
          attemptRepo: AttemptRepository(),
        );

  @override
  Future<Result<List<Question>>> getQuestionsDueForReview({
    DateTime? asOf,
  }) async {
    return Result.success(const []);
  }
}

class _EmptyTopicRepository extends TopicRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getAll() async => Result.success(const []);
}

void main() {
  group('planAutoProposalProvider', () {
    test('uses the overridden adaptation service (wiring)', () async {
      final fake = _FakeAutoService();
      final container = ProviderContainer(
        overrides: [
          planAutoAdaptationServiceProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(container.dispose);

      final staged = await container.read(planAutoProposalProvider.future);
      expect(staged, isNotNull);
      expect(staged!.proposal.kind, PlanAutoProposalKind.redistribute);
      // Behavioral: the downstream provider actually called the fake.
      expect(fake.buildCalls, greaterThanOrEqualTo(1));
    });

    test('dismissed proposal stays hidden', () async {
      final fake = _FakeAutoService();
      final container = ProviderContainer(
        overrides: [
          planAutoAdaptationServiceProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(container.dispose);

      final staged = await container.read(planAutoProposalProvider.future);
      expect(staged, isNotNull);
      container.read(dismissedAutoProposalProvider.notifier).state =
          staged!.proposal.fingerprint;
      container.invalidate(planAutoProposalProvider);
      final afterDismiss =
          await container.read(planAutoProposalProvider.future);
      expect(afterDismiss, isNull);
    });

    test('same instance is returned (singleton)', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final first = container.read(planAutoAdaptationServiceProvider);
      final second = container.read(planAutoAdaptationServiceProvider);
      expect(identical(first, second), isTrue);
    });
  });

  group('plannerRemainingLessonsProvider', () {
    test('falls back to zero estimate when mastery fails', () async {
      final container = ProviderContainer(
        overrides: [
          masteryGraphServiceProvider
              .overrideWithValue(_FailingMasteryService()),
          spacedRepetitionServiceProvider
              .overrideWithValue(_EmptySpacedRepetitionService()),
          topicRepositoryProvider.overrideWithValue(_EmptyTopicRepository()),
        ],
      );
      addTearDown(container.dispose);

      final estimate = await container.read(
        plannerRemainingLessonsProvider('student-1').future,
      );
      expect(estimate.lessonsRemaining, 0);
      expect(estimate.masteryProgress, 0.0);
    });
  });
}
