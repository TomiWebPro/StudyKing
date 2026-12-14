import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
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

class NextUpCard extends ConsumerWidget {
  final String studentId;

  const NextUpCard({super.key, required this.studentId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dueReviewsAsync = ref.watch(dashboardDueReviewsProvider(studentId));
    final upcomingLessonsAsync = ref.watch(_dashboardUpcomingLessonsProvider(studentId));
    final weakCountAsync = ref.watch(_dashboardWeakTopicsProvider(studentId));
    final subjectsAsync = ref.watch(subjectListProvider);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final l10n = AppLocalizations.of(context)!;
    // A failed or still-loading due-reviews read must never render as
    // "All caught up": errors surface through the dashboard's retry widget
    // and loading shows a spinner until the real count arrives.
    if (dueReviewsAsync.hasError && !dueReviewsAsync.hasValue) {
      return const SizedBox.shrink();
    }
    if (dueReviewsAsync.isLoading && !dueReviewsAsync.hasValue) {
      return Card(
        child: Padding(
          padding: ResponsiveUtils.cardPadding(context),
          child: const Center(child: LoadingIndicator(strokeWidth: 2)),
        ),
      );
    }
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
                icon: Icons.schedule,
                iconColor: cs.tertiary,
                title: upcomingLessons.first.tutorMetadata?.topicTitle ?? upcomingLessons.first.topicId ?? l10n.scheduledLesson,
                subtitle: l10n.upcomingLessonsCount(upcomingLessons.length),
                onTap: () => Navigator.pushNamed(context, AppRoutes.planner),
              ),
            if (dueCount > 0)
              _buildActionTile(
                context: context,
                icon: Icons.autorenew,
                iconColor: cs.primary,
                title: l10n.reviewsDueCount(dueCount),
                subtitle: l10n.dueForReviewSubtitle,
                onTap: firstSubjectId != null
                    ? () => Navigator.pushNamed(context, AppRoutes.practiceSession, arguments: PracticeSessionArgs(subjectId: firstSubjectId, isSpacedRepetition: true))
                    : () => ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(AppLocalizations.of(context)!.addSubjectFirst)),
                        ),
              ),
            if (weakCount > 0)
              _buildActionTile(
                context: context,
                icon: Icons.psychology,
                iconColor: cs.error,
                title: l10n.weakTopicsCount(weakCount),
                subtitle: l10n.practiceWeakAreas,
                onTap: firstSubjectId != null
                    ? () => Navigator.pushNamed(context, AppRoutes.practiceSession, arguments: PracticeSessionArgs(subjectId: firstSubjectId))
                    : () => ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(AppLocalizations.of(context)!.addSubjectFirst)),
                        ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionTile({
    required BuildContext context,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: RowLeading.icon(icon, color: iconColor),
      title: Text(title, style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: AppWeight.medium)),
      subtitle: Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
      trailing: DirectionalChevron(color: Theme.of(context).colorScheme.onSurfaceVariant),
      onTap: onTap,
    );
  }
}
