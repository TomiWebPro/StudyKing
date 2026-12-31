import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/mentor/services/tools/student_confirmed_tool.dart';
import 'package:studyking/features/mentor/services/tools/update_roadmap_tool.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'test_helpers.dart';

void main() {
  group('UpdateRoadmapTool', () {
    late FakePlannerService planner;
    late FakePendingActionRepository pendingActions;
    late PendingProposalBox proposals;

    setUpAll(() async {
      await AppLocalizations.delegate.load(const Locale('en'));
    });

    setUp(() {
      pendingActions = FakePendingActionRepository();
      proposals = fakeProposals(repository: pendingActions);
      planner = FakePlannerService(sampleLearningPlan())
        ..roadmaps = [sampleRoadmap()];
    });

    test(
      'a call changes nothing and files a pending action (#166)',
      () async {
        final tool = UpdateRoadmapTool(
          plannerService: planner,
          localeName: 'en',
          proposals: proposals,
        );

        final result = await tool.execute({
          'roadmapId': 'roadmap-1',
          'goal': 'Master Calculus',
          'days': 90,
        });

        expect(result['success'], isFalse);
        expect(result['requiresConfirmation'], isTrue);
        expect(result.containsKey('confirmationToken'), isFalse);
        expect(pendingActions.actions.keys, [result['pendingActionId']]);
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
        proposals: proposals,
      );

      final result = await proposeAndAccept(tool, {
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
        proposals: proposals,
      );

      final result = await proposeAndAccept(tool, {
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
        proposals: proposals,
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
        proposals: proposals,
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
        proposals: proposals,
      );

      final result = await tool.execute({'roadmapId': 'roadmap-1'});

      expect(result['success'], isFalse);
      expect(result['message'], contains('Nothing to change'));
    });

    test('unknown roadmap id fails without proposing', () async {
      final tool = UpdateRoadmapTool(
        plannerService: planner,
        localeName: 'en',
        proposals: proposals,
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

    test('an unknown milestone fails without proposing', () async {
      final tool = UpdateRoadmapTool(
        plannerService: planner,
        localeName: 'en',
        proposals: proposals,
      );

      final result = await tool.execute({
        'roadmapId': 'roadmap-1',
        'milestoneId': 'missing',
        'milestoneCompleted': true,
      });

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isNull);
      expect(pendingActions.actions, isEmpty);
    });

    test('the proposal carries what the student has to see', () async {
      final tool = UpdateRoadmapTool(
        plannerService: planner,
        localeName: 'en',
        proposals: proposals,
      );

      await tool.execute({
        'roadmapId': 'roadmap-1',
        'milestoneId': 'm2',
        'milestoneCompleted': true,
        'confirmationToken': 'invented',
      });

      final action = pendingActions.actions.values.single;
      expect(action.topicTitle, 'Master Algebra');
      expect(action.payload['args'], {
        'roadmapId': 'roadmap-1',
        'milestoneId': 'm2',
        'milestoneTitle': planner.roadmaps.single.milestones
            .firstWhere((m) => m.id == 'm2')
            .title,
        'milestoneCompleted': true,
      });
    });

    test('a roadmap deleted before the student accepts is not changed',
        () async {
      final tool = UpdateRoadmapTool(
        plannerService: planner,
        localeName: 'en',
        proposals: proposals,
      );
      await tool.execute({
        'roadmapId': 'roadmap-1',
        'goal': 'Master Calculus',
        'days': 90,
      });
      planner.roadmaps = const [];

      final result = await tool.applyConfirmed(
        pendingActions.actions.values.single.payload['args']
            as Map<String, dynamic>,
      );

      expect(result['success'], isFalse);
      expect(planner.lastUpdatedRoadmapId, isNull);
    });

    test('a goal that was saved before the milestone failed is partial',
        () async {
      planner.toggleMilestoneShouldFail = true;
      final tool = UpdateRoadmapTool(
        plannerService: planner,
        localeName: 'en',
        proposals: proposals,
      );

      final result = await proposeAndAccept(tool, {
        'roadmapId': 'roadmap-1',
        'goal': 'Master Calculus',
        'days': 90,
        'milestoneId': 'm2',
        'milestoneCompleted': true,
      });

      expect(result['success'], isFalse);
      expect(result['partialSuccess'], isTrue);
      expect(planner.roadmaps.single.goal, 'Master Calculus');
    });

    test('planner failure is reported, not claimed as success', () async {
      planner.updateRoadmapShouldFail = true;
      final tool = UpdateRoadmapTool(
        plannerService: planner,
        localeName: 'en',
        proposals: proposals,
      );

      final result = await proposeAndAccept(tool, {
        'roadmapId': 'roadmap-1',
        'goal': 'Master Calculus',
        'days': 90,
      });

      expect(result['success'], isFalse);
      expect(result['error'], equals('updateRoadmap failed'));
    });
  });
}
