import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/utils/in_flight_guard.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/dashboard/providers/dashboard_data_providers.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart';

final _dashboardUpcomingLessonsProvider =
    FutureProvider.family<List<Session>, String>((ref, studentId) async {
  final plannerService = ref.watch(plannerServiceProvider);
  final result = await plannerService.getScheduledLessons();
  return result.data ?? [];
});

final _dashboardWeakTopicsProvider =
    FutureProvider.family<int, String>((ref, studentId) async {
  final masteryService = ref.watch(masteryGraphServiceProvider);
  final result = await masteryService.getWeakTopics(studentId);
  return result.isSuccess ? (result.data?.length ?? 0) : 0;
});

class NextUpCard extends ConsumerStatefulWidget {
  final String studentId;

  const NextUpCard({super.key, required this.studentId});

  @override
  ConsumerState<NextUpCard> createState() => _NextUpCardState();
}

class _NextUpCardState extends ConsumerState<NextUpCard>
    with InFlightStateMixin<NextUpCard> {
  static const Object _plannerKey = 'next-up:planner';
  static const Object _reviewsKey = 'next-up:reviews';
  static const Object _weakTopicsKey = 'next-up:weak-topics';

  @override
  Widget build(BuildContext context) {
    final studentId = widget.studentId;
    final dueReviewsAsync = ref.watch(dashboardDueReviewsProvider(studentId));
    final upcomingLessonsAsync = ref.watch(_dashboardUpcomingLessonsProvider(studentId));
    final weakCountAsync = ref.watch(_dashboardWeakTopicsProvider(studentId));
    final subjectsAsync = ref.watch(subjectListProvider);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final l10n = AppLocalizations.of(context)!;
    final dueCount = dueReviewsAsync.valueOrNull?.totalDue ?? 0;
    final upcomingLessons = upcomingLessonsAsync.valueOrNull ?? [];
    final weakCount = weakCountAsync.valueOrNull ?? 0;
    final firstSubjectId = subjectsAsync.valueOrNull?.firstOrNull?.id;

    if (dueCount == 0 && upcomingLessons.isEmpty && weakCount == 0) {
      return Card(
        child: Padding(
          padding: ResponsiveUtils.cardPadding(context),
          child: Row(
            children: [
              Icon(Icons.check_circle, color: cs.primary, size: AppIconSize.inline),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.allCaughtUp,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(icon: Icons.trending_up, title: l10n.nextUp),
            if (upcomingLessons.isNotEmpty)
              _buildActionTile(
                context: context,
                guardKey: _plannerKey,
                icon: Icons.schedule,
                iconColor: cs.tertiary,
                title: upcomingLessons.first.tutorMetadata?.topicTitle ?? upcomingLessons.first.topicId ?? l10n.scheduledLesson,
                subtitle: l10n.upcomingLessonsCount(upcomingLessons.length),
                launch: () async {
                  await Navigator.pushNamed(context, AppRoutes.planner);
                },
              ),
            if (dueCount > 0)
              _buildActionTile(
                context: context,
                guardKey: _reviewsKey,
                icon: Icons.autorenew,
                iconColor: cs.primary,
                title: l10n.reviewsDueCount(dueCount),
                subtitle: l10n.dueForReviewSubtitle,
                launch: () async {
                  if (firstSubjectId != null) {
                    await Navigator.pushNamed(context, AppRoutes.practiceSession, arguments: PracticeSessionArgs(subjectId: firstSubjectId, isSpacedRepetition: true));
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(AppLocalizations.of(context)!.addSubjectFirst)),
                    );
                  }
                },
              ),
            if (weakCount > 0)
              _buildActionTile(
                context: context,
                guardKey: _weakTopicsKey,
                icon: Icons.psychology,
                iconColor: cs.error,
                title: l10n.weakTopicsCount(weakCount),
                subtitle: l10n.practiceWeakAreas,
                launch: () async {
                  if (firstSubjectId != null) {
                    await Navigator.pushNamed(context, AppRoutes.practiceSession, arguments: PracticeSessionArgs(subjectId: firstSubjectId));
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(AppLocalizations.of(context)!.addSubjectFirst)),
                    );
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionTile({
    required BuildContext context,
    required Object guardKey,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required Future<void> Function() launch,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: RowLeading.icon(icon, color: iconColor),
      title: Text(title, style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: AppWeight.medium)),
      subtitle: Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
      trailing: DirectionalChevron(color: Theme.of(context).colorScheme.onSurfaceVariant),
      // The guard holds until the pushed route is popped, so a double tap
      // cannot stack two identical screens.
      onTap: isInFlight(guardKey)
          ? null
          : () {
              runInFlight<void>(guardKey, launch);
            },
    );
  }
}
