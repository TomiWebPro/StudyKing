import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/presentation/widgets/pace_adjustment_card.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/slider_semantics.dart';

import '../../../../helpers/fakes.dart' show FakePlanAdherenceOrchestrator;

/// True when the local zone observes the 2026-03-08 US
/// spring-forward (a 23h day), e.g. America/New_York. The
/// estimated-finish DST regression below can only reproduce the
/// elapsed-time date-skipping under such a zone; in zones without
/// that transition it is skipped.
bool _zoneObserves2026UsSpringForward() {
  return DateTime(2026, 3, 9).difference(DateTime(2026, 3, 8)) ==
      const Duration(hours: 23);
}

class _FakePlannerService extends PlannerService {
  _FakePlannerService({PersonalLearningPlan? plan})
      : _plan = plan,
        super(
          lessonAgentService: null,
          localeName: 'en',
          fixedStudentId: 'student-1',
          // switchActivePlan reloads plan-scoped data (#3759), which reads
          // adherence; keep the widget test off the real Hive-backed service.
          planOrchestrator: FakePlanAdherenceOrchestrator(),
        );

  final PersonalLearningPlan? _plan;
  final List<double> adjustPaceTargets = [];
  final List<String> updatedGoalSubjectIds = [];
  final List<double> updatedGoalHours = [];

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async {
    return Result.success(_plan);
  }

  @override
  Future<Result<List<RoadmapModel>>> loadRoadmaps() async {
    return Result.success([]);
  }

  @override
  Future<Result<List<PendingActionModel>>> loadActionsNeedingReview() async =>
      Result.success(const []);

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

  @override
  Future<Result<void>> adjustPace(
    double newTargetMinutesPerDay, {
    bool recalculateDuration = false,
  }) async {
    adjustPaceTargets.add(newTargetMinutesPerDay);
    return Result.success(null);
  }

  @override
  Future<Result<void>> updateSyllabusGoalHours(
    String subjectId,
    double targetHoursPerDay,
  ) async {
    updatedGoalSubjectIds.add(subjectId);
    updatedGoalHours.add(targetHoursPerDay);
    return Result.success(null);
  }
}

/// Serves a different plan after `switchActivePlan`, mimicking the real
/// notifier swapping `state.plan` in place while the card keeps its State.
class _PlanSwitchingFakePlannerService extends _FakePlannerService {
  _PlanSwitchingFakePlannerService({
    required Map<String, PersonalLearningPlan> plans,
    required String activePlanId,
  })  : _plans = plans,
        _activePlanId = activePlanId,
        super(plan: plans[activePlanId]);

  final Map<String, PersonalLearningPlan> _plans;
  String _activePlanId;

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async {
    return Result.success(_plans[_activePlanId]);
  }

  @override
  Future<Result<void>> setActivePlanId(String planId) async {
    _activePlanId = planId;
    return Result.success(null);
  }
}

PersonalLearningPlan _singleSubjectPlan({
  String planId = 'plan-1',
  double targetMinutesPerDay = 180.0,
}) {
  return PersonalLearningPlan(
    studentId: 'student-1',
    planId: planId,
    generatedAt: DateTime(2026, 1, 1),
    dailyPlans: [
      DailyPlan(
        date: DateTime(2026, 1, 1),
        dayNumber: 1,
        priorityTopics: [],
        reviewQuestionIds: [],
        stretchGoalQuestionIds: [],
        targetQuestions: 15,
        targetMinutes: 180,
      ),
    ],
    summary: PlanSummary(
      totalQuestions: 30,
      totalMinutes: 360,
      newTopics: 2,
      reviewTopics: 0,
      estimatedCoverage: 0.5,
      focusAreas: [],
    ),
    recommendations: [],
    targetMinutesPerDay: targetMinutesPerDay,
    targetQuestionsPerDay: 15,
    metadata: {
      'syllabus_goals': [
        {
          'subjectId': 'math',
          'subjectTitle': 'Math',
          'targetDays': 30,
          'targetHoursPerDay': 3,
        },
      ],
    },
  );
}

PersonalLearningPlan _twoSubjectPlan({int mathHours = 2, int physicsHours = 1}) {
  return PersonalLearningPlan(
    studentId: 'student-1',
    planId: 'plan-1',
    generatedAt: DateTime(2026, 1, 1),
    dailyPlans: [
      DailyPlan(
        date: DateTime(2026, 1, 1),
        dayNumber: 1,
        priorityTopics: [],
        reviewQuestionIds: [],
        stretchGoalQuestionIds: [],
        targetQuestions: 15,
        targetMinutes: 180,
      ),
    ],
    summary: PlanSummary(
      totalQuestions: 30,
      totalMinutes: 360,
      newTopics: 2,
      reviewTopics: 0,
      estimatedCoverage: 0.5,
      focusAreas: [],
    ),
    recommendations: [],
    targetMinutesPerDay: 180.0,
    targetQuestionsPerDay: 15,
    metadata: {
      'syllabus_goals': [
        {
          'subjectId': 'math',
          'subjectTitle': 'Math',
          'targetDays': 30,
          'targetHoursPerDay': mathHours,
        },
        {
          'subjectId': 'physics',
          'subjectTitle': 'Physics',
          'targetDays': 30,
          'targetHoursPerDay': physicsHours,
        },
      ],
    },
  );
}

class _FixedClock implements Clock {
  _FixedClock(this._now);

  final DateTime _now;

  @override
  DateTime now() => _now;
}

Widget buildApp(Widget widget, PlannerService service,
    {Locale locale = const Locale('en'), Clock? clock}) {
  return ProviderScope(
    overrides: [
      plannerServiceProvider.overrideWithValue(service),
      if (clock != null) clockProvider.overrideWithValue(clock),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(body: widget),
    ),
  );
}

void main() {
  group('PaceAdjustmentCard', () {
    testWidgets('shows no plan message when plan is null', (tester) async {
      await tester.pumpWidget(buildApp(const PaceAdjustmentCard(), _FakePlannerService()));

      expect(find.text('No study plan yet'), findsOneWidget);
      expect(find.byIcon(Icons.rocket_launch), findsOneWidget);
    });

    testWidgets('renders without error', (tester) async {
      await tester.pumpWidget(buildApp(const PaceAdjustmentCard(), _FakePlannerService()));

      expect(tester.takeException(), isNull);
    });

    testWidgets('single-subject slider uses the shared pace range constants',
        (tester) async {
      await tester.pumpWidget(
        buildApp(
          const PaceAdjustmentCard(),
          _FakePlannerService(plan: _singleSubjectPlan()),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaceAdjustmentCard)),
        listen: false,
      );
      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();

      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.min, PlannerService.minPaceMinutesPerDay / 60.0);
      expect(slider.max, PlannerService.maxPaceMinutesPerDay / 60.0);
    });

    testWidgets('renders one slider per syllabus goal for multi-subject plans',
        (tester) async {
      await tester.pumpWidget(
        buildApp(const PaceAdjustmentCard(), _FakePlannerService(plan: _twoSubjectPlan())),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaceAdjustmentCard)),
        listen: false,
      );
      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();

      expect(find.text('Math'), findsOneWidget);
      expect(find.text('Physics'), findsOneWidget);
      expect(find.text('Daily pace'), findsNWidgets(2));
      expect(find.text('2h/day'), findsOneWidget);
      expect(find.text('1h/day'), findsOneWidget);
      expect(find.textContaining('Hours/Day'), findsNothing);
      expect(find.byType(Slider), findsNWidgets(2));
    });

    testWidgets('sliders expose accessible names (#3423)', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        buildApp(const PaceAdjustmentCard(), _FakePlannerService(plan: _twoSubjectPlan())),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaceAdjustmentCard)),
        listen: false,
      );
      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();

      final sliders = find.byType(Slider);
      expect(sliders, findsNWidgets(2));
      final labels = <String>[];
      for (var i = 0; i < 2; i++) {
        final semantics = sliderSemantics(tester, sliders.at(i));
        expect(semantics.getSemanticsData().hasAction(SemanticsAction.increase), isTrue);
        labels.add(semantics.label);
      }
      expect(labels.any((l) => l.startsWith('Math')), isTrue, reason: 'labels: $labels');
      expect(labels.any((l) => l.startsWith('Physics')), isTrue, reason: 'labels: $labels');
      handle.dispose();
    });

    testWidgets('localizes the estimated finish label for the es locale',
        (tester) async {
      await tester.pumpWidget(
        buildApp(
          const PaceAdjustmentCard(),
          _FakePlannerService(plan: _singleSubjectPlan()),
          locale: const Locale('es'),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaceAdjustmentCard)),
        listen: false,
      );
      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();

      expect(find.text('Ritmo diario'), findsOneWidget);
      expect(find.text('3 h/día'), findsOneWidget);
      expect(find.textContaining('Horas/día'), findsNothing);
      expect(
        find.textContaining('Estimación de finalización'),
        findsOneWidget,
      );
    });

    testWidgets('estimated finish counts calendar days, not elapsed '
        '24h periods, across spring-forward', (tester) async {
      // Regression: _estimateCompletionDate advanced the plan's first
      // date with elapsed-time `add(Duration(days: n))`. Anchored at
      // 23:30 on the eve of the 2026-03-08 spring-forward, one elapsed
      // day crosses the +1h shift and lands on 2026-03-09 00:30 EDT,
      // skipping the transition day — so a 1-day plan showed a finish
      // date of March 9 instead of the correct March 8.
      if (!_zoneObserves2026UsSpringForward()) return;

      final plan = PersonalLearningPlan(
        studentId: 'student-1',
        planId: 'plan-dst',
        generatedAt: DateTime(2026, 3, 7, 23, 30),
        dailyPlans: [
          DailyPlan(
            date: DateTime(2026, 3, 7, 23, 30),
            dayNumber: 1,
            priorityTopics: [],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 5,
            targetMinutes: 60,
          ),
        ],
        summary: PlanSummary(
          totalQuestions: 5,
          totalMinutes: 60,
          newTopics: 1,
          reviewTopics: 0,
          estimatedCoverage: 0.5,
          focusAreas: [],
        ),
        recommendations: [],
        targetMinutesPerDay: 60.0,
        targetQuestionsPerDay: 5,
        metadata: {
          'syllabus_goals': [
            {
              'subjectId': 'math',
              'subjectTitle': 'Math',
              'targetDays': 1,
              'targetHoursPerDay': 1,
            },
          ],
        },
      );

      await tester.pumpWidget(
        buildApp(
          const PaceAdjustmentCard(),
          _FakePlannerService(plan: plan),
          clock: _FixedClock(DateTime(2026, 3, 7, 23, 30)),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaceAdjustmentCard)),
        listen: false,
      );
      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();

      // targetMinutesPerDay = 60 -> 1.0 h/day; totalMinutes = 60 ->
      // daysNeeded = ceil(60 / (1 * 60)) = 1, so the finish is the
      // calendar day after the 2026-03-07 anchor: 2026-03-08. Under
      // the old elapsed-time arithmetic it landed on 2026-03-09.
      final mar8 = DateFormat.yMd('en').format(DateTime(2026, 3, 8));
      final mar9 = DateFormat.yMd('en').format(DateTime(2026, 3, 9));
      expect(find.textContaining(mar8), findsOneWidget);
      expect(find.textContaining(mar9), findsNothing);
    });

    testWidgets('estimated finish counts remaining work from today, so a '
        'partially elapsed plan never shows a past date', (tester) async {
      // 30-day, 60-min/day plan that started 20 days ago; the student now
      // drags the pace to 8h/day. Anchoring at the plan start and dividing
      // the full 1800 min would show plan day 4 (2026-05-30) - 16 days in
      // the past.
      final today = DateTime(2026, 6, 15, 10, 0);
      final plan = PersonalLearningPlan(
        studentId: 'student-1',
        planId: 'plan-elapsed',
        generatedAt: DateTime(2026, 5, 26),
        dailyPlans: List.generate(
          30,
          (i) => DailyPlan(
            date: DateTime(2026, 5, 26 + i),
            dayNumber: i + 1,
            priorityTopics: [],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 5,
            targetMinutes: 60,
          ),
        ),
        summary: PlanSummary(
          totalQuestions: 150,
          totalMinutes: 1800,
          newTopics: 30,
          reviewTopics: 0,
          estimatedCoverage: 0.5,
          focusAreas: [],
        ),
        recommendations: [],
        targetMinutesPerDay: 480.0,
        targetQuestionsPerDay: 5,
        metadata: {
          'syllabus_goals': [
            {
              'subjectId': 'math',
              'subjectTitle': 'Math',
              'targetDays': 30,
              'targetHoursPerDay': 8,
            },
          ],
        },
      );

      await tester.pumpWidget(
        buildApp(
          const PaceAdjustmentCard(),
          _FakePlannerService(plan: plan),
          clock: _FixedClock(today),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaceAdjustmentCard)),
        listen: false,
      );
      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();

      // Remaining: 2026-06-15 .. 2026-06-24 = 10 days * 60 min = 600 min.
      // At 8h/day: ceil(600 / 480) = 2 days -> 2026-06-17.
      final jun17 = DateFormat.yMd('en').format(DateTime(2026, 6, 17));
      final oldPastResult = DateFormat.yMd('en').format(DateTime(2026, 5, 30));
      expect(find.textContaining(jun17), findsOneWidget);
      expect(find.textContaining(oldPastResult), findsNothing);
    });

    testWidgets('estimated finish is today when the whole plan has elapsed',
        (tester) async {
      final today = DateTime(2026, 6, 15, 10, 0);
      final plan = _singleSubjectPlan();
      await tester.pumpWidget(
        buildApp(
          const PaceAdjustmentCard(),
          _FakePlannerService(plan: plan),
          clock: _FixedClock(today),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaceAdjustmentCard)),
        listen: false,
      );
      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();

      final todayLabel = DateFormat.yMd('en').format(today);
      expect(find.textContaining(todayLabel), findsOneWidget);
    });

    testWidgets('dragging a per-subject slider updates that subject goal, '
        'not the global pace', (tester) async {
      final fake = _FakePlannerService(plan: _twoSubjectPlan());
      await tester.pumpWidget(buildApp(const PaceAdjustmentCard(), fake));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaceAdjustmentCard)),
        listen: false,
      );
      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();

      await tester.drag(find.byType(Slider).at(0), const Offset(150, 0));
      await tester.pumpAndSettle();

      // The dragged subject's goal is updated through the per-goal path
      // exactly once per drag (onChanged ticks only update the local draft;
      // onChangeEnd persists)...
      expect(fake.updatedGoalSubjectIds, ['math']);
      expect(fake.updatedGoalHours, hasLength(1));
      // ...and the global pace is NOT overwritten with the single
      // subject's hours (the old bug called adjustPace with goal*60).
      expect(fake.adjustPaceTargets, isEmpty);
    });

    testWidgets('a per-subject drag only persists when the drag ends',
        (tester) async {
      final fake = _FakePlannerService(plan: _twoSubjectPlan());
      await tester.pumpWidget(buildApp(const PaceAdjustmentCard(), fake));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaceAdjustmentCard)),
        listen: false,
      );
      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(Slider).at(0)),
      );
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();

      // Mid-drag ticks update only the local draft: no service write, so
      // no plan reload and no snackbar per tick.
      expect(fake.updatedGoalHours, isEmpty);

      await gesture.up();
      await tester.pumpAndSettle();

      expect(fake.updatedGoalHours, hasLength(1));
    });

    testWidgets('per-subject sliders only offer whole-hour steps',
        (tester) async {
      await tester.pumpWidget(
        buildApp(
          const PaceAdjustmentCard(),
          _FakePlannerService(plan: _twoSubjectPlan()),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaceAdjustmentCard)),
        listen: false,
      );
      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();

      // SyllabusGoal.targetHoursPerDay is an int, so the slider must
      // not offer values the model cannot represent exactly.
      final sliders = find.byType(Slider);
      expect(sliders, findsNWidgets(2));
      for (final element in sliders.evaluate()) {
        final config = element.widget as Slider;
        expect(config.min, 1.0);
        expect(config.max, 8.0);
        expect(config.divisions, 7);
        expect(config.value, config.value.round());
      }
    });

    testWidgets('dragging a per-subject slider only produces '
        'whole-hour goal values', (tester) async {
      final fake = _FakePlannerService(plan: _twoSubjectPlan());
      await tester.pumpWidget(buildApp(const PaceAdjustmentCard(), fake));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaceAdjustmentCard)),
        listen: false,
      );
      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();

      await tester.drag(find.byType(Slider).at(0), const Offset(150, 0));
      await tester.pumpAndSettle();

      expect(fake.updatedGoalHours, isNotEmpty);
      // Half-hour values would round up to the next full hour on save
      // (SyllabusGoal.targetHoursPerDay is an int), inflating the goal.
      for (final hours in fake.updatedGoalHours) {
        expect(hours, hours.round());
      }
    });

    testWidgets('apply persists the sum of per-subject hours, not the average',
        (tester) async {
      final fake = _FakePlannerService(plan: _twoSubjectPlan());
      await tester.pumpWidget(buildApp(const PaceAdjustmentCard(), fake));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaceAdjustmentCard)),
        listen: false,
      );
      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Save'));
      await tester.pumpAndSettle();

      // Math 2h + Physics 1h = 3h = 180 min (the sum), not 90 min (average).
      expect(fake.adjustPaceTargets, [180.0]);
      expect(fake.updatedGoalSubjectIds, isEmpty);
    });

    testWidgets('stored goals of 0h and 10h render clamped without '
        'asserting, and Save persists only clamped hours', (tester) async {
      final fake = _FakePlannerService(
        plan: _twoSubjectPlan(mathHours: 10, physicsHours: 0),
      );
      await tester.pumpWidget(buildApp(const PaceAdjustmentCard(), fake));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaceAdjustmentCard)),
        listen: false,
      );
      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final sliders = find.byType(Slider);
      expect(sliders, findsNWidgets(2));
      final values = sliders
          .evaluate()
          .map((e) => (e.widget as Slider).value)
          .toList();
      expect(values, [8.0, 1.0]);
      expect(find.text('8h/day'), findsOneWidget);
      expect(find.text('1h/day'), findsOneWidget);

      // Dragging stays inside the validated range.
      await tester.drag(sliders.at(0), const Offset(150, 0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final hours in fake.updatedGoalHours) {
        expect(hours, inInclusiveRange(1.0, 8.0));
      }

      // Save clamps each stored goal: (8 + 1) h = 540 min, never
      // the (10 + 0) h = 600 min stored shape.
      await tester.tap(find.widgetWithText(OutlinedButton, 'Save'));
      await tester.pumpAndSettle();
      expect(fake.adjustPaceTargets, [540.0]);
    });

    testWidgets('single-subject slider snaps an off-grid persisted pace '
        'onto its divisions', (tester) async {
      // 100 min/day = 1.667 h/day, off the 0.5 h division grid.
      final fake = _FakePlannerService(
        plan: _singleSubjectPlan(targetMinutesPerDay: 100.0),
      );
      await tester.pumpWidget(buildApp(const PaceAdjustmentCard(), fake));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaceAdjustmentCard)),
        listen: false,
      );
      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.value, 1.5);
      expect(slider.value, greaterThanOrEqualTo(slider.min));
      expect(slider.value, lessThanOrEqualTo(slider.max));
    });

    testWidgets('single-subject slider keeps the dragged value after a '
        'rebuild (does not snap back to the persisted pace)',
        (tester) async {
      final fake = _FakePlannerService(plan: _singleSubjectPlan());
      await tester.pumpWidget(buildApp(const PaceAdjustmentCard(), fake));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaceAdjustmentCard)),
        listen: false,
      );
      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();

      final slider = find.byType(Slider);
      // 180 minutes/day seeds the single-subject slider at 3.0 hours.
      expect(tester.widget<Slider>(slider).value, 3.0);

      // Drag the thumb to the right and let the card rebuild.
      await tester.drag(slider, const Offset(150, 0));
      await tester.pumpAndSettle();

      final draggedValue = tester.widget<Slider>(slider).value;
      // The thumb must stay where the drag left it. The old code
      // re-derived _paceHours from the persisted plan on EVERY build
      // (without the _initialized guard), snapping it back to 3.0.
      expect(draggedValue, isNot(3.0));

      // The rendered hours label reflects the dragged value.
      final expectedLabel =
          '${formatDecimal(draggedValue, 'en')}h/day';
      expect(find.text(expectedLabel), findsOneWidget);

      // Apply persists the dragged pace, not the stale persisted pace.
      await tester.tap(
        find.widgetWithText(OutlinedButton, 'Save'),
      );
      await tester.pumpAndSettle();
      expect(fake.adjustPaceTargets, [draggedValue * 60]);
    });

    testWidgets('switching the active plan reseeds the slider and Save '
        'persists the new plan pace', (tester) async {
      final fake = _PlanSwitchingFakePlannerService(
        plans: {
          'plan-a': _singleSubjectPlan(
            planId: 'plan-a',
            targetMinutesPerDay: 180.0,
          ),
          'plan-b': _singleSubjectPlan(
            planId: 'plan-b',
            targetMinutesPerDay: 60.0,
          ),
        },
        activePlanId: 'plan-a',
      );
      await tester.pumpWidget(buildApp(const PaceAdjustmentCard(), fake));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PaceAdjustmentCard)),
        listen: false,
      );
      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();

      expect(tester.widget<Slider>(find.byType(Slider)).value, 3.0);

      await container.read(plannerProvider.notifier).switchActivePlan('plan-b');
      await tester.pumpAndSettle();

      // The slider shows the new plan's pace, not the previous plan's.
      expect(tester.widget<Slider>(find.byType(Slider)).value, 1.0);

      // Saving right after the switch persists the new plan's values.
      await tester.tap(find.widgetWithText(OutlinedButton, 'Save'));
      await tester.pumpAndSettle();
      expect(fake.adjustPaceTargets, [60.0]);
    });
  });
}
