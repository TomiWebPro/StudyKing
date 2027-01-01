import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/features/planner/services/mastery_remaining_lessons_estimator.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Surfaces the relative "lessons remaining to mastery" indicator on the
/// dashboard so a student can gauge how close they are to mastery without
/// needing a fully planned-out schedule.
class MasteryRemainingLessonsCard extends StatelessWidget {
  final RemainingLessonsEstimate estimate;

  const MasteryRemainingLessonsCard({super.key, required this.estimate});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final localeName = l10n.localeName;

    final progressPercent = formatPercent(
      estimate.masteryProgress * 100,
      localeName,
    );
    final hasRange =
        estimate.lessonsRemainingMax > estimate.lessonsRemainingMin;
    final lessonsLabel = hasRange
        ? l10n.lessonsRange(
            estimate.lessonsRemainingMin, estimate.lessonsRemainingMax)
        : l10n.remainingLessonsToMastery(estimate.lessonsRemaining);

    return Padding(
      padding: ResponsiveUtils.cardPadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(icon: Icons.flag_outlined, title: l10n.lessonsToMasteryTitle),
          const Divider(),
          const SizedBox(height: 8),
          Text(
            lessonsLabel,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: AppWeight.title,
            ),
          ),
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: estimate.masteryProgress.clamp(0.0, 1.0),
            minHeight: AppTheme.regularProgressHeight,
            borderRadius: AppTheme.progressRadius,

          ),
          const SizedBox(height: 6),
          Text(
            '${l10n.masteryProgress}: $progressPercent',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (estimate.paceIsAssumed) ...[
            const SizedBox(height: 4),
            Text(
              l10n.lessonPaceAssumed,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          Semantics(
            value:
                '$lessonsLabel, '
                '${l10n.masteryProgress}: $progressPercent',
            child: const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}
