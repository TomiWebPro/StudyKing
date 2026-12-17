import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/presentation/widgets/milestone_timeline.dart';
import 'package:studyking/features/planner/presentation/widgets/roadmap_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {

  Widget buildApp(Widget widget, {Locale locale = const Locale('en')}) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(body: SingleChildScrollView(child: widget)),
    );
  }

  RoadmapModel roadmap({
    String status = 'active',
    double completion = 30.0,
    List<MilestoneModel> milestones = const [],
    DateTime? targetDate,
  }) {
    return RoadmapModel(
      id: 'roadmap-1',
      studentId: 'student-1',
      goal: 'Master IB Physics',
      createdAt: DateTime.now().subtract(const Duration(days: 30)),
      targetCompletionDate: targetDate,
      milestones: milestones,
      completionPercentage: completion,
      status: status,
    );
  }

  MilestoneModel milestone({
    String id = 'm1',
    String title = 'Milestone 1',
    bool isCompleted = false,
    int order = 1,
    List<String> topicsCovered = const ['topic-1'],
  }) {
    return MilestoneModel(
      id: id,
      title: title,
      deadline: DateTime.now().add(Duration(days: 30 * order)),
      isCompleted: isCompleted,
      order: order,
      topicsCovered: topicsCovered,
    );
  }

  group('RoadmapCard', () {
    testWidgets('renders goal and status badge', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap()),
      ));

      expect(find.text('Master IB Physics'), findsOneWidget);
      expect(find.text('In Progress'), findsOneWidget);
    });

    testWidgets('shows progress bar and percentage', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap(completion: 50.0)),
      ));

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.textContaining('50'), findsOneWidget);
    });

    testWidgets('shows milestone count', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap(
          milestones: [
            milestone(),
            milestone(id: 'm2', title: 'Milestone 2'),
          ],
        )),
      ));

      expect(find.textContaining('Milestones'), findsOneWidget);
      expect(find.textContaining('2 Milestones'), findsOneWidget);
    });

    testWidgets('shows completed milestones', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [
            milestone(isCompleted: true),
          ]),
          onToggleMilestone: (_, __, ___) async {},
        ),
      ));

      expect(find.text('Milestone 1'), findsOneWidget);
    });

    testWidgets('localizes the truncated topic list for the es locale',
        (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [
            milestone(
              topicsCovered: ['topic-1', 'topic-2', 'topic-3', 'topic-4'],
            ),
          ]),
          onToggleMilestone: (_, __, ___) async {},
        ),
        locale: const Locale('es'),
      ));

      expect(find.text('topic-1, topic-2... y 2 más'), findsOneWidget);
    });

    testWidgets('target completion date is shown', (tester) async {
      final targetDate = DateTime(2025, 6, 15);
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap(targetDate: targetDate)),
      ));

      expect(find.textContaining('Target Completion'), findsOneWidget);
    });

    testWidgets('shows MilestoneTimeline widget', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap(milestones: [milestone()])),
      ));

      expect(find.byType(MilestoneTimeline), findsOneWidget);
    });

    testWidgets('onToggleMilestone callback works', (tester) async {
      String? capturedRoadmapId;
      String? capturedMilestoneId;
      bool? capturedValue;

      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [milestone(isCompleted: false)]),
          onToggleMilestone: (rId, mId, val) async {
            capturedRoadmapId = rId;
            capturedMilestoneId = mId;
            capturedValue = val;
          },
        ),
      ));

      await tester.tap(find.byType(CheckboxListTile));
      expect(capturedRoadmapId, 'roadmap-1');
      expect(capturedMilestoneId, 'm1');
      expect(capturedValue, isTrue);
    });

    testWidgets('completed milestone checkbox is interactive', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [milestone(isCompleted: true)]),
          onToggleMilestone: (_, __, ___) async {},
        ),
      ));

      final checkbox = tester.widget<CheckboxListTile>(find.byType(CheckboxListTile));
      expect(checkbox.onChanged, isNotNull);
    });

    testWidgets('shows completed status', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap(status: 'completed')),
      ));

      expect(find.text('Completed'), findsOneWidget);
    });

    testWidgets('shows not_started status fallback', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap(status: 'not_started')),
      ));

      expect(find.text('Not Started'), findsOneWidget);
    });

    testWidgets('uses completionPercentage when milestones are empty', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap(completion: 75.0, milestones: [])),
      ));

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.textContaining('75'), findsOneWidget);
      expect(find.textContaining('0/0'), findsOneWidget);
    });

    testWidgets('no checkboxes when onToggleMilestone is null', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap(milestones: [milestone()])),
      ));

      expect(find.byType(CheckboxListTile), findsNothing);
      expect(find.byType(MilestoneTimeline), findsOneWidget);
    });

    testWidgets('shows milestone topic names in subtitle', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [milestone()]),
          onToggleMilestone: (_, __, ___) async {},
        ),
      ));

      expect(find.byType(CheckboxListTile), findsOneWidget);
    });

    testWidgets('divider shown between milestones and timeline', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [milestone()]),
          onToggleMilestone: (_, __, ___) async {},
        ),
      ));

      expect(find.byType(Divider), findsOneWidget);
    });

    testWidgets(
        'in-flight toggle disables the checkbox, shows the optimistic value '
        'and drops duplicate intents (#2301)', (tester) async {
      final completer = Completer<void>();
      final calls = <bool>[];
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [milestone(isCompleted: false)]),
          onToggleMilestone: (_, __, val) {
            calls.add(val);
            return completer.future;
          },
        ),
      ));

      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();

      expect(calls, [true]);
      var checkbox =
          tester.widget<CheckboxListTile>(find.byType(CheckboxListTile));
      expect(checkbox.value, isTrue,
          reason: 'the checkbox shows the intent while the write is pending');
      expect(checkbox.onChanged, isNull,
          reason: 'a duplicate intent must not be sent while in flight');

      await tester.tap(find.byType(CheckboxListTile), warnIfMissed: false);
      await tester.pump();
      expect(calls, [true], reason: 'second tap is ignored while in flight');

      completer.complete();
      await tester.pumpAndSettle();
      checkbox =
          tester.widget<CheckboxListTile>(find.byType(CheckboxListTile));
      expect(checkbox.onChanged, isNotNull,
          reason: 'the checkbox is interactive again once the toggle settles');
    });

    testWidgets(
        'toggling a second milestone while the first is in flight is allowed '
        '(#2301)', (tester) async {
      final first = Completer<void>();
      final second = Completer<void>();
      final calls = <String>[];
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [
            milestone(id: 'm1'),
            milestone(id: 'm2', title: 'Milestone 2', order: 2),
          ]),
          onToggleMilestone: (_, milestoneId, __) {
            calls.add(milestoneId);
            return milestoneId == 'm1' ? first.future : second.future;
          },
        ),
      ));

      final checkboxes = find.byType(CheckboxListTile);
      await tester.tap(checkboxes.at(0));
      await tester.pump();
      await tester.tap(checkboxes.at(1));
      await tester.pump();

      expect(calls, ['m1', 'm2'],
          reason: 'a different milestone is not blocked by the first toggle');
      first.complete();
      second.complete();
      await tester.pumpAndSettle();
    });
  });
}
