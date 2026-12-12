import 'package:flutter/material.dart';
import 'package:studyking/features/planner/presentation/widgets/catch_up_sheet.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'daily_plan_card.dart';
import '../../../../../l10n/generated/app_localizations.dart';

class DailyPlansSection extends ConsumerWidget {
  final void Function(String topicId, String topicTitle, String subjectId)
  onStartTutoring;
  final void Function(String topicId, String topicTitle, String subjectId)
  onScheduleLesson;

  const DailyPlansSection({
    super.key,
    required this.onStartTutoring,
    required this.onScheduleLesson,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final days = ref.watch(plannerProvider).plan?.dailyPlans;
    if (days == null) return const SliverToBoxAdapter();

    final today = DateUtils.dateOnly(ref.watch(clockProvider).now());
    return SliverList.builder(
      itemCount: days.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: EdgeInsets.only(
              bottom: ResponsiveUtils.verticalSpacing(context),
            ),
            child: SectionHeader(
              icon: Icons.calendar_today,
              title: l10n.yourStudySchedule,
            ),
          );
        }
        final day = days[index - 1];
        return DailyPlanCard(
          key: ValueKey('daily_plan_${day.dayNumber}'),
          day: day,
          asOf: today,
          onStartTutoring: onStartTutoring,
          onScheduleLesson: onScheduleLesson,
          onCatchUp:
              !day.isRestDay && !day.isCompleted && day.date.isBefore(today)
              ? () => showCatchUpSheet(context, ref)
              : null,
        );
      },
    );
  }
}
