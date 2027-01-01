import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class LearningInsightsCard extends StatelessWidget {
  final Map<String, dynamic>? insights;

  const LearningInsightsCard({super.key, this.insights});

  @override
  Widget build(BuildContext context) {
    if (insights == null || !(insights!['hasData'] as bool? ?? false)) {
      return const SizedBox.shrink();
    }

    final l10n = AppLocalizations.of(context)!;
    final preferredBlock = insights!['preferredBlockType'] as String? ?? 'exercise';
    final optimalMinutes = insights!['optimalSessionMinutes'] as int? ?? 25;
    final prefersVisual = insights!['prefersVisual'] as bool? ?? false;
    final srEffectiveness = insights!['srEffectiveness'] as double? ?? 0.0;

    return Card(
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.psychology, color: Theme.of(context).colorScheme.primary, size: AppIconSize.inline),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.learningStyleInsightsTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const Divider(),
            _buildInsightRow(
              context,
              Icons.view_module,
              l10n.preferredContentLabel,
              preferredBlockLabel(l10n, preferredBlock),
            ),
            const SizedBox(height: 8),
            _buildInsightRow(
              context,
              Icons.timer,
              l10n.optimalSessionLabel,
              l10n.minutesValue(optimalMinutes),
            ),
            const SizedBox(height: 8),
            _buildInsightRow(
              context,
              Icons.visibility,
              l10n.visualLearnerLabel,
              prefersVisual ? l10n.yesLabel : l10n.noLabel,
            ),
            if (srEffectiveness > 0.5) ...[
              const SizedBox(height: 8),
              _buildInsightRow(
                context,
                Icons.repeat,
                l10n.spacedRepetition,
                l10n.highlyEffectiveLabel,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildInsightRow(BuildContext context, IconData icon, String label, String value) {
    final theme = Theme.of(context);
    final mutedStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Row(
      children: [
        Icon(icon, size: AppIconSize.small, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(
          child: Text(label, style: mutedStyle, overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: AppWeight.emphasis),
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// Localizes a persisted preferred-content type (#379).
///
/// The stored value is a stable block-type key
/// (`LearningMethodAnalyticsService._blockTypeKeys`), never display text, so
/// it is translated at render time. Unknown legacy values keep the old raw
/// upper-cased rendering instead of disappearing.
String preferredBlockLabel(AppLocalizations l10n, String blockType) =>
    switch (blockType) {
      'text' => l10n.blockTypeText,
      'visual' => l10n.blockTypeVisual,
      'explanation' => l10n.blockTypeExplanation,
      'example' => l10n.blockTypeExample,
      'exercise' => l10n.blockTypeExercise,
      'slide' => l10n.blockTypeSlide,
      'quiz' => l10n.blockTypeQuiz,
      'summary' => l10n.blockTypeSummary,
      'analogy' => l10n.blockTypeAnalogy,
      _ => blockType.toUpperCase(),
    };
