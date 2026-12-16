import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:studyking/features/mentor/services/tools/create_plan_tool.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'test_helpers.dart';

/// Drives the two-step confirmation flow: propose, then confirm with the
/// returned one-time token.
Future<Map<String, dynamic>> _proposeAndConfirm(
  CreatePlanTool tool,
  Map<String, dynamic> args,
) async {
  final proposal = await tool.execute(args);
  expect(proposal['requiresConfirmation'], isTrue,
      reason: 'the first call must always ask the student to confirm');
  expect(proposal['success'], isFalse,
      reason: 'the first call must not report the plan as created');
  final token = proposal['confirmationToken'];
  expect(token, isA<String>());
  return tool.execute({...args, 'confirmationToken': token});
}

void main() {
  group('CreatePlanTool', () {
    late AppLocalizations l10n;

    setUpAll(() async {
      l10n = await AppLocalizations.delegate.load(const Locale('en'));
    });

    test('first call persists nothing and returns requiresConfirmation + token',
        () async {
      final planner = FakePlannerService(sampleLearningPlan());
      final tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await tool.execute({
        'course': 'Mathematics',
        'daysValue': 7,
        'hoursValue': 2,
      });

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isTrue);
      expect(result['confirmationToken'], isA<String>());
      expect(planner.generatePlanCallCount, equals(0),
          reason: 'a proposal must never reach the planner');
      expect(planner.activePlanId, isNull);
    });

    test('returns success with plan metadata when a plan is generated',
        () async {
      // Persisted plans get a fresh UUID planId distinct from studentId
      // (PlannerService._persistGeneratedPlan), so the tool must report
      // the plan's own id, not the student's.
      final plan = sampleLearningPlan().copyWith(planId: 'plan-uuid-1');
      final planner = FakePlannerService(plan);
      final tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await _proposeAndConfirm(tool, {
        'course': 'Mathematics',
        'daysValue': 7,
        'hoursValue': 2,
      });

      expect(result['success'], isTrue);
      expect(result['planId'], equals(plan.planId));
      expect(result['planId'], isNot(equals(plan.studentId)));
      expect(result['totalDays'], equals(2));
      expect(result['message'], isA<String>());
      expect(result['message'], isNotEmpty);
      expect(planner.generatePlanCallCount, equals(1));
      expect(planner.activePlanId, equals(plan.planId),
          reason: 'the confirmed create activates the new plan');
    });

    test('reports failure when the planner returns no plan', () async {
      final planner = FakePlannerService(null);
      final tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await _proposeAndConfirm(tool, {
        'course': 'Mathematics',
        'daysValue': 7,
        'hoursValue': 2,
      });

      expect(result['success'], isFalse);
      expect(result['planId'], equals(''));
      expect(result['message'], equals(l10n.toolCreatePlanFail));
      expect(planner.generatePlanCallCount, equals(1));
    });

    test('parses stringified numeric arguments without throwing',
        () async {
      final plan = sampleLearningPlan().copyWith(planId: 'plan-uuid-1');
      final planner = FakePlannerService(plan);
      final tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await _proposeAndConfirm(tool, {
        'course': 'Mathematics',
        'daysValue': '7',
        'hoursValue': '3',
      });

      // The LLM emitted numbers as strings; the parsed values
      // must reach the planner service (and still confirm: the token is
      // bound to the normalized proposal).
      expect(result['success'], isTrue);
      expect(planner.lastGenerateDaysValue, equals(7));
      expect(planner.lastGenerateHoursValue, equals(3));
    });

    test('refuses to run with an unknown confirmation token', () async {
      final planner = FakePlannerService(sampleLearningPlan());
      final tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await tool.execute({
        'course': 'Mathematics',
        'daysValue': 7,
        'hoursValue': 2,
        'confirmationToken': 'bogus-token',
      });

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isTrue);
      expect(planner.generatePlanCallCount, equals(0));
    });

    test('refuses edited arguments presented with a valid token', () async {
      final planner = FakePlannerService(sampleLearningPlan());
      final tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
      );

      final proposal = await tool.execute({
        'course': 'Mathematics',
        'daysValue': 7,
        'hoursValue': 2,
      });
      final result = await tool.execute({
        'course': 'Mathematics',
        'daysValue': 30,
        'hoursValue': 2,
        'confirmationToken': proposal['confirmationToken'],
      });

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isTrue);
      expect(planner.generatePlanCallCount, equals(0),
          reason: 'an edited proposal must not be created with an old token');
    });

    test('confirmation token is single-use', () async {
      final plan = sampleLearningPlan().copyWith(planId: 'plan-uuid-1');
      final planner = FakePlannerService(plan);
      final tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
      );

      final args = {
        'course': 'Mathematics',
        'daysValue': 7,
        'hoursValue': 2,
      };
      final proposal = await tool.execute(args);
      // The token is bound to the exact proposal arguments, so the confirm
      // call must re-send them unchanged (no replaceExisting flip).
      final confirmed = {
        ...args,
        'confirmationToken': proposal['confirmationToken'],
      };
      final first = await tool.execute(confirmed);
      expect(first['success'], isTrue);

      // Replay the spent token with the exact confirmed arguments. Clear
      // the fake's active-plan pointer first so the replaceExisting gate
      // cannot mask the token gate: the refusal here must come from the
      // single-use token having been consumed.
      planner.activePlanId = null;
      final replay = await tool.execute(confirmed);
      expect(replay['success'], isFalse);
      expect(replay['requiresConfirmation'], isTrue);
      expect(planner.generatePlanCallCount, equals(1));
    });

    test('refuses to replace an existing active plan without replaceExisting',
        () async {
      final planner = FakePlannerService(sampleLearningPlan());
      planner.activePlanId = 'existing-plan';
      final tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await tool.execute({
        'course': 'Mathematics',
        'daysValue': 7,
        'hoursValue': 2,
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('replaceExisting=true'));
      expect(result['existingPlanId'], equals('existing-plan'));
      expect(result['confirmationToken'], isNull,
          reason: 'a plain create must not even propose replacing the plan');
      expect(planner.generatePlanCallCount, equals(0));
      expect(planner.activePlanId, equals('existing-plan'));
    });

    test('replaces the active plan only after explicit replaceExisting + token',
        () async {
      final plan = sampleLearningPlan().copyWith(planId: 'plan-uuid-1');
      final planner = FakePlannerService(plan);
      planner.activePlanId = 'existing-plan';
      final tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await _proposeAndConfirm(tool, {
        'course': 'Mathematics',
        'daysValue': 7,
        'hoursValue': 2,
        'replaceExisting': true,
      });

      expect(result['success'], isTrue);
      expect(result['planId'], equals(plan.planId));
      expect(planner.generatePlanCallCount, equals(1));
      expect(planner.activePlanId, equals(plan.planId));
    });

    test('fails closed when the active plan cannot be read', () async {
      final planner = FakePlannerService(sampleLearningPlan());
      planner.activePlanIdShouldFail = true;
      final tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await tool.execute({
        'course': 'Mathematics',
        'daysValue': 7,
        'hoursValue': 2,
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('active plan read failed'));
      expect(planner.generatePlanCallCount, equals(0));
    });

    for (final badDays in [0, -3, 366]) {
      test('rejects out-of-range daysValue=$badDays without calling planner',
          () async {
        final planner = FakePlannerService(sampleLearningPlan());
        final tool = CreatePlanTool(
          plannerService: planner,
          localeName: 'en',
        );

        final result = await tool.execute({
          'course': 'Mathematics',
          'daysValue': badDays,
          'hoursValue': 2,
        });

        expect(result['success'], isFalse);
        expect(result['error'], contains('daysValue'));
        expect(result['error'], contains('365'));
        expect(planner.lastGenerateDaysValue, isNull,
            reason: 'an out-of-range value must never reach the planner');
      });
    }

    for (final badHours in [0, -1, 25]) {
      test('rejects out-of-range hoursValue=$badHours without calling planner',
          () async {
        final planner = FakePlannerService(sampleLearningPlan());
        final tool = CreatePlanTool(
          plannerService: planner,
          localeName: 'en',
        );

        final result = await tool.execute({
          'course': 'Mathematics',
          'daysValue': 7,
          'hoursValue': badHours,
        });

        expect(result['success'], isFalse);
        expect(result['error'], contains('hoursValue'));
        expect(result['error'], contains('24'));
        expect(planner.lastGenerateHoursValue, isNull,
            reason: 'an out-of-range value must never reach the planner');
      });
    }

    test('accepts boundary daysValue=365 and hoursValue=24', () async {
      final planner = FakePlannerService(sampleLearningPlan());
      final tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await _proposeAndConfirm(tool, {
        'course': 'Mathematics',
        'daysValue': 365,
        'hoursValue': 24,
      });

      expect(result['success'], isTrue);
      expect(planner.lastGenerateDaysValue, equals(365));
      expect(planner.lastGenerateHoursValue, equals(24));
    });

    test('reports a validation failure when daysValue is unparseable',
        () async {
      final planner = FakePlannerService(sampleLearningPlan());
      final tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await tool.execute({
        'course': 'Mathematics',
        'daysValue': 'not-a-number',
      });

      // Previously this threw a TypeError; now it degrades to a
      // structured failure.
      expect(result['success'], isFalse);
      expect(result['error'], contains('daysValue'));
      expect(planner.lastGenerateDaysValue, isNull);
    });
  });
}
