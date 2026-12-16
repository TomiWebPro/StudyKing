import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/rich_content_renderer.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class PracticeFeedbackWidget extends StatelessWidget {
  final bool isCorrect;
  final String? explanation;

  const PracticeFeedbackWidget({
    super.key,
    required this.isCorrect,
    this.explanation,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Semantics(
      liveRegion: true,
      label: isCorrect ? l10n.correctFeedback : l10n.incorrectFeedback,
      child: Container(
        padding: ResponsiveUtils.cardPadding(context),
        decoration: BoxDecoration(
          color: isCorrect
              ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.1)
              : Theme.of(context).colorScheme.error.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(AppRadius.md),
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
                  Text(
                    isCorrect ? l10n.correctFeedback : l10n.incorrectFeedback,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: AppWeight.emphasis,
                      color: isCorrect ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (explanation != null && explanation!.isNotEmpty)
              // Explanations may contain LaTeX/markdown: reuse the shared
              // rich renderer instead of printing raw markup.
              RichContentRenderer(
                content: explanation!,
                textStyle: Theme.of(context).textTheme.bodyMedium,
              ),
          ],
        ),
      ),
    );
  }
}
