import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/planner/services/plan_auto_adaptation_service.dart';

class _FakeClock implements Clock {
  DateTime nowValue;
  _FakeClock(this.nowValue);

  @override
  DateTime now() => nowValue;
}

class _ThrowingClock implements Clock {
  @override
  DateTime now() => throw Exception('clock exploded');
}

class _ThrowingGate extends ConfirmationGate {
  @override
  String propose(Map<String, dynamic> args) => throw Exception('gate exploded');

  @override
  bool consume(String token, Map<String, dynamic> args) =>
      throw Exception('gate exploded');
}

void main() {
  group('PlanAutoAdaptationService.buildProposal', () {
    test('returns null when there is no drift', () async {
      final service = PlanAutoAdaptationService(
        clock: _FakeClock(DateTime(2026, 12, 14)),
      );
      final result = await service.buildProposal(
        deviation: const AdherenceDeviation(),
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, isNull);
    });

    test('proposes redistribute for missed workload', () async {
      final service = PlanAutoAdaptationService(
        clock: _FakeClock(DateTime(2026, 12, 14)),
      );
      final result = await service.buildProposal(
        deviation: const AdherenceDeviation(),
        missedMinutes: 90,
        missedLessonsCount: 2,
      );
      expect(result.isSuccess, isTrue);
      final proposal = result.data!;
      expect(proposal.kind, PlanAutoProposalKind.redistribute);
      expect(proposal.strategy, 'days:3');
      expect(proposal.missedMinutes, 90);
    });

    test('proposes regenerate when adherence requires it', () async {
      final service = PlanAutoAdaptationService(
        clock: _FakeClock(DateTime(2026, 12, 14)),
      );
      final result = await service.buildProposal(
        deviation: const AdherenceDeviation(requiresRegeneration: true),
        missedMinutes: 30,
        missedLessonsCount: 1,
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.kind, PlanAutoProposalKind.regenerate);
      expect(result.data!.strategy, 'regenerate');
    });

    test('proposes extend for week-long absence', () async {
      final service = PlanAutoAdaptationService(
        clock: _FakeClock(DateTime(2026, 12, 14)),
      );
      final result = await service.buildProposal(
        deviation: const AbsenceDeviation(daysSinceLastActivity: 9),
        missedMinutes: 120,
        missedLessonsCount: 3,
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.kind, PlanAutoProposalKind.extend);
      expect(result.data!.missedDays, 9);
    });

    test('clamps negative inputs instead of throwing', () async {
      final service = PlanAutoAdaptationService(
        clock: _FakeClock(DateTime(2026, 12, 14)),
      );
      final result = await service.buildProposal(
        missedMinutes: -50,
        missedLessonsCount: -2,
        daysSinceLastActivity: -3,
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, isNull);
    });

    test('proposes redistribute-all for 3-6 day absence with missed work', () async {
      final service = PlanAutoAdaptationService(
        clock: _FakeClock(DateTime(2026, 12, 14)),
      );
      final result = await service.buildProposal(
        deviation: const AbsenceDeviation(daysSinceLastActivity: 4),
        missedMinutes: 60,
        missedLessonsCount: 1,
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.kind, PlanAutoProposalKind.redistribute);
      expect(result.data!.strategy, 'all');
      expect(result.data!.reasonCode, 'absence');
      expect(result.data!.missedDays, 4);
    });

    test('proposes extend for 3-6 day absence without missed minutes', () async {
      final service = PlanAutoAdaptationService(
        clock: _FakeClock(DateTime(2026, 12, 14)),
      );
      final result = await service.buildProposal(
        deviation: const AbsenceDeviation(daysSinceLastActivity: 5),
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.kind, PlanAutoProposalKind.extend);
      expect(result.data!.strategy, 'extend:5');
    });

    test('returns failure (not throw) when the clock throws', () async {
      final service = PlanAutoAdaptationService(clock: _ThrowingClock());
      final result = await service.buildProposal(missedMinutes: 60);
      expect(result.isFailure, isTrue);
    });
  });

  group('PlanAutoAdaptationService ConfirmationGate', () {
    test('staged token confirms the exact proposal', () async {
      final service = PlanAutoAdaptationService(
        clock: _FakeClock(DateTime(2026, 12, 14)),
      );
      const proposal = PlanAutoProposal(
        kind: PlanAutoProposalKind.redistribute,
        missedMinutes: 60,
        missedDays: 0,
        strategy: 'days:3',
        reasonCode: 'missedWorkload',
      );
      final tokenResult = await service.stageProposal(proposal);
      expect(tokenResult.isSuccess, isTrue);

      final confirmResult = await service.confirmProposal(
        tokenResult.data!,
        proposal,
      );
      expect(confirmResult.isSuccess, isTrue);
      expect(confirmResult.data, isTrue);
    });

    test('token is single-use; second consume is rejected', () async {
      final service = PlanAutoAdaptationService(
        clock: _FakeClock(DateTime(2026, 12, 14)),
      );
      const proposal = PlanAutoProposal(
        kind: PlanAutoProposalKind.regenerate,
        missedMinutes: 0,
        missedDays: 0,
        strategy: 'regenerate',
        reasonCode: 'lowAdherence',
      );
      final token = (await service.stageProposal(proposal)).data!;
      final first = await service.confirmProposal(token, proposal);
      expect(first.data, isTrue);

      final second = await service.confirmProposal(token, proposal);
      expect(second.isSuccess, isTrue);
      expect(second.data, isFalse);
    });

    test('edited proposal cannot reuse an earlier token', () async {
      final service = PlanAutoAdaptationService(
        clock: _FakeClock(DateTime(2026, 12, 14)),
      );
      const proposed = PlanAutoProposal(
        kind: PlanAutoProposalKind.redistribute,
        missedMinutes: 60,
        missedDays: 0,
        strategy: 'days:3',
        reasonCode: 'missedWorkload',
      );
      const edited = PlanAutoProposal(
        kind: PlanAutoProposalKind.redistribute,
        missedMinutes: 600,
        missedDays: 0,
        strategy: 'days:3',
        reasonCode: 'missedWorkload',
      );
      final token = (await service.stageProposal(proposed)).data!;
      final result = await service.confirmProposal(token, edited);
      expect(result.isSuccess, isTrue);
      expect(result.data, isFalse);
    });

    test('staging the same proposal twice reuses the token (idempotent)', () async {
      final service = PlanAutoAdaptationService(
        clock: _FakeClock(DateTime(2026, 12, 14)),
      );
      const proposal = PlanAutoProposal(
        kind: PlanAutoProposalKind.redistribute,
        missedMinutes: 60,
        missedDays: 0,
        strategy: 'days:3',
        reasonCode: 'missedWorkload',
      );
      final first = (await service.stageProposal(proposal)).data!;
      final second = (await service.stageProposal(proposal)).data!;
      expect(second, first);
    });

    test('staged-token cache stays bounded past 32 entries', () async {
      final service = PlanAutoAdaptationService(
        clock: _FakeClock(DateTime(2026, 12, 14)),
      );
      String? firstToken;
      for (var i = 0; i < 33; i++) {
        final result = await service.stageProposal(PlanAutoProposal(
          kind: PlanAutoProposalKind.redistribute,
          missedMinutes: 60 + i,
          missedDays: 0,
          strategy: 'days:3',
          reasonCode: 'missedWorkload',
        ));
        expect(result.isSuccess, isTrue);
        firstToken ??= result.data;
      }
      // The oldest entry was evicted, so re-staging mints a fresh token.
      final restaged = await service.stageProposal(const PlanAutoProposal(
        kind: PlanAutoProposalKind.redistribute,
        missedMinutes: 60,
        missedDays: 0,
        strategy: 'days:3',
        reasonCode: 'missedWorkload',
      ));
      expect(restaged.isSuccess, isTrue);
      expect(restaged.data, isNot(firstToken));
    });

    test('stage and confirm return failure (not throw) when gate throws', () async {
      final service = PlanAutoAdaptationService(gate: _ThrowingGate());
      const proposal = PlanAutoProposal(
        kind: PlanAutoProposalKind.redistribute,
        missedMinutes: 60,
        missedDays: 0,
        strategy: 'days:3',
        reasonCode: 'missedWorkload',
      );
      final staged = await service.stageProposal(proposal);
      expect(staged.isFailure, isTrue);

      final confirmed = await service.confirmProposal('any-token', proposal);
      expect(confirmed.isFailure, isTrue);
    });
  });
}
