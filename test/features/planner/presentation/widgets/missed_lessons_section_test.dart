import 'package:flutter/material.dart';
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
import 'package:studyking/features/planner/presentation/widgets/missed_lessons_section.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakePlannerService extends PlannerService {
  _FakePlannerService() : super(lessonAgentService: null, localeName: 'en');

  int dismissAllMissedCalls = 0;

  @override
  Future<Result<void>> dismissAllMissed() async {
    dismissAllMissedCalls++;
    return Result.success(null);
  }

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

Widget buildApp(Widget widget,
    {PlannerState? state, PlannerService? service}) {
  final plannerService = service ?? _FakePlannerService();
  return ProviderScope(
    overrides: [
      if (state == null)
        plannerServiceProvider.overrideWithValue(plannerService)
      else
        plannerProvider.overrideWith(
            (ref) => _SeededPlannerNotifier(state, plannerService)),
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
  _SeededPlannerNotifier(PlannerState initial, PlannerService service)
      : super(service) {
    state = initial;
  }
}

void main() {
  group('MissedLessonsSection', () {
    testWidgets('shows all caught up when no missed lessons', (tester) async {
      await tester.pumpWidget(buildApp(const MissedLessonsSection()));

      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('renders without error', (tester) async {
      await tester.pumpWidget(buildApp(const MissedLessonsSection()));

      expect(tester.takeException(), isNull);
    });

    testWidgets('shows the date of each missed lesson, not only the time',
        (tester) async {
      final lessons = [
        Session(
          id: 'missed-a',
          studentId: 'student-1',
          topicId: 'topic-a',
          startTime: DateTime(2026, 12, 15, 9),
        ),
        Session(
          id: 'missed-b',
          studentId: 'student-1',
          topicId: 'topic-b',
          startTime: DateTime(2026, 12, 20, 9),
        ),
      ];
      await tester.pumpWidget(buildApp(
        const MissedLessonsSection(),
        state: PlannerState(missedLessons: lessons),
      ));

      final firstDate = DateFormat.MMMd('en').format(lessons[0].startTime);
      final secondDate = DateFormat.MMMd('en').format(lessons[1].startTime);
      final time = DateFormat.jm('en').format(lessons[0].startTime);
      expect(firstDate, isNot(secondDate));
      expect(find.textContaining(firstDate), findsOneWidget);
      expect(find.textContaining(secondDate), findsOneWidget);
      expect(find.textContaining(time), findsNWidgets(2));
    });

    testWidgets(
        'dismiss all asks first: cancel keeps the lessons, confirm dismisses',
        (tester) async {
      final service = _FakePlannerService();
      final lessons = List.generate(
        4,
        (i) => Session(
          id: 'missed-$i',
          studentId: 'student-1',
          topicId: 'topic-$i',
          startTime: DateTime(2026, 12, 10, 9),
        ),
      );
      await tester.pumpWidget(buildApp(
        const MissedLessonsSection(),
        state: PlannerState(missedLessons: lessons),
        service: service,
      ));

      await tester.tap(find.widgetWithText(TextButton, 'Dismiss All Missed'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
          find.textContaining('Dismiss all missed lessons?'), findsOneWidget);
      expect(service.dismissAllMissedCalls, 0);

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(service.dismissAllMissedCalls, 0);

      await tester.tap(find.widgetWithText(TextButton, 'Dismiss All Missed'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(service.dismissAllMissedCalls, 1);
    });

    testWidgets('shows an error with retry, not all caught up, when the read '
        'failed', (tester) async {
      // #525: a failed session read must never render as "all caught up".
      await tester.pumpWidget(buildApp(
        const MissedLessonsSection(),
        state: const PlannerState(missedLessonsFailed: true),
      ));

      expect(find.byIcon(Icons.check_circle), findsNothing);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // Retry re-runs the read (the unawaited reload) and the section
      // recovers to the caught-up state once the fake succeeds.
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong'), findsNothing);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });
  });
}
