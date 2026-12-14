import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/features/planner/presentation/widgets/plan_auto_adaptation_card.dart';
import 'package:studyking/features/planner/providers/plan_auto_adaptation_providers.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/services/plan_auto_adaptation_service.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider, spacedRepetitionServiceProvider;
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _EmptyMasteryService extends MasteryGraphService {
  _EmptyMasteryService() : super();

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(
    String studentId,
  ) async {
    return Result.success(const []);
  }
}

class _EmptySpacedRepetitionService extends SpacedRepetitionService {
  _EmptySpacedRepetitionService()
      : super(
          questionRepo: QuestionRepository(),
          attemptRepo: AttemptRepository(),
        );

  @override
  Future<Result<List<Question>>> getQuestionsDueForReview({
    DateTime? asOf,
  }) async {
    return Result.success(const []);
  }
}

class _EmptyTopicRepository extends TopicRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getAll() async => Result.success(const []);
}

class _AlwaysProposeService extends PlanAutoAdaptationService {
  _AlwaysProposeService() : super();

  @override
  Future<Result<PlanAutoProposal?>> buildProposal({
    deviation,
    int missedMinutes = 0,
    int missedLessonsCount = 0,
    int? daysSinceLastActivity,
  }) async {
    return Result.success(const PlanAutoProposal(
      kind: PlanAutoProposalKind.redistribute,
      missedMinutes: 60,
      missedDays: 0,
      strategy: 'days:3',
      reasonCode: 'missedWorkload',
    ));
  }
}

/// Records primitive calls instead of touching Hive-backed plan storage.
class _RecordingPlannerNotifier extends PlannerNotifier {
  int redistributeCalls = 0;
  int? lastMissedMinutes;
  String? lastStrategy;
  int regenerateCalls = 0;
  int extendCalls = 0;
  int? lastExtendDays;

  _RecordingPlannerNotifier()
      : super(PlannerService(fixedStudentId: 'student-1'));

  @override
  Future<void> redistributeWorkload(
    int missedMinutes,
    AppLocalizations l10n, {
    String strategy = 'days:3',
  }) async {
    redistributeCalls++;
    lastMissedMinutes = missedMinutes;
    lastStrategy = strategy;
  }

  @override
  Future<void> regenerateFromAdherence(AppLocalizations l10n) async {
    regenerateCalls++;
  }

  @override
  Future<void> extendPlan(int extraDays, AppLocalizations l10n) async {
    extendCalls++;
    lastExtendDays = extraDays;
  }
}

class _AlwaysRegenerateService extends PlanAutoAdaptationService {
  _AlwaysRegenerateService() : super();

  @override
  Future<Result<PlanAutoProposal?>> buildProposal({
    deviation,
    int missedMinutes = 0,
    int missedLessonsCount = 0,
    int? daysSinceLastActivity,
  }) async {
    return Result.success(const PlanAutoProposal(
      kind: PlanAutoProposalKind.regenerate,
      missedMinutes: 0,
      missedDays: 0,
      strategy: 'regenerate',
      reasonCode: 'lowAdherence',
    ));
  }
}

class _ThrowingConfirmService extends _AlwaysProposeService {
  @override
  Future<Result<bool>> confirmProposal(
    String token,
    PlanAutoProposal proposal,
  ) async {
    throw Exception('confirm exploded');
  }
}

class _RejectingConfirmService extends _AlwaysProposeService {
  @override
  Future<Result<bool>> confirmProposal(
    String token,
    PlanAutoProposal proposal,
  ) async {
    return Result.success(false);
  }
}

class _AlwaysExtendService extends PlanAutoAdaptationService {
  _AlwaysExtendService() : super();

  @override
  Future<Result<PlanAutoProposal?>> buildProposal({
    deviation,
    int missedMinutes = 0,
    int missedLessonsCount = 0,
    int? daysSinceLastActivity,
  }) async {
    return Result.success(const PlanAutoProposal(
      kind: PlanAutoProposalKind.extend,
      missedMinutes: 0,
      missedDays: 9,
      strategy: 'extend:9',
      reasonCode: 'absence',
    ));
  }
}

Widget _buildApp(Widget child, List<Override> overrides) {
  return ProviderScope(
    overrides: overrides,
    child: const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale('en'),
      home: Scaffold(
        body: SingleChildScrollView(
          child: _TestBody(),
        ),
      ),
    ),
  );
}

class _TestBody extends ConsumerWidget {
  const _TestBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const PlanAutoAdaptationCard(studentId: 'student-1');
  }
}

List<Override> _baseOverrides() => [
      masteryGraphServiceProvider.overrideWithValue(_EmptyMasteryService()),
      spacedRepetitionServiceProvider
          .overrideWithValue(_EmptySpacedRepetitionService()),
      topicRepositoryProvider.overrideWithValue(_EmptyTopicRepository()),
    ];

void main() {
  group('PlanAutoAdaptationCard', () {
    testWidgets('surfaces remaining-lessons estimate', (tester) async {
      await tester.pumpWidget(_buildApp(
        const SizedBox.shrink(),
        _baseOverrides(),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Lessons to Mastery'), findsOneWidget);
      expect(
        find.textContaining('No lessons left to reach mastery'),
        findsOneWidget,
      );
      expect(find.textContaining('Mastery progress'), findsOneWidget);
    });

    testWidgets('surfaces staged auto-proposal with confirm/dismiss',
        (tester) async {
      await tester.pumpWidget(_buildApp(
        const SizedBox.shrink(),
        [
          ..._baseOverrides(),
          planAutoAdaptationServiceProvider
              .overrideWithValue(_AlwaysProposeService()),
        ],
      ));
      await tester.pumpAndSettle();

      // Behavioral: the staged proposal from the overridden service is
      // rendered with user-confirm actions (never auto-committed).
      expect(find.text('How would you like to catch up?'), findsOneWidget);
      expect(find.text('Confirm'), findsOneWidget);
      expect(find.text('Dismiss'), findsOneWidget);
    });

    testWidgets('dismiss hides the staged proposal without committing',
        (tester) async {
      await tester.pumpWidget(_buildApp(
        const SizedBox.shrink(),
        [
          ..._baseOverrides(),
          planAutoAdaptationServiceProvider
              .overrideWithValue(_AlwaysProposeService()),
        ],
      ));
      await tester.pumpAndSettle();
      expect(find.text('Confirm'), findsOneWidget);

      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();

      // Behavioral: dismissal hides the proposal section (never commits).
      expect(find.text('Confirm'), findsNothing);
      expect(find.text('Dismiss'), findsNothing);
      expect(find.text('Lessons to Mastery'), findsOneWidget);
    });

    testWidgets('confirm consumes the proposal and hides it', (tester) async {
      final notifier = _RecordingPlannerNotifier();
      await tester.pumpWidget(_buildApp(
        const SizedBox.shrink(),
        [
          ..._baseOverrides(),
          planAutoAdaptationServiceProvider
              .overrideWithValue(_AlwaysProposeService()),
          plannerProvider.overrideWith((ref) => notifier),
        ],
      ));
      await tester.pumpAndSettle();
      expect(find.text('Confirm'), findsOneWidget);

      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      // Behavioral: confirming runs the redistribute primitive exactly once
      // with the staged arguments, then dismisses the proposal for this
      // session instead of leaving it actionable.
      expect(notifier.redistributeCalls, 1);
      expect(notifier.lastMissedMinutes, 60);
      expect(notifier.lastStrategy, 'days:3');
      expect(find.text('Confirm'), findsNothing);
    });

    testWidgets('rejected confirmation shows an error snackbar', (tester) async {
      await tester.pumpWidget(_buildApp(
        const SizedBox.shrink(),
        [
          ..._baseOverrides(),
          planAutoAdaptationServiceProvider
              .overrideWithValue(_RejectingConfirmService()),
        ],
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Confirm'));
      await tester.pump();

      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('confirming a regenerate proposal runs regenerate primitive',
        (tester) async {
      final notifier = _RecordingPlannerNotifier();
      await tester.pumpWidget(_buildApp(
        const SizedBox.shrink(),
        [
          ..._baseOverrides(),
          planAutoAdaptationServiceProvider
              .overrideWithValue(_AlwaysRegenerateService()),
          plannerProvider.overrideWith((ref) => notifier),
        ],
      ));
      await tester.pumpAndSettle();

      expect(find.text('Regenerate Plan'), findsOneWidget);
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      expect(notifier.regenerateCalls, 1);
      expect(find.text('Confirm'), findsNothing);
    });

    testWidgets('confirming an extend proposal runs extend primitive',
        (tester) async {
      final notifier = _RecordingPlannerNotifier();
      await tester.pumpWidget(_buildApp(
        const SizedBox.shrink(),
        [
          ..._baseOverrides(),
          planAutoAdaptationServiceProvider
              .overrideWithValue(_AlwaysExtendService()),
          plannerProvider.overrideWith((ref) => notifier),
        ],
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      expect(notifier.extendCalls, 1);
      expect(notifier.lastExtendDays, 9);
      expect(find.text('Confirm'), findsNothing);
    });

    testWidgets('a throwing confirm is caught and proposal stays actionable',
        (tester) async {
      await tester.pumpWidget(_buildApp(
        const SizedBox.shrink(),
        [
          ..._baseOverrides(),
          planAutoAdaptationServiceProvider
              .overrideWithValue(_ThrowingConfirmService()),
        ],
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      // Behavioral: the failure is logged/caught in _confirm, the proposal
      // is not dismissed, and the button is re-enabled for a retry.
      expect(find.text('Confirm'), findsOneWidget);
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm'), findsOneWidget);
    });

    testWidgets('shows extend label for absence proposals', (tester) async {
      await tester.pumpWidget(_buildApp(
        const SizedBox.shrink(),
        [
          ..._baseOverrides(),
          planAutoAdaptationServiceProvider
              .overrideWithValue(_AlwaysExtendService()),
        ],
      ));
      await tester.pumpAndSettle();

      expect(find.text('Extend plan by 9 days'), findsOneWidget);
      expect(find.text('Confirm'), findsOneWidget);
    });
  });
}
