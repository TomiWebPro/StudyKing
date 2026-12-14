import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/planner/providers/plan_auto_adaptation_providers.dart';
import 'package:studyking/features/planner/services/plan_auto_adaptation_service.dart';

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

class _FailingBuildService extends PlanAutoAdaptationService {
  @override
  Future<Result<PlanAutoProposal?>> buildProposal({
    deviation,
    int missedMinutes = 0,
    int missedLessonsCount = 0,
    int? daysSinceLastActivity,
  }) async {
    return Result.failure('build failed');
  }
}

class _FailingStageService extends _FakeAutoService {
  @override
  Future<Result<String>> stageProposal(PlanAutoProposal proposal) async {
    return Result.failure('stage failed');
  }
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

    test('returns null when building the proposal fails', () async {
      final container = ProviderContainer(
        overrides: [
          planAutoAdaptationServiceProvider
              .overrideWithValue(_FailingBuildService()),
        ],
      );
      addTearDown(container.dispose);

      final staged = await container.read(planAutoProposalProvider.future);
      expect(staged, isNull);
    });

    test('returns null when staging the proposal fails', () async {
      final container = ProviderContainer(
        overrides: [
          planAutoAdaptationServiceProvider
              .overrideWithValue(_FailingStageService()),
        ],
      );
      addTearDown(container.dispose);

      final staged = await container.read(planAutoProposalProvider.future);
      expect(staged, isNull);
    });

    test('same instance is returned (singleton)', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final first = container.read(planAutoAdaptationServiceProvider);
      final second = container.read(planAutoAdaptationServiceProvider);
      expect(identical(first, second), isTrue);
    });
  });
}
