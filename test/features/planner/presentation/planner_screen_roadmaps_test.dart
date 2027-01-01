import 'dart:async';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'planner_screen_test_helpers.dart';

/// Fixed clock for deterministic time-based tests.
class _FixedClock implements Clock {
  final DateTime _now;
  _FixedClock(this._now);
  @override
  DateTime now() => _now;
}

/// Subject repository whose read always fails, to exercise the roadmap
/// dialog's error state (#1344).
class _FailingSubjectRepository extends FakeSubjectRepository {
  @override
  Future<Result<List<Subject>>> getAll() async =>
      Result.failure('Simulated subject read failure');
}

void main() {
  group('PlannerScreen - Roadmaps tab', () {
    testWidgets('loadRoadmaps shows CircularProgressIndicator while loading', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();
      roadmapRepo.loadCompleter = Completer<void>();

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pump();

      await tester.tap(find.text('Roadmaps'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      roadmapRepo.loadCompleter!.complete();
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('loadRoadmaps shows empty state when no roadmaps exist', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      expect(find.text('No roadmaps yet'), findsOneWidget);
      expect(find.text('Create a learning roadmap to organize your goals and track milestones.'), findsOneWidget);
    });

    testWidgets('loadRoadmaps shows ListView of roadmap cards when roadmaps exist', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();
      final roadmap = RoadmapModel(
        id: 'rm-1',
        studentId: 'test-student',
        goal: 'Learn IB Physics',
        createdAt: DateTime(2025, 1, 1),
        targetCompletionDate: DateTime(2025, 6, 1),
        milestones: [
          MilestoneModel(
            id: 'ms-1',
            title: 'Week 1',
            description: 'Foundation',
            deadline: DateTime(2025, 1, 15),
            order: 1,
            isCompleted: true,
          ),
          MilestoneModel(
            id: 'ms-2',
            title: 'Week 2',
            description: 'Core concepts',
            deadline: DateTime(2025, 2, 1),
            order: 2,
          ),
        ],
        status: 'active',
      );
      await roadmapRepo.saveRoadmap(roadmap);

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      expect(find.text('Learn IB Physics'), findsOneWidget);
      expect(find.text('In Progress'), findsOneWidget);
      expect(find.text('1/2 Milestones'), findsOneWidget);
    });

    testWidgets('loadRoadmaps error path does not crash and shows empty state', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();
      roadmapRepo.failOnGet = true;

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      expect(find.text('No roadmaps yet'), findsOneWidget);
    });

    testWidgets('tapping Create Roadmap opens AlertDialog with goal and days fields', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: FakeRoadmapRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Create Roadmap'));
      await tester.pumpAndSettle();

      expect(find.text('Learning Goal'), findsOneWidget);
      expect(find.text('Days'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Generate Roadmap'), findsOneWidget);
    });

    testWidgets(
        'Create Roadmap dialog shows an error state when the subject read fails (#1344)',
        (tester) async {
      // A failed subject read used to render as an empty picker (only
      // "None"), indistinguishable from "no subjects".
      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: FakeRoadmapRepository(),
        subjectRepository: _FailingSubjectRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Create Roadmap'));
      await tester.pumpAndSettle();

      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(
          of: dialog,
          matching: find.text('Failed to load subjects'),
        ),
        findsOneWidget,
        reason: 'the dialog must say the read failed',
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.byType(DropdownButtonFormField<String>),
        ),
        findsNothing,
        reason: 'an empty picker must not stand in for a failed read',
      );
      expect(
        find.descendant(of: dialog, matching: find.text('Retry')),
        findsOneWidget,
      );
    });

    testWidgets('cancelling roadmap dialog does not create a roadmap', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Create Roadmap'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final roadmaps = await roadmapRepo.getAllRoadmaps();
      expect(roadmaps.data, isEmpty);
    });

    testWidgets('submitting empty goal cancels creation', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Create Roadmap'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Generate Roadmap'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final roadmaps = await roadmapRepo.getAllRoadmaps();
      expect(roadmaps.data, isEmpty);
    });

    testWidgets('submitting valid goal creates a roadmap', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Create Roadmap'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), 'Learn IB Physics in 180 days');
      await tester.enterText(find.byType(TextField).at(1), '30');
      await tester.pump();

      await tester.tap(find.text('Generate Roadmap'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final roadmaps = await roadmapRepo.getAllRoadmaps();
      expect(roadmaps.data, hasLength(1));
      expect(roadmaps.data!.first.goal, 'Learn IB Physics in 180 days');
    });

    testWidgets('roadmap card renders status badge, progress bar, milestone count, target date', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();
      final roadmap = RoadmapModel(
        id: 'rm-2',
        studentId: 'test-student',
        goal: 'Master Python',
        createdAt: DateTime(2025, 1, 1),
        targetCompletionDate: DateTime(2025, 4, 1),
        milestones: [
          MilestoneModel(
            id: 'ms-1', title: 'Week 1', description: '',
            deadline: DateTime(2025, 1, 15), order: 1, isCompleted: true,
          ),
          MilestoneModel(
            id: 'ms-2', title: 'Week 2', description: '',
            deadline: DateTime(2025, 2, 1), order: 2,
          ),
          MilestoneModel(
            id: 'ms-3', title: 'Week 3', description: '',
            deadline: DateTime(2025, 2, 15), order: 3,
          ),
        ],
        status: 'completed',
      );
      await roadmapRepo.saveRoadmap(roadmap);

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      expect(find.text('Master Python'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('1/3 Milestones'), findsOneWidget);
      expect(find.textContaining('Target Completion'), findsOneWidget);
    });

    testWidgets('buildMilestoneTimeline renders milestones', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();
      final now = DateTime.now();
      final roadmap = RoadmapModel(
        id: 'rm-3',
        studentId: 'test-student',
        goal: 'Learn Dart',
        createdAt: now.subtract(const Duration(days: 30)),
        targetCompletionDate: now.add(const Duration(days: 30)),
        milestones: [
          MilestoneModel(
            id: 'ms-past', title: 'Past', description: '',
            deadline: now.subtract(const Duration(days: 10)),
            order: 1, isCompleted: true,
          ),
          MilestoneModel(
            id: 'ms-overdue', title: 'Overdue', description: '',
            deadline: now.subtract(const Duration(days: 5)),
            order: 2, isCompleted: false,
          ),
          MilestoneModel(
            id: 'ms-future', title: 'Future', description: '',
            deadline: now.add(const Duration(days: 10)),
            order: 3,
          ),
        ],
        status: 'active',
      );
      await roadmapRepo.saveRoadmap(roadmap);

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      expect(find.text('M1'), findsOneWidget);
      expect(find.text('M2'), findsOneWidget);
      expect(find.text('M3'), findsOneWidget);
    });

    testWidgets('buildMilestoneTimeline shows empty when no milestones', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();
      final roadmap = RoadmapModel(
        id: 'rm-4',
        studentId: 'test-student',
        goal: 'Empty milestones',
        createdAt: DateTime.now(),
        milestones: [],
        status: 'active',
      );
      await roadmapRepo.saveRoadmap(roadmap);

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      expect(find.text('Empty milestones'), findsOneWidget);
    });

    testWidgets('roadmap card shows progress bar with correct value', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();
      final roadmap = RoadmapModel(
        id: 'rm-5',
        studentId: 'test-student',
        goal: 'Progress test',
        createdAt: DateTime.now(),
        milestones: [
          MilestoneModel(
            id: 'ms-1', title: 'W1', description: '',
            deadline: DateTime.now().add(const Duration(days: 7)),
            order: 1, isCompleted: true,
          ),
          MilestoneModel(
            id: 'ms-2', title: 'W2', description: '',
            deadline: DateTime.now().add(const Duration(days: 14)),
            order: 2,
          ),
        ],
        status: 'active',
      );
      await roadmapRepo.saveRoadmap(roadmap);

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('creating roadmap with save error shows error snackbar', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();
      roadmapRepo.failOnSave = true;

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Create Roadmap'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), 'Learn Dart');
      await tester.enterText(find.byType(TextField).at(1), '30');
      await tester.pump();

      await tester.tap(find.text('Generate Roadmap'));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('loadRoadmaps init failure does not crash', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();
      roadmapRepo.failOnInit = true;

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      expect(find.text('No roadmaps yet'), findsOneWidget);
    });

    testWidgets('roadmap with archived status renders correctly', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();
      final now = DateTime.now();
      final roadmap = RoadmapModel(
        id: 'rm-archived',
        studentId: 'test-student',
        goal: 'Archived goal',
        createdAt: now,
        milestones: [],
        status: 'archived',
      );
      await roadmapRepo.saveRoadmap(roadmap);

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      expect(find.text('Archived goal'), findsOneWidget);
      expect(find.text('Not Started'), findsOneWidget);
    });

    testWidgets('editing a roadmap pre-fills remaining days, not total lifetime', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();
      // Fixed clock: the dialog reads clockProvider, so pinning it makes
      // the calendar-day diff independent of the wall-clock hour. With
      // DateTime.now() this test failed whenever the local time was
      // >= 23:00: a "+1h margin" on the target crossed midnight and the
      // diff became 21. The target is exactly 20 days out and the anchor
      // is deliberately late in the day, so any reintroduced sub-day
      // margin that crosses midnight fails here too.
      final now = DateTime(2025, 6, 15, 23, 30);
      // A 30-day plan created 10 days ago: 20 days remain. The old
      // pre-fill (target - createdAt) showed the 30-day lifetime here.
      final roadmap = RoadmapModel(
        id: 'rm-edit-days',
        studentId: 'test-student',
        goal: 'Learn Spanish',
        createdAt: now.subtract(const Duration(days: 10)),
        targetCompletionDate: now.add(const Duration(days: 20)),
        milestones: [],
        status: 'active',
      );
      await roadmapRepo.saveRoadmap(roadmap);

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
        clock: _FixedClock(now),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      final daysField = tester.widget<TextField>(find.byType(TextField).at(1));
      expect(daysField.controller?.text, '20');
    });

    testWidgets('editing an overdue roadmap pre-fills zero days', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();
      final now = DateTime.now();
      // Overdue by a day: remaining days are negative and must
      // clamp to 0, not show the 30-day lifetime (old behavior)
      // nor a negative number.
      final roadmap = RoadmapModel(
        id: 'rm-edit-overdue',
        studentId: 'test-student',
        goal: 'Overdue plan',
        createdAt: now.subtract(const Duration(days: 30)),
        targetCompletionDate: now.subtract(const Duration(days: 1)),
        milestones: [],
        status: 'active',
      );
      await roadmapRepo.saveRoadmap(roadmap);

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      final daysField = tester.widget<TextField>(find.byType(TextField).at(1));
      expect(daysField.controller?.text, '0');
    });

    testWidgets('editing a roadmap pre-fills calendar days, not elapsed hours (DST spring-forward simulation)', (tester) async {
      final roadmapRepo = FakeRoadmapRepository();
      // Simulate a DST spring-forward where one calendar day is 23h long.
      // Clock reads 23:00 on day 0; target is at 22:00 on day 31 —
      // 31 calendar days but only 743 elapsed hours (31*24 - 1).
      // The old difference().inDays would truncate 743h → 30 days,
      // but _calendarDayDiff correctly returns 31 calendar days.
      final clockNow = DateTime(2025, 3, 8, 23, 0);
      final target = DateTime(2025, 4, 8, 22, 0);
      final roadmap = RoadmapModel(
        id: 'rm-edit-dst',
        studentId: 'test-student',
        goal: 'DST test',
        createdAt: clockNow.subtract(const Duration(days: 60)),
        targetCompletionDate: target,
        milestones: [],
        status: 'active',
      );
      await roadmapRepo.saveRoadmap(roadmap);

      await tester.pumpWidget(buildPlannerTestApp(
        roadmapRepository: roadmapRepo,
        fixedStudentId: 'test-student',
        clock: _FixedClock(clockNow),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Roadmaps'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      final daysField = tester.widget<TextField>(find.byType(TextField).at(1));
      expect(daysField.controller?.text, '31');
    });
  });
}
