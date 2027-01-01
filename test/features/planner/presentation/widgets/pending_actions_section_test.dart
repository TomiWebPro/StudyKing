import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/presentation/widgets/pending_actions_section.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakePlannerService extends PlannerService {
  _FakePlannerService({
    List<PendingActionModel>? pending,
    List<PendingActionModel>? needingReview,
  })  : _pending = pending ?? const [],
        _needingReview = needingReview ?? const [],
        super(lessonAgentService: null, localeName: 'en');

  final List<PendingActionModel> _pending;
  List<PendingActionModel> _needingReview;
  Completer<void>? acceptCompleter;
  int acceptCalls = 0;

  @override
  Future<Result<bool>> acceptPendingAction(String actionId) async {
    acceptCalls++;
    await acceptCompleter?.future;
    return Result.success(true);
  }

  @override
  Future<Result<List<PendingActionModel>>> loadActionsNeedingReview() async =>
      Result.success(_needingReview);

  @override
  Future<Result<bool>> dismissPendingAction(String actionId) async {
    _needingReview = [
      for (final action in _needingReview)
        if (action.id != actionId) action,
    ];
    return Result.success(true);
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
    return Result.success(_pending);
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

Widget buildApp(Widget widget, {PlannerService? service}) {
  return ProviderScope(
    overrides: [
      plannerServiceProvider
          .overrideWithValue(service ?? _FakePlannerService()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: widget),
    ),
  );
}

void main() {
  group('PendingActionsSection', () {
    testWidgets('returns SizedBox.shrink when no pending actions', (tester) async {
      await tester.pumpWidget(buildApp(const PendingActionsSection()));

      expect(find.byType(SizedBox), findsOneWidget);
    });

    testWidgets('renders without error', (tester) async {
      await tester.pumpWidget(buildApp(const PendingActionsSection()));

      expect(tester.takeException(), isNull);
    });

    testWidgets('an unconfirmed action is shown until it is dismissed (#4096)',
        (tester) async {
      final service = _FakePlannerService(needingReview: [
        PendingActionModel(
          id: 'unsure',
          studentId: 's1',
          actionType: 'schedule',
          topicTitle: 'Algebra',
          status: 'executed-unconfirmed',
        ),
      ]);
      await tester.pumpWidget(
          buildApp(const PendingActionsSection(), service: service));
      final container = ProviderScope.containerOf(
          tester.element(find.byType(PendingActionsSection)));
      await tester.runAsync(
          () => container.read(plannerProvider.notifier).loadPendingActions());
      await tester.pump();

      expect(find.text('Algebra'), findsOneWidget);
      expect(find.byTooltip('Accept'), findsNothing);

      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();

      expect(find.text('Algebra'), findsNothing);
      expect(service.acceptCalls, 0);
    });

    testWidgets('accept button is disabled while an accept is in flight',
        (tester) async {
      final service = _FakePlannerService(pending: [
        PendingActionModel(
          id: 'action-1',
          studentId: 's1',
          actionType: 'schedule',
        ),
      ]);
      final completer = Completer<void>();
      service.acceptCompleter = completer;

      await tester.pumpWidget(
          buildApp(const PendingActionsSection(), service: service));
      final container = ProviderScope.containerOf(
          tester.element(find.byType(PendingActionsSection)));
      await tester.runAsync(
          () => container.read(plannerProvider.notifier).loadPendingActions());
      await tester.pump();

      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      await tester.tap(find.byIcon(Icons.check_circle));
      await tester.pump();

      // First tap started the (still pending) accept; the button is
      // now disabled and a second tap does not call accept again.
      expect(service.acceptCalls, 1);
      final acceptButton = tester.widget<IconButton>(
        find.ancestor(
          of: find.byTooltip('Accept'),
          matching: find.byType(IconButton),
        ),
      );
      expect(acceptButton.onPressed, isNull);
      final dismissButton = tester.widget<IconButton>(
          find.widgetWithIcon(IconButton, Icons.cancel_outlined));
      expect(dismissButton.onPressed, isNull,
          reason: 'dismiss must be disabled while accept is in flight '
              '(#2302)');

      completer.complete();
      await tester.pumpAndSettle();
      expect(service.acceptCalls, 1);
      expect(
        tester
            .widget<IconButton>(
                find.widgetWithIcon(IconButton, Icons.cancel_outlined))
            .onPressed,
        isNotNull,
        reason: 'dismiss is available again once accept settles',
      );
      expect(tester.takeException(), isNull);
    });
  });
}
