import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/presentation/widgets/scheduled_lessons_section.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakePlannerService extends PlannerService {
  _FakePlannerService() : super(lessonAgentService: null, localeName: 'en');

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async {
    return Result.success(null);
  }

  @override
  Future<Result<List<RoadmapModel>>> loadRoadmaps() async {
    return Result.success([]);
  }

  @override
  Future<Result<List<PendingActionModel>>> loadPendingActions() async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Session>>> getScheduledLessons() async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Session>>> getMissedLessons() async {
    return Result.success([]);
  }

  @override
  Future<Result<Map<String, int>>> getAdherenceMetrics() async {
    return Result.success({});
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getAdherenceRecords() async {
    return Result.success([]);
  }
}

Widget buildApp(Widget widget, {PlannerState? state}) {
  return ProviderScope(
    overrides: [
      if (state == null)
        plannerServiceProvider.overrideWithValue(_FakePlannerService())
      else
        plannerProvider.overrideWith((ref) => _SeededPlannerNotifier(state)),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: widget),
    ),
  );
}

class _SeededPlannerNotifier extends PlannerNotifier {
  _SeededPlannerNotifier(PlannerState initial) : super(_FakePlannerService()) {
    state = initial;
  }
}

void main() {
  group('ScheduledLessonsSection', () {
    testWidgets('returns SizedBox.shrink when no scheduled lessons', (tester) async {
      await tester.pumpWidget(buildApp(const ScheduledLessonsSection()));

      expect(find.byType(SizedBox), findsOneWidget);
    });

    testWidgets('renders without error', (tester) async {
      await tester.pumpWidget(buildApp(const ScheduledLessonsSection()));

      expect(tester.takeException(), isNull);
    });

    testWidgets('shows the date so lessons on different days are distinguishable',
        (tester) async {
      final lessons = [
        Session(
          id: 'lesson-a',
          studentId: 'student-1',
          topicId: 'topic-a',
          startTime: DateTime(2026, 12, 15, 9),
        ),
        Session(
          id: 'lesson-b',
          studentId: 'student-1',
          topicId: 'topic-b',
          startTime: DateTime(2026, 12, 20, 9),
        ),
      ];
      await tester.pumpWidget(buildApp(
        const ScheduledLessonsSection(),
        state: PlannerState(scheduledLessons: lessons),
      ));

      final firstDate = DateFormat.MMMd('en').format(lessons[0].startTime);
      final secondDate = DateFormat.MMMd('en').format(lessons[1].startTime);
      final time = DateFormat.jm('en').format(lessons[0].startTime);
      expect(firstDate, isNot(secondDate));
      expect(find.textContaining(firstDate), findsOneWidget);
      expect(find.textContaining(secondDate), findsOneWidget);
      expect(find.textContaining(time), findsNWidgets(2));
    });

    testWidgets('"more lessons" lists every scheduled lesson across topics',
        (tester) async {
      final topicIds = ['topic-a', 'topic-b', 'topic-c', 'topic-a', 'topic-b'];
      final lessons = [
        for (final (index, topicId) in topicIds.indexed)
          Session(
            id: 'lesson-$index',
            studentId: 'student-1',
            topicId: topicId,
            tutorMetadata: TutorMetadata(topicTitle: 'Lesson $index'),
            startTime: DateTime(2026, 12, 15 + index, 9),
          ),
      ];
      await tester.pumpWidget(buildApp(
        const ScheduledLessonsSection(),
        state: PlannerState(scheduledLessons: lessons),
      ));

      // Only the first three render inline; the rest hide behind the button.
      expect(find.text('Lesson 0'), findsOneWidget);
      expect(find.text('Lesson 4'), findsNothing);

      await tester.tap(find.text('2 more...'));
      await tester.pumpAndSettle();

      // The destination is unfiltered: every lesson is reachable, including
      // the ones from other topics, so the count is no longer a lie.
      final sheet = find.byType(BottomSheet);
      expect(sheet, findsOneWidget);
      final sheetList = find
          .descendant(of: sheet, matching: find.byType(Scrollable))
          .last;
      for (var i = 0; i < lessons.length; i++) {
        final tile = find.descendant(of: sheet, matching: find.text('Lesson $i'));
        await tester.scrollUntilVisible(tile, 60, scrollable: sheetList);
        expect(tile, findsOneWidget);
      }
    });
  });
}
