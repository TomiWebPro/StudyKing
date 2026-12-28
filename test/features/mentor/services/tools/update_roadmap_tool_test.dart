import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/features/mentor/services/tools/update_roadmap_tool.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'test_helpers.dart';

/// Drives the two-step confirmation flow: propose, then confirm with the
/// returned one-time token.
Future<Map<String, dynamic>> _proposeAndConfirm(
  UpdateRoadmapTool tool,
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
  // A token is only confirmable in a later student turn (#3708).
  _gate.beginStudentTurn();
  return tool.execute({...args, 'confirmationToken': token});
}

late ConfirmationGate _gate;

void main() {
  group('UpdateRoadmapTool', () {
    late FakePlannerService planner;

    setUpAll(() async {
      await AppLocalizations.delegate.load(const Locale('en'));
    });

    setUp(() {
      _gate = ConfirmationGate();
      planner = FakePlannerService(sampleLearningPlan())
        ..roadmaps = [sampleRoadmap()];
    });

    test(
      'first call changes nothing and returns requiresConfirmation + token',
      () async {
        final tool = UpdateRoadmapTool(
          plannerService: planner,
          localeName: 'en',
          confirmationGate: _gate,
        );

        final result = await tool.execute({
          'roadmapId': 'roadmap-1',
          'goal': 'Master Calculus',
          'days': 90,
        });

        expect(result['success'], isFalse);
        expect(result['requiresConfirmation'], isTrue);
        expect(result['confirmationToken'], isA<String>());
        expect(
          planner.lastUpdatedRoadmapId,
          isNull,
          reason: 'a proposal must never reach the planner',
        );
        expect(planner.lastToggledMilestoneId, isNull);
      },
    );

    test('confirmed call updates the roadmap goal and duration', () async {
      final tool = UpdateRoadmapTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: _gate,
      );

      final result = await _proposeAndConfirm(tool, {
        'roadmapId': 'roadmap-1',
        'goal': 'Master Calculus',
        'days': 90,
      });

      expect(result['success'], isTrue);
      expect(result['roadmapId'], equals('roadmap-1'));
      expect(result['goal'], equals('Master Calculus'));
      expect(planner.lastUpdatedRoadmapId, equals('roadmap-1'));
      expect(planner.lastUpdatedRoadmapGoal, equals('Master Calculus'));
      expect(planner.lastUpdatedRoadmapDays, equals(90));
      expect(result['message'], isA<String>());
      expect(result['message'], isNotEmpty);
      expect(
        planner.roadmaps.single.goal,
        equals('Master Calculus'),
        reason: 'the confirmed change must be persisted',
      );
    });

    test('confirmed call toggles one milestone', () async {
      final tool = UpdateRoadmapTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: _gate,
      );

      final result = await _proposeAndConfirm(tool, {
        'roadmapId': 'roadmap-1',
        'milestoneId': 'm2',
        'milestoneCompleted': true,
      });

      expect(result['success'], isTrue);
      expect(result['milestoneChanged'], isTrue);
      expect(planner.lastToggledRoadmapId, equals('roadmap-1'));
      expect(planner.lastToggledMilestoneId, equals('m2'));
      expect(planner.lastToggledCompleted, isTrue);
      expect(
        planner.roadmaps.single.milestones
            .firstWhere((m) => m.id == 'm2')
            .isCompleted,
        isTrue,
      );
    });

    test('goal change without days is rejected before confirmation', () async {
      final tool = UpdateRoadmapTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: _gate,
      );

      final result = await tool.execute({
        'roadmapId': 'roadmap-1',
        'goal': 'Master Calculus',
      });

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isNull);
      expect(planner.lastUpdatedRoadmapId, isNull);
    });

    test('milestone change without completed flag is rejected', () async {
      final tool = UpdateRoadmapTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: _gate,
      );

      final result = await tool.execute({
        'roadmapId': 'roadmap-1',
        'milestoneId': 'm1',
      });

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isNull);
    });

    test('no change at all is rejected', () async {
      final tool = UpdateRoadmapTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: _gate,
      );

      final result = await tool.execute({'roadmapId': 'roadmap-1'});

      expect(result['success'], isFalse);
      expect(result['message'], contains('Nothing to change'));
    });

    test('unknown roadmap id fails without proposing', () async {
      final tool = UpdateRoadmapTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: _gate,
      );

      final result = await tool.execute({
        'roadmapId': 'missing',
        'goal': 'Master Calculus',
        'days': 30,
      });

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isNull);
      expect(result['availableRoadmapIds'], equals(['roadmap-1']));
    });

    test('a reused token is refused', () async {
      final tool = UpdateRoadmapTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: _gate,
      );
      final args = {
        'roadmapId': 'roadmap-1',
        'goal': 'Master Calculus',
        'days': 90,
      };
      final proposal = await tool.execute(args);
      final token = proposal['confirmationToken'] as String;

      _gate.beginStudentTurn();
      final first = await tool.execute({...args, 'confirmationToken': token});
      expect(first['success'], isTrue);

      final second = await tool.execute({...args, 'confirmationToken': token});
      expect(second['success'], isFalse);
      expect(second['requiresConfirmation'], isTrue);
    });

    test('an edited proposal cannot reuse the original token', () async {
      final tool = UpdateRoadmapTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: _gate,
      );
      final proposal = await tool.execute({
        'roadmapId': 'roadmap-1',
        'goal': 'Master Calculus',
        'days': 90,
      });
      final token = proposal['confirmationToken'] as String;

      final result = await tool.execute({
        'roadmapId': 'roadmap-1',
        'goal': 'Master Physics',
        'days': 90,
        'confirmationToken': token,
      });

      expect(result['success'], isFalse);
      expect(planner.lastUpdatedRoadmapId, isNull);
    });

    test('planner failure is reported, not claimed as success', () async {
      planner.updateRoadmapShouldFail = true;
      final tool = UpdateRoadmapTool(
        plannerService: planner,
        localeName: 'en',
        confirmationGate: _gate,
      );

      final result = await _proposeAndConfirm(tool, {
        'roadmapId': 'roadmap-1',
        'goal': 'Master Calculus',
        'days': 90,
      });

      expect(result['success'], isFalse);
      expect(result['error'], equals('updateRoadmap failed'));
    });
  });
}
