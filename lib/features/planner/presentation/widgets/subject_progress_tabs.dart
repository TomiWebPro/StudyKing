import 'package:flutter/material.dart';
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
          final uniqueTopicCount = plansForSubject
              .expand((plan) => plan.priorityTopics)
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
        ),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
      ],
    );
  }
}
