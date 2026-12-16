import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/utils/answer_key_codec.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../core/widgets/rich_content_renderer.dart';

class SingleAnswerWidget extends StatelessWidget {
  final List<String> options;

  /// Structured grading outcome from [AnswerKeyCodec], or null before the
  /// answer is graded. The widget renders it by identity lookup only: it
  /// never matches or normalizes answers itself.
  final AnswerKeyOutcome? outcome;
  final String? selectedAnswer;
  final bool isFeedbackVisible;
  final ValueChanged<String?> onAnswerSelected;
  final bool isSubmitted;
  final bool reduceMotion;

  const SingleAnswerWidget({
    super.key,
    required this.options,
    this.outcome,
    this.selectedAnswer,
    this.isFeedbackVisible = false,
    required this.isSubmitted,
    required this.onAnswerSelected,
    this.reduceMotion = false,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final showFeedback =
        isFeedbackVisible && outcome != null && outcome!.hasAcceptedAnswers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...options.map((option) {
          final verdict =
              outcome?.verdictFor(option) ?? AnswerOptionVerdict.neutral;
          final isIncorrect = verdict == AnswerOptionVerdict.incorrect;
          return Padding(
            padding: EdgeInsets.only(bottom: ResponsiveUtils
                .verticalSpacing(context) * 0.75),
            child: Semantics(
              selected: selectedAnswer == option,
              button: true,
              label: _optionSemanticsLabel(option, l10n),
              hint: isSubmitted ? null : l10n.selectAsAnswer,
              child: InkWell(
                onTap: !isSubmitted ? () => onAnswerSelected(option) : null,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: ResponsiveUtils.cardPadding(context),
                  decoration: BoxDecoration(
                    color: _optionColor(context, verdict),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: selectedAnswer == option
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.outline,
                      width: 2,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        selectedAnswer == option
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: isIncorrect
                            ? theme.colorScheme.onErrorContainer
                            : selectedAnswer == option
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: RichContentRenderer(
                          content: option,
                          textStyle: theme.textTheme.bodyMedium?.copyWith(
                            color: isIncorrect
                                ? theme.colorScheme.onErrorContainer
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),

        if (showFeedback)
          Semantics(
            liveRegion: true,
            child: reduceMotion
                ? _buildFeedbackContent(context, l10n)
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    switchInCurve: Curves.easeIn,
                    switchOutCurve: Curves.easeOut,
                    transitionBuilder: (child, animation) {
                      return FadeTransition(opacity: animation, child: child);
                    },
                    child: _buildFeedbackContent(context, l10n),
                  ),
          ),
      ],
    );
  }

  Widget _buildFeedbackContent(BuildContext context, AppLocalizations l10n) {
    final grading = outcome!;
    final isCorrect = grading.isCorrect;
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      key: ValueKey(
        'feedback_${selectedAnswer}_${grading.matchedAcceptedAnswer}_$isCorrect',
      ),
      margin: EdgeInsets.only(top: ResponsiveUtils.verticalSpacing(context) * 1.5),
      padding: ResponsiveUtils.cardPadding(context),
      decoration: BoxDecoration(
        color: isCorrect
          ? colorScheme.tertiary.withValues(alpha: 0.15)
          : colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            isCorrect ? Icons.check_circle : Icons.error_outline,
            color: isCorrect
              ? colorScheme.tertiary
              : colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Text(
            isCorrect ? l10n.correctFeedback : l10n.incorrectFeedback,
            style: TextStyle(
              color: isCorrect
                ? colorScheme.tertiary
                : colorScheme.onErrorContainer,
              fontWeight: AppWeight.emphasis,
            ),
          ),
          const Spacer(),
          Text(
            isCorrect ? l10n.selectedRightOption : l10n.tryAgain,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: isCorrect ? null : colorScheme.onErrorContainer,
            ),
          ),
        ],
      ),
    );
  }

  String _optionSemanticsLabel(String option, AppLocalizations l10n) {
    final verdict =
        outcome?.verdictFor(option) ?? AnswerOptionVerdict.neutral;
    if (!isSubmitted || outcome == null) return option;
    final buf = StringBuffer(option);
    if (verdict == AnswerOptionVerdict.correct) {
      buf.write(', ${l10n.correctFeedback}');
    }
    if (verdict == AnswerOptionVerdict.incorrect) {
      buf.write(', ${l10n.incorrectFeedback}');
    }
    return buf.toString();
  }

  Color _optionColor(BuildContext context, AnswerOptionVerdict verdict) {
    final colorScheme = Theme.of(context).colorScheme;
    switch (verdict) {
      case AnswerOptionVerdict.correct:
        return colorScheme.tertiaryContainer;
      case AnswerOptionVerdict.incorrect:
        return colorScheme.errorContainer;
      case AnswerOptionVerdict.neutral:
        return Colors.transparent;
    }
  }
}
