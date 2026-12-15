import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:studyking/features/mentor/services/tools/create_plan_tool.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'test_helpers.dart';

void main() {
  group('CreatePlanTool', () {
    late AppLocalizations l10n;

    setUpAll(() async {
      l10n = await AppLocalizations.delegate.load(const Locale('en'));
    });

    /// Drives the enforced flow: propose, record the student tapping Confirm
    /// in the app UI, then confirm with the confirmed one-time token.
    Future<Map<String, dynamic>> proposeAndConfirm(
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
      expect(tool.confirmProposal(token as String), isTrue,
          reason: 'a live proposal must be confirmable in the UI');
      return tool.execute({...args, 'confirmationToken': token});
    }

    test('first call only proposes — no plan is persisted', () async {
      final plan = sampleLearningPlan().copyWith(planId: 'plan-uuid-1');
      final planner = FakePlannerService(plan);
      final tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
      );

      final proposal = await tool.execute({
        'course': 'Mathematics',
        'daysValue': 7,
        'hoursValue': 2,
      });

      expect(proposal['success'], isFalse);
      expect(proposal['requiresConfirmation'], isTrue);
      expect(proposal['confirmationToken'], isA<String>());
      expect(proposal['proposal'], isA<Map<String, dynamic>>());
      // The planner must not have been asked to generate anything.
      expect(planner.lastGenerateDaysValue, isNull);
      expect(planner.lastGenerateHoursValue, isNull);
    });

    test('a model-echoed token without UI confirmation creates nothing',
        () async {
      final plan = sampleLearningPlan().copyWith(planId: 'plan-uuid-1');
      final planner = FakePlannerService(plan);
      final tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
      );

      final proposal = await tool.execute({
        'course': 'Mathematics',
        'daysValue': 7,
        'hoursValue': 2,
      });
      final token = proposal['confirmationToken'] as String;

      // Same-turn self-confirmation: the model echoes the token back without
      // any student tap in the UI. Nothing may be created.
      final echoed = await tool.execute({
        'course': 'Mathematics',
        'daysValue': 7,
        'hoursValue': 2,
        'confirmationToken': token,
      });

      expect(echoed['success'], isFalse);
      expect(echoed['requiresConfirmation'], isTrue);
      expect(planner.lastGenerateDaysValue, isNull);

      // The refused proposal survives, so a later real UI confirmation plus
      // retry commits exactly once.
      expect(tool.confirmProposal(token), isTrue);
      final confirmed = await tool.execute({
        'course': 'Mathematics',
        'daysValue': 7,
        'hoursValue': 2,
        'confirmationToken': token,
      });
      expect(confirmed['success'], isTrue);
      expect(planner.lastGenerateDaysValue, equals(7));
    });

    test('confirmProposal returns false for an unknown token', () async {
      final tool = CreatePlanTool(
        plannerService: FakePlannerService(sampleLearningPlan()),
        localeName: 'en',
      );

      expect(tool.confirmProposal('not-a-real-token'), isFalse);
    });

    test('returns success with plan metadata after user confirmation',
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

      final result = await proposeAndConfirm(tool, {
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
    });

    test('reports failure when the planner returns no plan', () async {
      final planner = FakePlannerService(null);
      final tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await proposeAndConfirm(tool, {
        'course': 'Mathematics',
        'daysValue': 7,
        'hoursValue': 2,
      });

      expect(result['success'], isFalse);
      expect(result['planId'], equals(''));
      expect(result['message'], equals(l10n.toolCreatePlanFail));
    });

    test('parses stringified numeric arguments without throwing',
        () async {
      final plan = sampleLearningPlan().copyWith(planId: 'plan-uuid-1');
      final planner = FakePlannerService(plan);
      final tool = CreatePlanTool(
        plannerService: planner,
        localeName: 'en',
      );

      final result = await proposeAndConfirm(tool, {
        'course': 'Mathematics',
        'daysValue': '7',
        'hoursValue': '3',
      });

      // The LLM emitted numbers as strings; the parsed values
      // must reach the planner service.
      expect(result['success'], isTrue);
      expect(planner.lastGenerateDaysValue, equals(7));
      expect(planner.lastGenerateHoursValue, equals(3));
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

      final result = await proposeAndConfirm(tool, {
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
