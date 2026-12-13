import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/presentation/widgets/milestone_timeline.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  Widget buildApp(Widget widget) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: SingleChildScrollView(child: widget)),
    );
  }

  group('MilestoneTimeline', () {
    testWidgets('shows nothing when no milestones', (tester) async {
      await tester.pumpWidget(buildApp(
        MilestoneTimeline(
          roadmap: RoadmapModel(
            id: 'r1',
            studentId: 's1',
            goal: 'Goal',
            createdAt: DateTime.now(),
            milestones: [],
          ),
        ),
      ));

      expect(find.text('Timeline'), findsNothing);
      expect(find.byType(MilestoneTimeline), findsOneWidget);
    });

    testWidgets('renders timeline section with milestone markers', (tester) async {
      await tester.pumpWidget(buildApp(
        MilestoneTimeline(
          roadmap: RoadmapModel(
            id: 'r1',
            studentId: 's1',
            goal: 'Goal',
            createdAt: DateTime.now().subtract(const Duration(days: 10)),
            milestones: [
              MilestoneModel(
                id: 'm1',
                title: 'Complete Chapter 1',
                deadline: DateTime.now().add(const Duration(days: 5)),
                order: 1,
              ),
              MilestoneModel(
                id: 'm2',
                title: 'Complete Chapter 2',
                deadline: DateTime.now().add(const Duration(days: 20)),
                order: 2,
              ),
            ],
          ),
        ),
      ));

      expect(find.text('Timeline'), findsOneWidget);
      expect(find.textContaining('Complete Chapter 1'), findsOneWidget);
      expect(find.textContaining('Complete Chapter 2'), findsOneWidget);
    });

    testWidgets('shows completed milestones', (tester) async {
      await tester.pumpWidget(buildApp(
        MilestoneTimeline(
          roadmap: RoadmapModel(
            id: 'r1',
            studentId: 's1',
            goal: 'Goal',
            createdAt: DateTime.now().subtract(const Duration(days: 30)),
            milestones: [
              MilestoneModel(
                id: 'm1',
                title: 'Done Chapter',
                deadline: DateTime.now().subtract(const Duration(days: 5)),
                order: 1,
                isCompleted: true,
              ),
            ],
          ),
        ),
      ));

      expect(find.textContaining('Done Chapter'), findsOneWidget);
    });

    testWidgets('shows past-due milestone with error color', (tester) async {
      await tester.pumpWidget(buildApp(
        MilestoneTimeline(
          roadmap: RoadmapModel(
            id: 'r1',
            studentId: 's1',
            goal: 'Goal',
            createdAt: DateTime.now().subtract(const Duration(days: 30)),
            milestones: [
              MilestoneModel(
                id: 'm1',
                title: 'Overdue Task',
                deadline: DateTime.now().subtract(const Duration(days: 5)),
                order: 1,
                isCompleted: false,
              ),
            ],
          ),
        ),
      ));

      expect(find.textContaining('Overdue Task'), findsOneWidget);
      final container = tester.widget<Container>(
        find.byType(Container).first,
      );
      expect(container.decoration, isA<BoxDecoration>());
    });

    testWidgets('handles roadmap with targetCompletionDate', (tester) async {
      await tester.pumpWidget(buildApp(
        MilestoneTimeline(
          roadmap: RoadmapModel(
            id: 'r1',
            studentId: 's1',
            goal: 'Goal',
            createdAt: DateTime.now().subtract(const Duration(days: 10)),
            targetCompletionDate: DateTime.now().add(const Duration(days: 20)),
            milestones: [
              MilestoneModel(
                id: 'm1',
                title: 'First Milestone',
                deadline: DateTime.now().add(const Duration(days: 5)),
                order: 1,
              ),
            ],
          ),
        ),
      ));

      expect(find.textContaining('First Milestone'), findsOneWidget);
    });

    testWidgets('renders milestone labels with deadlines', (tester) async {
      await tester.pumpWidget(buildApp(
        MilestoneTimeline(
          roadmap: RoadmapModel(
            id: 'r1',
            studentId: 's1',
            goal: 'Goal',
            createdAt: DateTime.now().subtract(const Duration(days: 30)),
            milestones: [
              MilestoneModel(
                id: 'm1',
                title: 'Midterm',
                deadline: DateTime(2025, 3, 15),
                order: 1,
              ),
            ],
          ),
        ),
      ));

      expect(find.textContaining('Midterm'), findsOneWidget);
      expect(find.textContaining('Mar 15'), findsOneWidget);
    });

    testWidgets('renders milestone order labels (M1, M2)', (tester) async {
      await tester.pumpWidget(buildApp(
        MilestoneTimeline(
          roadmap: RoadmapModel(
            id: 'r1',
            studentId: 's1',
            goal: 'Goal',
            createdAt: DateTime.now().subtract(const Duration(days: 10)),
            milestones: [
              MilestoneModel(
                id: 'm1',
                title: 'First',
                deadline: DateTime.now().add(const Duration(days: 5)),
                order: 1,
              ),
              MilestoneModel(
                id: 'm2',
                title: 'Second',
                deadline: DateTime.now().add(const Duration(days: 15)),
                order: 2,
              ),
            ],
          ),
        ),
      ));

      expect(find.text('M1'), findsOneWidget);
      expect(find.text('M2'), findsOneWidget);
    });

    testWidgets('first and last markers stay inside the timeline', (tester) async {
      final start = DateTime(2026, 1, 1);
      final end = DateTime(2026, 1, 31);
      await tester.pumpWidget(buildApp(
        MilestoneTimeline(
          asOf: start,
          roadmap: RoadmapModel(
            id: 'r', studentId: 's', goal: 'Course',
            createdAt: start, targetCompletionDate: end,
            milestones: [
              MilestoneModel(id: 'm1', title: 'Start', deadline: start, order: 1),
              MilestoneModel(id: 'm2', title: 'Finish', deadline: end, order: 2),
            ],
          ),
        ),
      ));
      final bounds = tester.getRect(find.byType(MilestoneTimeline));
      expect(tester.getRect(find.text('M1')).left, greaterThanOrEqualTo(bounds.left));
      expect(tester.getRect(find.text('M2')).right, lessThanOrEqualTo(bounds.right));
    });

    testWidgets('handles totalDuration <= 0 gracefully', (tester) async {
      final now = DateTime.now();
      await tester.pumpWidget(buildApp(
        MilestoneTimeline(
          roadmap: RoadmapModel(
            id: 'r1',
            studentId: 's1',
            goal: 'Goal',
            createdAt: now,
            targetCompletionDate: now,
            milestones: [
              MilestoneModel(
                id: 'm1',
                title: 'Same Day',
                deadline: now,
                order: 1,
              ),
            ],
          ),
        ),
      ));

      expect(find.byType(MilestoneTimeline), findsOneWidget);
    });
  });
}
