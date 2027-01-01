import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'plan_summary_card.dart';
import 'syllabus_progress_card.dart';
import '../../../../../l10n/generated/app_localizations.dart';

class SubjectProgressTabs extends ConsumerWidget {
  final String? fixedStudentId;

  const SubjectProgressTabs({super.key, this.fixedStudentId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(plannerProvider);
    if (state.plan == null) return const SizedBox.shrink();

    final goals = state.plan!.syllabusGoals;
    if (goals.isEmpty) return const SizedBox.shrink();

    final studentId = fixedStudentId ?? (ref.read(studentIdServiceProvider).getStudentId().data ?? '');

    // Fetch shared mastery + topic data once for ALL syllabus goals (not per
    // card). When the shared data is ready, each card receives scoped
    // overrides instead of re-running getAllMasteryStates per card.
    final progressForCardsAsync = ref.watch(syllabusProgressForCardsProvider(studentId));

    // A failed shared read must not degrade silently into per-card 0%
    // progress: surface one error card with a retry that re-runs the provider.
    if (progressForCardsAsync.hasError) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.subjectProgress,
              style: Theme.of(context).textTheme.titleMedium),
          SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
          Card(
            margin: EdgeInsets.only(
              bottom: ResponsiveUtils.verticalSpacing(context),
            ),
            child: Padding(
              padding: ResponsiveUtils.cardPadding(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.error_outline,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(l10n.somethingWentWrong)),
                    ],
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton.icon(
                      onPressed: () => ref.invalidate(
                        syllabusProgressForCardsProvider(studentId),
                      ),
                      icon: const Icon(Icons.refresh),
                      label: Text(l10n.retry),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        ],
      );
    }
    final progressForCards = progressForCardsAsync.valueOrNull ?? {};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.subjectProgress,
            style: Theme.of(context).textTheme.titleMedium),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        ...goals.map((goal) {
          final subjectPlans = state.plan!.subjectPlans;
          final plansForSubject = subjectPlans[goal.subjectId] ?? [];
          // A stored day is shared by every subject on it (#4081). Days from
          // before topics carried a subject id keep counting as a whole.
          final uniqueTopicCount = plansForSubject
              .expand((plan) =>
                  plan.priorityTopics.every((t) => t.subjectId.isEmpty)
                      ? plan.priorityTopics
                      : plan.priorityTopics
                          .where((t) => t.subjectId == goal.subjectId))
              .map((t) => t.topicId)
              .toSet()
              .length;
          final scope = progressForCards[goal.subjectId];
          return Card(
            margin: EdgeInsets.only(
              bottom: ResponsiveUtils.verticalSpacing(context),
            ),
            child: Padding(
              padding: ResponsiveUtils.cardPadding(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: RowLeading.avatar(
                      child: Text(goal.subjectTitle.isNotEmpty
                          ? goal.subjectTitle[0]
                          : 'S'),
                    ),
                    title: Text(goal.subjectTitle.isNotEmpty
                        ? goal.subjectTitle
                        : l10n.unknown),
                    subtitle: Text(
                      l10n.daysAndTopics(goal.targetDays, uniqueTopicCount),
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                         Text(l10n.hoursPerDayAbbrev(formatDecimal(goal.targetHoursPerDay.toDouble(), l10n.localeName)),
                            style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                  SyllabusProgressCard(
                    studentId: studentId,
                    goal: goal,
                    embedded: true,
                    masteryStatesOverride: scope?.masteryStates,
                    totalTopicsOverride: scope?.totalTopics,
                  ),
                ],
              ),
            ),
          );
        }),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        PlanSummaryCard(
          summary: state.plan!.summary,
          syllabusGoals: goals,
          advisorAnalysis: PlanSummaryCard.analysisFromPlan(state.plan),
        ),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
      ],
    );
  }
}
