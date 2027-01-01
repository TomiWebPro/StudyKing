import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/widgets/status_badge.dart';
import 'package:studyking/core/widgets/status_icon.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/teaching/data/models/lesson_feedback_model.dart';
import 'package:studyking/features/teaching/providers/lesson_feedback_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

final lessonsNeedingReviewProvider = FutureProvider.autoDispose
    .family<List<LessonFeedbackModel>, String>((ref, studentId) async {
      final repo = ref.watch(lessonFeedbackRepositoryProvider);
      final result = await repo.getAll();
      if (result.isFailure) {
        return Future.error(result.error ?? 'Feedback unavailable');
      }
      return result.data!.where((f) => f.studentId == studentId).toList();
    });

class LessonsNeedingReviewCard extends ConsumerWidget {
  static final Logger _logger = const Logger('LessonsNeedingReviewCard');
  final String studentId;

  const LessonsNeedingReviewCard({super.key, required this.studentId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final asyncItems = ref.watch(lessonsNeedingReviewProvider(studentId));

    return Card(
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: ResponsiveUtils.cardPadding(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              SectionHeader(
                icon: Icons.flag_outlined,
                title: l10n.lessonsNeedingReviewTitle,
              ),
              asyncItems.when(
                skipLoadingOnRefresh: false,
                loading: () => const LoadingIndicator(),
                error: (error, stack) {
                  _logger.w(
                    'Could not load lessons needing review',
                    error,
                    stack,
                  );
                  return Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    children: [
                      Text(l10n.lessonsLoadFailed),
                      OutlinedButton.icon(
                        onPressed: () => ref.invalidate(
                          lessonsNeedingReviewProvider(studentId),
                        ),
                        icon: const Icon(Icons.refresh),
                        label: Text(l10n.retry),
                      ),
                    ],
                  );
                },
                data: (items) {
                  final flagged = items.where(_needsReview);
                  if (flagged.isEmpty) {
                    return Text(
                      l10n.lessonsNeedingReviewEmpty,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    );
                  }
                  return Column(
                    children: [
                      for (final f in flagged)
                        _ReviewRow(feedback: f, l10n: l10n, theme: theme),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _needsReview(LessonFeedbackModel f) =>
      f.reportedIncorrect || (f.starRating > 0 && f.starRating <= 2);
}

class _ReviewRow extends StatelessWidget {
  final LessonFeedbackModel feedback;
  final AppLocalizations l10n;
  final ThemeData theme;

  const _ReviewRow({
    required this.feedback,
    required this.l10n,
    required this.theme,
  });

  String _targetLabel() {
    switch (feedback.targetTypeEnum) {
      case FeedbackTargetType.lesson:
        return l10n.feedbackTargetLesson;
      case FeedbackTargetType.content:
        return l10n.feedbackTargetContent;
      case FeedbackTargetType.explanation:
        return l10n.feedbackTargetExplanation;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLowRated = feedback.starRating > 0 && feedback.starRating <= 2;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isLowRated)
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: StatusIcon(
                Icons.star_rounded,
                size: AppIconSize.small,
                tone: StatusTone.warning,
              ),
            ),
          if (isLowRated) const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      _targetLabel(),
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: AppWeight.title,
                      ),
                    ),
                    if (feedback.reportedIncorrect) ...[
                      const SizedBox(width: 6),
                      StatusBadge(
                        label: l10n.feedbackReportedBadge,
                        icon: Icons.flag_outlined,
                      ),
                    ],
                  ],
                ),
                if (feedback.comment != null && feedback.comment!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      feedback.comment!,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
