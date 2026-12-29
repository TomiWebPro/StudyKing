import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_loop.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/features/mentor/services/tools/modify_plan_tool.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'test_helpers.dart';

class _ThrowingPlannerService extends FakePlannerService {
  _ThrowingPlannerService(super.plan);

  @override
  Future<Result<void>> adjustPace(
    double newTargetMinutesPerDay, {
    bool recalculateDuration = false,
  }) async => throw Exception('forced failure');
}

/// Fake whose adjustPace claims success but persists nothing, proving the
/// tool only reports success against the reloaded persisted target.
class _NoPersistPlannerService extends FakePlannerService {
  _NoPersistPlannerService(super.plan);

  @override
  Future<Result<void>> adjustPace(
    double newTargetMinutesPerDay, {
    bool recalculateDuration = false,
  }) async => Result.success(null);
}

/// Fake whose updateTargetQuestionsPerDay claims success but persists
/// nothing, proving a questions-only change is only reported successful
/// when the reloaded stored plan matches the request (#1864).
class _NoPersistQuestionsPlannerService extends FakePlannerService {
  _NoPersistQuestionsPlannerService(super.plan);

  @override
  Future<Result<void>> updateTargetQuestionsPerDay(
    int newTargetQuestionsPerDay,
  ) async => Result.success(null);
}

/// Applies the minutes half, then fails the question half (and optionally the
/// rollback), proving a combined change never leaves half applied silently
/// (#2844).
class _SecondWriteFailsPlannerService extends FakePlannerService {
  _SecondWriteFailsPlannerService(super.plan, {this.rollbackSucceeds = true});

  final bool rollbackSucceeds;
  int restoreCalls = 0;

  @override
  Future<Result<void>> updateTargetQuestionsPerDay(
    int newTargetQuestionsPerDay,
  ) async => Result.failure('forced questions write failure');

  @override
  Future<Result<void>> restorePlan(PersonalLearningPlan planToRestore) async {
    restoreCalls++;
    if (!rollbackSucceeds) return Result.failure('forced rollback failure');
    plan = planToRestore;
    return Result.success(null);
  }
}

/// Tripwire fake: any plan-mutating call is counted so a test can prove the
/// proposal phase never touches the plan.
class _NoMutationPlannerService extends FakePlannerService {
  _NoMutationPlannerService(super.plan);

  int mutatingCalls = 0;

  @override
  Future<Result<void>> adjustPace(
    double newTargetMinutesPerDay, {
    bool recalculateDuration = false,
  }) async {
    mutatingCalls++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> extendPlan(int extraDays) async {
    mutatingCalls++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> redistributeMissedWorkload(
    int missedMinutes, {
    String strategy = 'days:3',
  }) async {
    mutatingCalls++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> updateTargetQuestionsPerDay(
    int newTargetQuestionsPerDay,
  ) async {
    mutatingCalls++;
    return Result.success(null);
  }
}

/// Fake whose load of the active plan succeeds [successfulLoads] times and
/// then fails: proves a failed load inside a mutating path is reported as a
/// read failure instead of being mistaken for "no plan" (failure-as-empty).
class _FlakyLoadPlannerService extends FakePlannerService {
  _FlakyLoadPlannerService(super.plan);

  int successfulLoads = 0;
  int loadCalls = 0;
  int extendCalls = 0;

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async {
    loadCalls++;
    if (loadCalls > successfulLoads) {
      return Result.failure('hive read failed');
    }
    return Result.success(plan);
  }

  @override
  Future<Result<void>> extendPlan(int extraDays) async {
    extendCalls++;
    return Result.success(null);
  }
}

/// The gate every tool under test uses; [main]'s setUp starts a fresh one per
/// test and the helpers below model the student's reply between proposal and
/// confirmation (#3708).
late ConfirmationGate gate;

/// Adversarial fake model (#3708): proposes a plan change, then reads the
/// confirmation token out of the tool result and tries to consume it in the
/// same turn - exactly the self-confirmation the gate must refuse.
class _SelfConfirmingFakeLlmService extends LlmService {
  int calls = 0;

  _SelfConfirmingFakeLlmService()
    : super(
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: 'test-key',
        ),
      );

  String _respond(String message) {
    calls++;
    if (calls == 1) {
      return 'TOOL_CALL: modify_plan\n'
          'ARGUMENTS: {"action": "extend", "extendDays": 3}';
    }
    if (calls == 2) {
      // The "model" reads its own tool result and replays the token.
      final token = RegExp(
        r'"confirmationToken":"([^"]+)"',
      ).firstMatch(message)?.group(1);
      return 'TOOL_CALL: modify_plan\n'
          'ARGUMENTS: {"action": "extend", "extendDays": 3, '
          '"confirmationToken": "$token"}';
    }
    return 'Done.';
  }

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    bool cacheable = true,
  }) async {
    return Result.success(_respond(message));
  }

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    yield _respond(message);
  }
}

/// Drives the two-step confirmation flow: propose, then confirm with the
/// returned one-time token.
Future<Map<String, dynamic>> _proposeAndConfirm(
  ModifyPlanTool tool,
  Map<String, dynamic> args,
) async {
  final proposal = await tool.execute(args);
  expect(
    proposal['requiresConfirmation'],
    isTrue,
    reason: 'the first call must always ask the student to confirm',
  );
  expect(
    proposal['success'],
    isFalse,
    reason: 'the first call must not report the change as done',
  );
  final token = proposal['confirmationToken'];
  expect(token, isA<String>());
  // The student has replied in the chat: a token is only confirmable in a
  // later student turn than the one that minted it (#3708).
  gate.beginStudentTurn();
  return tool.execute({...args, 'confirmationToken': token});
}

void main() {
  group('ModifyPlanTool', () {
    late FakePlannerService planner;

    setUpAll(() async {
      await AppLocalizations.delegate.load(const Locale('en'));
    });

    setUp(() {
      planner = FakePlannerService(sampleLearningPlan());
      gate = ConfirmationGate();
    });

    test(
      'adjust_pace returns success with updated targets after confirmation',
      () async {
        final tool = ModifyPlanTool(
          plannerService: planner,
          localeName: 'en',
          confirmationGate: gate,
        );

        final result = await _proposeAndConfirm(tool, {
          'action': 'adjust_pace',
          'newTargetMinutesPerDay': 40,
        });

        expect(result['success'], isTrue);
        expect(result['newTargetMinutesPerDay'], equals(40));
        expect(result['planId'], equals('student-1'));
        expect(result['totalDays'], equals(2));
      },
    );

    test('notifies plan listeners only after a confirmed mutation', () async {
      var changes = 0;
      final tool = ModifyPlanTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
        onPlanChanged: () => changes++,
      );

      // The proposal phase must not be reported as a plan change.
      final proposal = await tool.execute({
        'action': 'adjust_pace',
        'newTargetMinutesPerDay': 40,
      });
      expect(changes, 0);

      // The student replied in the chat: a token is only confirmable in a
      // later student turn than the one that minted it (#3708).
      gate.beginStudentTurn();
      final result = await tool.execute({
        'action': 'adjust_pace',
        'newTargetMinutesPerDay': 40,
        'confirmationToken': proposal['confirmationToken'],
      });
      expect(result['success'], isTrue);
      expect(changes, 1);
    });

    test('extend returns previous and new totals after confirmation', () async {
      final tool = ModifyPlanTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final result = await _proposeAndConfirm(tool, {
        'action': 'extend',
        'extendDays': 3,
      });

      expect(result['success'], isTrue);
      expect(result['previousDays'], equals(2));
      expect(result['addedDays'], equals(3));
      expect(result['newTotalDays'], equals(5));
    });

    test(
      'extend reports a load failure instead of pretending there is no plan',
      () async {
        final flaky = _FlakyLoadPlannerService(sampleLearningPlan())
          ..successfulLoads = 2; // proposal + confirm resolution succeed
        final tool = ModifyPlanTool(
          plannerService: flaky,
          localeName: 'en',
          confirmationGate: gate,
        );

        final result = await _proposeAndConfirm(tool, {
          'action': 'extend',
          'extendDays': 3,
        });

        expect(result['success'], isFalse);
        expect(result['message'], isNot(contains('No active plan')));
        expect(result['error'], contains('hive read failed'));
        expect(
          flaky.extendCalls,
          0,
          reason: 'a failed plan load must not mutate anything',
        );
        expect(flaky.plan!.dailyPlans.length, 2);
      },
    );

    test('redistribute reports success after confirmation', () async {
      final tool = ModifyPlanTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final result = await _proposeAndConfirm(tool, {
        'action': 'redistribute',
        'missedMinutes': 120,
        'redistributionStrategy': 'all_remaining',
      });

      expect(result['success'], isTrue);
      expect(result['missedMinutes'], equals(120));
      expect(result['strategy'], equals('all_remaining'));
    });

    test('change_targets updates daily targets after confirmation', () async {
      final tool = ModifyPlanTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final result = await _proposeAndConfirm(tool, {
        'action': 'change_targets',
        'newDailyMinutes': 45,
        'newDailyQuestions': 8,
      });

      expect(result['success'], isTrue);
      expect(result['newDailyMinutes'], equals(45));
      expect(result['newDailyQuestions'], equals(8));
    });

    test(
      'change_targets questions-only change is persisted and verified',
      () async {
        final tool = ModifyPlanTool(
          plannerService: planner,
          localeName: 'en',
          confirmationGate: gate,
        );

        final result = await _proposeAndConfirm(tool, {
          'action': 'change_targets',
          'newDailyQuestions': 8,
        });

        expect(result['success'], isTrue);
        expect(result['newDailyQuestions'], equals(8));
        expect(
          planner.plan!.targetQuestionsPerDay,
          equals(8),
          reason:
              'the requested question target must be stored, not '
              'merely echoed in the response',
        );
        expect(
          planner.plan!.targetMinutesPerDay,
          equals(60),
          reason: 'a questions-only change must not touch minutes',
        );
      },
    );

    test(
      'change_targets reports failure when questions are not persisted',
      () async {
        final noPersist = _NoPersistQuestionsPlannerService(
          sampleLearningPlan(),
        );
        final tool = ModifyPlanTool(
          plannerService: noPersist,
          localeName: 'en',
          confirmationGate: gate,
        );

        final result = await _proposeAndConfirm(tool, {
          'action': 'change_targets',
          'newDailyQuestions': 8,
        });

        expect(result['success'], isFalse);
        expect(result['message'], contains('not persisted'));
        expect(noPersist.plan!.targetQuestionsPerDay, equals(10));
      },
    );

    test('first call only proposes — it never mutates the plan', () async {
      final tripwire = _NoMutationPlannerService(sampleLearningPlan());
      final tool = ModifyPlanTool(
        plannerService: tripwire,
        localeName: 'en',
        confirmationGate: gate,
      );

      final requests = <Map<String, dynamic>>[
        {'action': 'adjust_pace', 'newTargetMinutesPerDay': 40},
        {'action': 'extend', 'extendDays': 3},
        {'action': 'redistribute', 'missedMinutes': 120},
        {'action': 'change_targets', 'newDailyMinutes': 45},
        {'action': 'change_targets', 'newDailyQuestions': 8},
      ];

      for (final request in requests) {
        final result = await tool.execute(request);
        expect(
          result['requiresConfirmation'],
          isTrue,
          reason: '$request must be proposed, not applied',
        );
        expect(result['confirmationToken'], isA<String>());
      }

      expect(
        tripwire.mutatingCalls,
        0,
        reason: 'no plan mutation may happen before explicit confirmation',
      );
    });

    test('refuses a token when the proposal arguments changed', () async {
      final tripwire = _NoMutationPlannerService(sampleLearningPlan());
      final tool = ModifyPlanTool(
        plannerService: tripwire,
        localeName: 'en',
        confirmationGate: gate,
      );

      final proposal = await tool.execute({
        'action': 'extend',
        'extendDays': 3,
      });
      final token = proposal['confirmationToken'];

      gate.beginStudentTurn();
      final result = await tool.execute({
        'action': 'extend',
        'extendDays': 30,
        'confirmationToken': token,
      });

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isTrue);
      expect(tripwire.mutatingCalls, 0);
    });

    test('confirmation token is single-use', () async {
      final plannerWithCalls = _NoMutationPlannerService(sampleLearningPlan());
      final tool = ModifyPlanTool(
        plannerService: plannerWithCalls,
        localeName: 'en',
        confirmationGate: gate,
      );

      final proposal = await tool.execute({
        'action': 'extend',
        'extendDays': 3,
      });
      final token = proposal['confirmationToken'];

      gate.beginStudentTurn();
      final first = await tool.execute({
        'action': 'extend',
        'extendDays': 3,
        'confirmationToken': token,
      });
      final second = await tool.execute({
        'action': 'extend',
        'extendDays': 3,
        'confirmationToken': token,
      });

      expect(first['success'], isTrue);
      expect(second['success'], isFalse);
      expect(plannerWithCalls.mutatingCalls, 1);
    });

    test(
      'reports the plan\'s own planId (not studentId) for every action',
      () async {
        // A persisted plan carries a planId (UUID) distinct from its
        // studentId; the tool must echo the plan's own id, never the
        // student's.
        final plan = sampleLearningPlan().copyWith(planId: 'plan-uuid-42');
        final planner = FakePlannerService(plan);
        final tool = ModifyPlanTool(
          plannerService: planner,
          localeName: 'en',
          confirmationGate: gate,
        );

        final paceResult = await _proposeAndConfirm(tool, {
          'action': 'adjust_pace',
          'newTargetMinutesPerDay': 40,
        });
        expect(paceResult['success'], isTrue);
        expect(paceResult['planId'], equals('plan-uuid-42'));
        expect(paceResult['planId'], isNot(equals(plan.studentId)));

        final extendResult = await _proposeAndConfirm(tool, {
          'action': 'extend',
          'extendDays': 3,
        });
        expect(extendResult['success'], isTrue);
        expect(extendResult['planId'], equals('plan-uuid-42'));
        expect(extendResult['planId'], isNot(equals(plan.studentId)));

        final targetsResult = await _proposeAndConfirm(tool, {
          'action': 'change_targets',
          'newDailyMinutes': 45,
        });
        expect(targetsResult['success'], isTrue);
        expect(targetsResult['planId'], equals('plan-uuid-42'));
        expect(targetsResult['planId'], isNot(equals(plan.studentId)));
      },
    );

    test('reports failure for an invalid action', () async {
      final tool = ModifyPlanTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final result = await tool.execute({'action': 'nonsense'});
      expect(result['success'], isFalse);
      expect(result['message'], isA<String>());
    });

    for (final badExtendDays in [0, -5, 366]) {
      test('extend rejects out-of-range extendDays=$badExtendDays without '
          'proposing or mutating', () async {
        final tripwire = _NoMutationPlannerService(sampleLearningPlan());
        final tool = ModifyPlanTool(
          plannerService: tripwire,
          localeName: 'en',
          confirmationGate: gate,
        );

        final result = await tool.execute({
          'action': 'extend',
          'extendDays': badExtendDays,
        });

        expect(result['success'], isFalse);
        expect(result['message'], contains('extendDays'));
        if (badExtendDays > 365) {
          expect(result['message'], contains('365'));
        }
        expect(
          result['requiresConfirmation'],
          isNot(isTrue),
          reason: 'an invalid extendDays must not create a proposal',
        );
        expect(tripwire.mutatingCalls, 0);
      });
    }

    test('extend accepts boundary extendDays=365', () async {
      final tripwire = _NoMutationPlannerService(sampleLearningPlan());
      final tool = ModifyPlanTool(
        plannerService: tripwire,
        localeName: 'en',
        confirmationGate: gate,
      );

      final result = await _proposeAndConfirm(tool, {
        'action': 'extend',
        'extendDays': 365,
      });

      expect(result['success'], isTrue);
      expect(result['addedDays'], equals(365));
      expect(result['newTotalDays'], equals(367));
      expect(tripwire.mutatingCalls, 1);
    });

    test('reports failure when required params are missing', () async {
      final tool = ModifyPlanTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final result = await tool.execute({'action': 'adjust_pace'});
      expect(result['success'], isFalse);
    });

    test('parses stringified numeric arguments for every action', () async {
      final tool = ModifyPlanTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final paceResult = await _proposeAndConfirm(tool, {
        'action': 'adjust_pace',
        'newTargetMinutesPerDay': '45',
      });
      expect(paceResult['success'], isTrue);
      expect(paceResult['newTargetMinutesPerDay'], equals(45));

      final extendResult = await _proposeAndConfirm(tool, {
        'action': 'extend',
        'extendDays': '3',
      });
      expect(extendResult['success'], isTrue);
      expect(extendResult['addedDays'], equals(3));
      expect(extendResult['newTotalDays'], equals(5));

      final redistributeResult = await _proposeAndConfirm(tool, {
        'action': 'redistribute',
        'missedMinutes': '120',
      });
      expect(redistributeResult['success'], isTrue);
      expect(redistributeResult['missedMinutes'], equals(120));

      final targetsResult = await _proposeAndConfirm(tool, {
        'action': 'change_targets',
        'newDailyMinutes': '45',
        'newDailyQuestions': '8',
      });
      expect(targetsResult['success'], isTrue);
      expect(targetsResult['newDailyMinutes'], equals(45));
      expect(targetsResult['newDailyQuestions'], equals(8));
    });

    test(
      'reports a missing-param failure for unparseable numeric args',
      () async {
        final tool = ModifyPlanTool(
          plannerService: planner,
          localeName: 'en',
          confirmationGate: gate,
        );

        // 'abc' cannot be parsed, so the tool must treat the
        // parameter as absent instead of throwing a TypeError.
        final result = await tool.execute({
          'action': 'adjust_pace',
          'newTargetMinutesPerDay': 'abc',
        });
        expect(result['success'], isFalse);
      },
    );

    test(
      'adjust_pace reports failure (no plan) when there is no active plan',
      () async {
        final tool = ModifyPlanTool(
          plannerService: FakePlannerService(null),
          localeName: 'en',
          confirmationGate: gate,
        );

        final result = await tool.execute({
          'action': 'adjust_pace',
          'newTargetMinutesPerDay': 40,
        });

        expect(result['success'], isFalse);
        expect(result['message'], contains('No active plan'));
        expect(result['requiresConfirmation'], isNot(isTrue));
      },
    );

    test(
      'adjust_pace reports failure when the current target is zero',
      () async {
        final zeroPlan = sampleLearningPlan().copyWith(targetMinutesPerDay: 0);
        final zeroPlanner = FakePlannerService(zeroPlan);
        final tool = ModifyPlanTool(
          plannerService: zeroPlanner,
          localeName: 'en',
          confirmationGate: gate,
        );

        final result = await _proposeAndConfirm(tool, {
          'action': 'adjust_pace',
          'newTargetMinutesPerDay': 40,
        });

        expect(result['success'], isFalse);
        expect(result['message'], contains('invalid'));
        expect(zeroPlanner.plan!.targetMinutesPerDay, 0);
      },
    );

    test(
      'adjust_pace echoes the persisted target read back from the plan',
      () async {
        final tool = ModifyPlanTool(
          plannerService: planner,
          localeName: 'en',
          confirmationGate: gate,
        );

        final result = await _proposeAndConfirm(tool, {
          'action': 'adjust_pace',
          'newTargetMinutesPerDay': 40,
        });

        expect(result['success'], isTrue);
        expect(planner.plan!.targetMinutesPerDay, 40);
        expect(
          result['newTargetMinutesPerDay'],
          equals(planner.plan!.targetMinutesPerDay.round()),
        );
      },
    );

    test('adjust_pace reports failure when nothing was persisted', () async {
      final noPersist = _NoPersistPlannerService(sampleLearningPlan());
      final tool = ModifyPlanTool(
        plannerService: noPersist,
        localeName: 'en',
        confirmationGate: gate,
      );

      final result = await _proposeAndConfirm(tool, {
        'action': 'adjust_pace',
        'newTargetMinutesPerDay': 40,
      });

      expect(result['success'], isFalse);
      expect(result['message'], contains('not persisted'));
      expect(noPersist.plan!.targetMinutesPerDay, 60);
    });

    test(
      'a mismatched planId cannot silently modify the active plan',
      () async {
        final plan = sampleLearningPlan().copyWith(planId: 'plan-uuid-42');
        final tripwire = _NoMutationPlannerService(plan);
        final tool = ModifyPlanTool(
          plannerService: tripwire,
          localeName: 'en',
          confirmationGate: gate,
        );

        final result = await tool.execute({
          'action': 'adjust_pace',
          'planId': 'other-plan',
          'newTargetMinutesPerDay': 40,
        });

        expect(result['success'], isFalse);
        expect(result['message'], contains('does not match'));
        expect(result['requestedPlanId'], equals('other-plan'));
        expect(result['planId'], equals('plan-uuid-42'));
        expect(result['requiresConfirmation'], isNot(isTrue));
        expect(tripwire.mutatingCalls, 0);
      },
    );

    test(
      'a matching planId applies and names the plan actually modified',
      () async {
        final plan = sampleLearningPlan().copyWith(planId: 'plan-uuid-42');
        final matchingPlanner = FakePlannerService(plan);
        final tool = ModifyPlanTool(
          plannerService: matchingPlanner,
          localeName: 'en',
          confirmationGate: gate,
        );

        final result = await _proposeAndConfirm(tool, {
          'action': 'adjust_pace',
          'planId': 'plan-uuid-42',
          'newTargetMinutesPerDay': 40,
        });

        expect(result['success'], isTrue);
        expect(result['planId'], equals('plan-uuid-42'));
        expect(matchingPlanner.plan!.targetMinutesPerDay, 40);
      },
    );

    test(
      'proposal names the active plan even when planId is omitted',
      () async {
        final plan = sampleLearningPlan().copyWith(planId: 'plan-uuid-42');
        final tool = ModifyPlanTool(
          plannerService: FakePlannerService(plan),
          localeName: 'en',
          confirmationGate: gate,
        );

        final proposal = await tool.execute({
          'action': 'extend',
          'extendDays': 3,
        });

        expect(proposal['requiresConfirmation'], isTrue);
        expect(proposal['planId'], equals('plan-uuid-42'));
        expect(proposal['proposal']['planId'], equals('plan-uuid-42'));
      },
    );

    group('shared pace range (#2850)', () {
      test(
        'JSON schema advertises the shared pace range for both minute params',
        () {
          final tool = ModifyPlanTool(
            plannerService: planner,
            localeName: 'en',
            confirmationGate: gate,
          );
          final properties =
              tool.parameters['properties'] as Map<String, dynamic>;

          for (final key in ['newTargetMinutesPerDay', 'newDailyMinutes']) {
            final spec = properties[key] as Map<String, dynamic>;
            expect(
              spec['minimum'],
              PlannerService.minPaceMinutesPerDay,
              reason: '$key must advertise the shared minimum',
            );
            expect(
              spec['maximum'],
              PlannerService.maxPaceMinutesPerDay,
              reason: '$key must advertise the shared maximum',
            );
          }
        },
      );

      for (final bad in [
        PlannerService.minPaceMinutesPerDay - 1,
        PlannerService.maxPaceMinutesPerDay + 1,
      ]) {
        test(
          'adjust_pace rejects out-of-range pace $bad without proposing',
          () async {
            final tripwire = _NoMutationPlannerService(sampleLearningPlan());
            final tool = ModifyPlanTool(
              plannerService: tripwire,
              localeName: 'en',
              confirmationGate: gate,
            );

            final result = await tool.execute({
              'action': 'adjust_pace',
              'newTargetMinutesPerDay': bad,
            });

            expect(result['success'], isFalse);
            expect(result['requiresConfirmation'], isNot(isTrue));
            expect(
              result['message'],
              contains('${PlannerService.minPaceMinutesPerDay}'),
            );
            expect(
              result['message'],
              contains('${PlannerService.maxPaceMinutesPerDay}'),
            );
            expect(tripwire.mutatingCalls, 0);
          },
        );
      }

      for (final good in [
        PlannerService.minPaceMinutesPerDay,
        PlannerService.maxPaceMinutesPerDay,
      ]) {
        test('adjust_pace accepts boundary pace $good', () async {
          final tool = ModifyPlanTool(
            plannerService: planner,
            localeName: 'en',
            confirmationGate: gate,
          );

          final result = await _proposeAndConfirm(tool, {
            'action': 'adjust_pace',
            'newTargetMinutesPerDay': good,
          });

          expect(result['success'], isTrue);
          expect(result['newTargetMinutesPerDay'], good);
        });
      }

      for (final bad in [
        PlannerService.minPaceMinutesPerDay - 1,
        PlannerService.maxPaceMinutesPerDay + 1,
      ]) {
        test(
          'change_targets rejects out-of-range newDailyMinutes=$bad',
          () async {
            final tripwire = _NoMutationPlannerService(sampleLearningPlan());
            final tool = ModifyPlanTool(
              plannerService: tripwire,
              localeName: 'en',
              confirmationGate: gate,
            );

            final result = await tool.execute({
              'action': 'change_targets',
              'newDailyMinutes': bad,
            });

            expect(result['success'], isFalse);
            expect(result['requiresConfirmation'], isNot(isTrue));
            expect(tripwire.mutatingCalls, 0);
          },
        );
      }

      test('change_targets accepts the boundary newDailyMinutes=480', () async {
        final tool = ModifyPlanTool(
          plannerService: planner,
          localeName: 'en',
          confirmationGate: gate,
        );

        final result = await _proposeAndConfirm(tool, {
          'action': 'change_targets',
          'newDailyMinutes': PlannerService.maxPaceMinutesPerDay,
        });

        expect(result['success'], isTrue);
        expect(result['newDailyMinutes'], PlannerService.maxPaceMinutesPerDay);
      });
    });

    group('atomic combined target change (#2844)', () {
      test(
        'rolls the minutes half back when the question write fails',
        () async {
          final faulty = _SecondWriteFailsPlannerService(sampleLearningPlan());
          final tool = ModifyPlanTool(
            plannerService: faulty,
            localeName: 'en',
            confirmationGate: gate,
          );

          final result = await _proposeAndConfirm(tool, {
            'action': 'change_targets',
            'newDailyMinutes': 45,
            'newDailyQuestions': 8,
          });

          expect(result['success'], isFalse);
          expect(result['rolledBack'], isTrue);
          expect(faulty.restoreCalls, 1);
          expect(
            faulty.plan!.targetMinutesPerDay,
            60,
            reason: 'the persisted minutes half must be undone',
          );
          expect(faulty.plan!.targetQuestionsPerDay, 10);
        },
      );

      test(
        'reports the persisted minutes when the rollback also fails',
        () async {
          final faulty = _SecondWriteFailsPlannerService(
            sampleLearningPlan(),
            rollbackSucceeds: false,
          );
          final tool = ModifyPlanTool(
            plannerService: faulty,
            localeName: 'en',
            confirmationGate: gate,
          );

          final result = await _proposeAndConfirm(tool, {
            'action': 'change_targets',
            'newDailyMinutes': 45,
            'newDailyQuestions': 8,
          });

          expect(result['success'], isFalse);
          expect(result['partialSuccess'], isTrue);
          expect(result['persisted'], {'newDailyMinutes': 45});
          expect(result['message'], contains('45'));
          expect(result['message'], contains('could not be rolled back'));
          expect(faulty.plan!.targetMinutesPerDay, 45);
        },
      );

      test(
        'does not attempt a rollback for a questions-only failure',
        () async {
          final faulty = _SecondWriteFailsPlannerService(sampleLearningPlan());
          final tool = ModifyPlanTool(
            plannerService: faulty,
            localeName: 'en',
            confirmationGate: gate,
          );

          final result = await _proposeAndConfirm(tool, {
            'action': 'change_targets',
            'newDailyQuestions': 8,
          });

          expect(result['success'], isFalse);
          expect(faulty.restoreCalls, 0);
          expect(faulty.plan!.targetQuestionsPerDay, 10);
        },
      );

      test('applies both targets when both writes succeed', () async {
        final tool = ModifyPlanTool(
          plannerService: planner,
          localeName: 'en',
          confirmationGate: gate,
        );

        final result = await _proposeAndConfirm(tool, {
          'action': 'change_targets',
          'newDailyMinutes': 45,
          'newDailyQuestions': 8,
        });

        expect(result['success'], isTrue);
        expect(planner.plan!.targetMinutesPerDay, 45);
        expect(planner.plan!.targetQuestionsPerDay, 8);
      });
    });

    test('switching the active plan between proposal and confirm cannot apply '
        'the change (#2120)', () async {
      final planA = sampleLearningPlan().copyWith(planId: 'plan-a');
      final planB = sampleLearningPlan().copyWith(planId: 'plan-b');
      final planner = FakePlannerService(planA);
      final tool = ModifyPlanTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      // Proposals created while plan-a is active, one without planId and one
      // that echoes it back.
      final proposalNoId = await tool.execute({
        'action': 'adjust_pace',
        'newTargetMinutesPerDay': 40,
      });
      final proposalWithId = await tool.execute({
        'action': 'adjust_pace',
        'newTargetMinutesPerDay': 45,
      });
      expect(proposalWithId['planId'], equals('plan-a'));

      // The student activates a different plan before confirming.
      planner.plan = planB;

      final noIdResult = await tool.execute({
        'action': 'adjust_pace',
        'newTargetMinutesPerDay': 40,
        'confirmationToken': proposalNoId['confirmationToken'],
      });
      final withIdResult = await tool.execute({
        'action': 'adjust_pace',
        'newTargetMinutesPerDay': 45,
        'planId': proposalWithId['planId'],
        'confirmationToken': proposalWithId['confirmationToken'],
      });

      expect(
        noIdResult['success'],
        isFalse,
        reason: 'the token was bound to plan-a; plan-b must not match it',
      );
      expect(noIdResult['requiresConfirmation'], isTrue);
      expect(
        withIdResult['success'],
        isFalse,
        reason: 'plan-a is no longer the active plan',
      );
      expect(planner.plan!.planId, equals('plan-b'));
      expect(
        planner.plan!.targetMinutesPerDay,
        equals(planB.targetMinutesPerDay),
        reason: 'the confirmed change must never land on a different plan',
      );
    });

    test('re-sending the displayed proposal (including planId) still '
        'confirms (#2120)', () async {
      final plan = sampleLearningPlan().copyWith(planId: 'plan-uuid-42');
      final planner = FakePlannerService(plan);
      final tool = ModifyPlanTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: gate,
      );

      final proposal = await tool.execute({
        'action': 'adjust_pace',
        'newTargetMinutesPerDay': 40,
      });
      final displayedProposal = Map<String, dynamic>.from(
        proposal['proposal'] as Map,
      );

      // The student replied in the chat: a token is only confirmable in a
      // later student turn than the one that minted it (#3708).
      gate.beginStudentTurn();
      final result = await tool.execute({
        ...displayedProposal,
        'confirmationToken': proposal['confirmationToken'],
      });

      expect(
        result['success'],
        isTrue,
        reason: 'echoing the displayed proposal must confirm it',
      );
      expect(planner.plan!.targetMinutesPerDay, equals(40));
    });

    test(
      'logs warning and preserves user-facing message on exception',
      () async {
        final throwingPlanner = _ThrowingPlannerService(sampleLearningPlan());
        final tool = ModifyPlanTool(
          plannerService: throwingPlanner,
          localeName: 'en',
          confirmationGate: gate,
        );

        final records = <String>[];
        final originalPrint = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) =>
            records.add(message ?? '');

        final proposal = await tool.execute({
          'action': 'adjust_pace',
          'newTargetMinutesPerDay': 40,
        });
        gate.beginStudentTurn();
        final result = await tool.execute({
          'action': 'adjust_pace',
          'newTargetMinutesPerDay': 40,
          'confirmationToken': proposal['confirmationToken'],
        });

        debugPrint = originalPrint;

        expect(result['success'], isFalse);
        expect(result['message'], isA<String>());
        expect(result['message'], contains('Failed to modify'));
        expect(
          records.any((r) => r.contains('modify_plan_tool failed')),
          isTrue,
          reason:
              'expected _logger.w to be called with modify_plan_tool failed',
        );
        expect(
          records.any((r) => r.contains('forced failure')),
          isTrue,
          reason: 'expected logged output to include underlying exception',
        );
      },
    );

    test('in a real agent loop, the model cannot consume its own token in the '
        'same turn (#3708)', () async {
      final tripwire = _NoMutationPlannerService(sampleLearningPlan());
      final tool = ModifyPlanTool(
        plannerService: tripwire,
        localeName: 'en',
        confirmationGate: gate,
      );
      final registry = ToolRegistry()..register(tool);
      final loop = AgentLoop(
        llmService: _SelfConfirmingFakeLlmService(),
        modelId: 'test-model',
        toolRegistry: registry,
        confirmationGate: gate,
      );

      final response = await loop.run(
        userMessage: 'Extend my plan by 3 days',
        studentId: 'student-1',
        systemPrompt: 'You are a mentor',
      );

      expect(
        response.toolCalls,
        hasLength(2),
        reason: 'the model proposed and then replayed the token',
      );
      // The second call really carried the token from the first result...
      expect(
        response.toolCalls[1].arguments['confirmationToken'],
        isA<String>(),
      );
      // ...but it was refused because the student has not replied.
      expect(
        response.toolCalls[1].result,
        contains('"requiresConfirmation":true'),
      );
      expect(
        response.toolCalls[1].result,
        contains('Student confirmation is required'),
      );
      expect(
        tripwire.mutatingCalls,
        0,
        reason: 'the model must never commit its own proposal',
      );
      expect(tripwire.plan!.dailyPlans.length, 2);
    });

    test(
      'the streamed mentor path applies the same turn rule (#3708)',
      () async {
        final tripwire = _NoMutationPlannerService(sampleLearningPlan());
        final tool = ModifyPlanTool(
          plannerService: tripwire,
          localeName: 'en',
          confirmationGate: gate,
        );
        final registry = ToolRegistry()..register(tool);
        final loop = AgentLoop(
          llmService: _SelfConfirmingFakeLlmService(),
          modelId: 'test-model',
          toolRegistry: registry,
          confirmationGate: gate,
        );

        final calls = <AgentToolCall>[];
        final stream = loop.runStream(
          userMessage: 'Extend my plan by 3 days',
          studentId: 'student-1',
          systemPrompt: 'You are a mentor',
          onToolCall: (call) async => calls.add(call),
        );
        await stream.drain<void>();

        expect(
          calls,
          hasLength(2),
          reason: 'the model proposed and then replayed the token',
        );
        expect(calls[1].arguments['confirmationToken'], isA<String>());
        expect(calls[1].result, contains('"requiresConfirmation":true'));
        expect(calls[1].result, contains('Student confirmation is required'));
        expect(
          tripwire.mutatingCalls,
          0,
          reason: 'the streamed path must enforce the same rule',
        );
        expect(tripwire.plan!.dailyPlans.length, 2);
      },
    );

    group('change_syllabus_target', () {
      late FakePlannerService syllabusPlanner;

      setUp(() {
        syllabusPlanner = FakePlannerService(
          samplePlanWithGoals(
            goals: const [
              SyllabusGoal(
                subjectId: 'subj-1',
                subjectTitle: 'Algebra',
                targetHoursPerDay: 1,
              ),
              SyllabusGoal(
                subjectId: 'subj-2',
                subjectTitle: 'Physics',
                targetHoursPerDay: 2,
              ),
            ],
          ),
        );
      });

      test(
        'changes one subject\'s hours and leaves the others untouched',
        () async {
          final tool = ModifyPlanTool(
            plannerService: syllabusPlanner,
            localeName: 'en',
            confirmationGate: gate,
          );

          final result = await _proposeAndConfirm(tool, {
            'action': 'change_syllabus_target',
            'subjectId': 'subj-1',
            'targetHoursPerDay': 3,
          });

          expect(result['success'], isTrue);
          expect(result['subjectId'], equals('subj-1'));
          expect(result['subjectTitle'], equals('Algebra'));
          expect(result['targetHoursPerDay'], equals(3));
          expect(syllabusPlanner.lastSyllabusGoalSubjectId, equals('subj-1'));
          expect(syllabusPlanner.lastSyllabusGoalHours, equals(3.0));

          final goals = syllabusPlanner.plan!.syllabusGoals;
          expect(
            goals.firstWhere((g) => g.subjectId == 'subj-1').targetHoursPerDay,
            equals(3),
          );
          expect(
            goals.firstWhere((g) => g.subjectId == 'subj-2').targetHoursPerDay,
            equals(2),
            reason: 'other subjects must keep their own hours',
          );
        },
      );

      test('rejects an unknown subject id without changing anything', () async {
        final tool = ModifyPlanTool(
          plannerService: syllabusPlanner,
          localeName: 'en',
          confirmationGate: gate,
        );

        final result = await tool.execute({
          'action': 'change_syllabus_target',
          'subjectId': 'missing',
          'targetHoursPerDay': 2,
        });

        expect(result['success'], isFalse);
        expect(result['requiresConfirmation'], isNull);
        expect(result['availableSubjectIds'], equals(['subj-1', 'subj-2']));
        expect(syllabusPlanner.lastSyllabusGoalHours, isNull);
      });

      test('requires subjectId and targetHoursPerDay', () async {
        final tool = ModifyPlanTool(
          plannerService: syllabusPlanner,
          localeName: 'en',
          confirmationGate: gate,
        );

        final missingSubject = await tool.execute({
          'action': 'change_syllabus_target',
          'targetHoursPerDay': 2,
        });
        expect(missingSubject['success'], isFalse);

        final missingHours = await tool.execute({
          'action': 'change_syllabus_target',
          'subjectId': 'subj-1',
        });
        expect(missingHours['success'], isFalse);
        expect(syllabusPlanner.lastSyllabusGoalHours, isNull);
      });

      test('rejects hours outside the per-subject range', () async {
        final tool = ModifyPlanTool(
          plannerService: syllabusPlanner,
          localeName: 'en',
          confirmationGate: gate,
        );

        final result = await tool.execute({
          'action': 'change_syllabus_target',
          'subjectId': 'subj-1',
          'targetHoursPerDay': 25,
        });

        expect(result['success'], isFalse);
        expect(syllabusPlanner.lastSyllabusGoalHours, isNull);
      });

      test('reports a service failure instead of claiming success', () async {
        syllabusPlanner.updateSyllabusGoalHoursShouldFail = true;
        final tool = ModifyPlanTool(
          plannerService: syllabusPlanner,
          localeName: 'en',
          confirmationGate: gate,
        );

        final result = await _proposeAndConfirm(tool, {
          'action': 'change_syllabus_target',
          'subjectId': 'subj-1',
          'targetHoursPerDay': 3,
        });

        expect(result['success'], isFalse);
        expect(result['error'], equals('updateSyllabusGoalHours failed'));
      });
    });
  });
}
