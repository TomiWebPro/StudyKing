import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/rich_content_renderer.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class PracticeFeedbackWidget extends StatelessWidget {
  final bool isCorrect;
  final String? explanation;
  final String? correctAnswer;
  final List<MarkSchemeStep> steps;

  const PracticeFeedbackWidget({
    super.key,
    required this.isCorrect,
    this.explanation,
    this.correctAnswer,
    this.steps = const [],
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final hasCorrectAnswer =
        correctAnswer != null && correctAnswer!.trim().isNotEmpty;
    final hasExplanation = explanation != null && explanation!.isNotEmpty;

    return Semantics(
      liveRegion: true,
      label: isCorrect ? l10n.correctFeedback : l10n.incorrectFeedback,
      child: Container(
        padding: ResponsiveUtils.cardPadding(context),
        decoration: BoxDecoration(
          color: isCorrect
              ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.1)
              : Theme.of(context).colorScheme.error.withValues(alpha: 0.1),
          borderRadius: AppRadius.circularMd,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MergeSemantics(
              child: Row(
                children: [
                  Icon(
                    isCorrect ? Icons.check_circle : Icons.error_outline,
                    color: isCorrect ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.error,
                    size: AppIconSize.large,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isCorrect ? l10n.correctFeedback : l10n.incorrectFeedback,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: AppWeight.emphasis,
                        color: isCorrect ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (hasCorrectAnswer) ...[
              const SizedBox(height: 12),
              Text(
                l10n.correctAnswerIs(correctAnswer!.trim()),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: AppWeight.emphasis,
                ),
              ),
            ],
            if (hasExplanation) ...[
              const SizedBox(height: 12),
              RichContentRenderer(
                content: explanation!,
                textStyle: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
            if (steps.isNotEmpty) ...[
              const SizedBox(height: 8),
              Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: Material(
                  type: MaterialType.transparency,
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 8),
                    title: Text(
                      l10n.markschemeSteps,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    children: [
                      for (final step in steps) _MarkSchemeStepTile(step: step),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MarkSchemeStepTile extends StatelessWidget {
  final MarkSchemeStep step;

  const _MarkSchemeStepTile({required this.step});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasDescription =
        step.description != null && step.description!.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.stepNumber.isEmpty
                      ? step.requiredAnswer
                      : '${step.stepNumber}. ${step.requiredAnswer}',
                  style: theme.textTheme.bodyMedium,
                ),
                if (hasDescription)
                  Text(
                    step.description!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            formatDecimal(step.points, AppLocalizations.of(context)!.localeName),
            style: theme.textTheme.labelMedium,
          ),
        ],
      ),
    );
  }
}
