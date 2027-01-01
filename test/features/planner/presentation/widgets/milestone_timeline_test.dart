import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/presentation/widgets/milestone_timeline.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// WCAG relative contrast ratio between two opaque colors.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// Circle-shaped decorations are the milestone dots (the track is a rounded rect).
Iterable<BoxDecoration> milestoneDots(WidgetTester tester) => tester
    .widgetList<Container>(find.byType(Container))
    .map((c) => c.decoration)
    .whereType<BoxDecoration>()
    .where((d) => d.shape == BoxShape.circle);

void main() {
  Widget buildApp(Widget widget, {ThemeData? theme}) {
    return MaterialApp(
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: SingleChildScrollView(child: widget)),
    );
  }

  group('MilestoneTimeline', () {
    testWidgets('each chip carries the number of its marker', (tester) async {
      final now = DateTime(2026, 6, 15);
      await tester.pumpWidget(buildApp(
        MilestoneTimeline(
          asOf: now,
          roadmap: RoadmapModel(
            id: 'r1',
            studentId: 's1',
            goal: 'Goal',
            createdAt: DateTime(2026, 6, 1),
            milestones: [
              MilestoneModel(
                id: 'm1',
                title: 'Chapter one',
                deadline: DateTime(2026, 6, 10),
                order: 1,
              ),
              MilestoneModel(
                id: 'm2',
                title: 'Chapter two',
                deadline: DateTime(2026, 6, 20),
                order: 2,
              ),
            ],
          ),
        ),
      ));

      expect(find.textContaining('M1 · Chapter one'), findsOneWidget);
      expect(find.textContaining('M2 · Chapter two'), findsOneWidget);
    });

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
      final dot = milestoneDots(tester).single;
      expect(
        dot.color,
        Theme.of(tester.element(find.byType(MilestoneTimeline)))
            .colorScheme
            .error,
      );
      expect(dot.border!.top.width, 2);
    });

    for (final mode in [Brightness.light, Brightness.dark]) {
      testWidgets(
          'connector track keeps >= 3:1 contrast against the card in '
          '${mode.name} theme', (tester) async {
        final theme = mode == Brightness.light
            ? AppTheme.lightTheme()
            : AppTheme.darkTheme();
        final now = DateTime.now();
        await tester.pumpWidget(buildApp(
          Card(
            child: MilestoneTimeline(
              roadmap: RoadmapModel(
                id: 'r1',
                studentId: 's1',
                goal: 'Goal',
                createdAt: now.subtract(const Duration(days: 30)),
                targetCompletionDate: now.add(const Duration(days: 30)),
                milestones: [
                  MilestoneModel(
                    id: 'm1',
                    title: 'Done',
                    deadline: now.subtract(const Duration(days: 10)),
                    order: 1,
                    isCompleted: true,
                  ),
                  MilestoneModel(
                    id: 'm2',
                    title: 'Overdue',
                    deadline: now.subtract(const Duration(days: 5)),
                    order: 2,
                  ),
                  MilestoneModel(
                    id: 'm3',
                    title: 'Upcoming',
                    deadline: now.add(const Duration(days: 5)),
                    order: 3,
                  ),
                ],
              ),
            ),
          ),
          theme: theme,
        ));

        final track = tester
            .widget<Container>(find.byKey(MilestoneTimeline.trackKey))
            .decoration as BoxDecoration;
        final cardColor = theme.cardTheme.color!;
        expect(
          contrastRatio(track.color!, cardColor),
          greaterThanOrEqualTo(3.0),
          reason: 'track ${track.color} on card $cardColor',
        );

        final dots = milestoneDots(tester).toList();
        expect(dots, hasLength(3));
        expect(dots.map((d) => d.color).toSet(), {
          theme.colorScheme.primary,
          theme.colorScheme.error,
          theme.colorScheme.tertiary,
        });
        for (final dot in dots) {
          expect(dot.border!.top.color, theme.colorScheme.surface);
          expect(dot.border!.top.width, 2);
        }
      });
    }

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
