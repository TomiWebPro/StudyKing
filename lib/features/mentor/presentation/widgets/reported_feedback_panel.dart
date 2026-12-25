import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/status_icon.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/features/teaching/data/models/lesson_feedback_model.dart';
import 'package:studyking/features/teaching/providers/lesson_feedback_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class ReportedFeedbackPanel extends ConsumerWidget {
  const ReportedFeedbackPanel({super.key});

  String _targetLabel(AppLocalizations l10n, String targetType) {
    switch (targetType) {
      case 'lesson':
        return l10n.feedbackTargetLesson;
      case 'content':
        return l10n.feedbackTargetContent;
      case 'explanation':
      default:
        return l10n.feedbackTargetExplanation;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final reportedAsync = ref.watch(reportedLessonFeedbackProvider);

    return Card(
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  Icons.flag_outlined,
                  size: AppIconSize.inline,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.mentorReportedFeedbackHeading,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: AppWeight.title,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              l10n.mentorReportedFeedbackSubtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            reportedAsync.when(
              loading: () => LinearProgressIndicator(
                minHeight: AppTheme.thinProgressHeight,
                borderRadius: AppTheme.progressRadius,
              ),
              error: (_, __) => Text(
                l10n.errorOccurred,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
              data: (items) {
                if (items.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      l10n.mentorReportedFeedbackNone,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: items
                      .map(
                        (item) => _ReportedFeedbackTile(
                          item: item,
                          targetLabel: _targetLabel(l10n, item.targetType),
                          l10n: l10n,
                          theme: theme,
                        ),
                      )
                      .toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ReportedFeedbackTile extends StatelessWidget {
  final LessonFeedbackModel item;
  final String targetLabel;
  final AppLocalizations l10n;
  final ThemeData theme;

  const _ReportedFeedbackTile({
    required this.item,
    required this.targetLabel,
    required this.l10n,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    final sentiment = item.sentimentEnum;
    final sentimentIcon = sentiment == FeedbackSentiment.positive
        ? Icons.thumb_up_outlined
        : sentiment == FeedbackSentiment.negative
        ? Icons.thumb_down_outlined
        : Icons.remove_outlined;
    // Colour follows sentiment (#2060): only negative feedback is an
    // error; positive and neutral entries must not render in red.
    final sentimentColor = sentiment == FeedbackSentiment.positive
        ? theme.colorScheme.primary
        : sentiment == FeedbackSentiment.negative
        ? theme.colorScheme.error
        : theme.colorScheme.onSurfaceVariant;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(sentimentIcon, size: AppIconSize.inline, color: sentimentColor),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Chip(
                        label: Text(targetLabel, overflow: TextOverflow.ellipsis),
                        avatar: const Icon(Icons.flag_outlined, size: AppIconSize.small),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    if (item.starRating > 0) ...[
                      const SizedBox(width: 4),
                      Semantics(
                        container: true,
                        label: l10n.feedbackStars(item.starRating),
                        excludeSemantics: true,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: List.generate(5, (i) {
                            return StatusIcon(
                              i < item.starRating
                                  ? Icons.star_rounded
                                  : Icons.star_outline_rounded,
                              size: AppIconSize.small,
                              tone: i < item.starRating
                                  ? StatusTone.warning
                                  : StatusTone.neutral,
                            );
                          }),
                        ),
                      ),
                    ],
                  ],
                ),
                if (item.comment != null && item.comment!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      item.comment!,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                if (item.lessonId != null || item.messageId != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      item.lessonId != null
                          ? '${l10n.feedbackTargetLesson}: ${item.lessonId}'
                          : '${l10n.feedbackTargetExplanation}: ${item.messageId}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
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
