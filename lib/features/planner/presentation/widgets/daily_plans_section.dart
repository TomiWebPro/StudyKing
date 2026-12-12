import 'package:flutter/material.dart';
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
    final missedDays = days
        .where(
          (day) =>
              !day.isRestDay && !day.isCompleted && day.date.isBefore(today),
        )
        .length;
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
              ? () => _showCatchUpSheet(context, ref, l10n, missedDays)
              : null,
        );
      },
    );
  }

  void _showCatchUpSheet(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    int daysAway,
  ) {
    final notifier = ref.read(plannerProvider.notifier);

    showModalBottomSheet(
      context: context,
      builder: (ctx) => CatchUpSheet(
        daysAway: daysAway,
        onStrategy: (strategy) =>
            notifier.catchUpWithStrategy(strategy, daysAway, l10n),
      ),
    );
  }
}

class CatchUpSheet extends StatelessWidget {
  const CatchUpSheet({
    super.key,
    required this.daysAway,
    required this.onStrategy,
  });

  final int daysAway;
  final ValueChanged<String> onStrategy;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SingleChildScrollView(
      padding: ResponsiveUtils.sheetPadding(context, vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.catchUpTitle,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            l10n.catchUpDescription(daysAway),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                onStrategy('redistribute:all');
              },
              icon: const Icon(Icons.refresh),
              label: Text(l10n.catchUpRedistribute),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                onStrategy('extend');
              },
              icon: const Icon(Icons.date_range),
              label: Text(l10n.catchUpExtend(daysAway)),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                onStrategy('regenerate');
              },
              icon: const Icon(Icons.refresh),
              label: Text(l10n.regeneratePlan),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
