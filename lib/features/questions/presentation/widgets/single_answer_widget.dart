import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/utils/answer_comparator.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../core/widgets/rich_content_renderer.dart';

class SingleAnswerWidget extends StatelessWidget {
  final List<String> options;
  final String? correctAnswer;
  final String? selectedAnswer;
  final bool isFeedbackVisible;
  final ValueChanged<String?> onAnswerSelected;
  final bool isSubmitted;
  final bool reduceMotion;

  const SingleAnswerWidget({
    super.key,
    required this.options,
    this.correctAnswer,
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...options.map((option) {
          final isIncorrect = isSubmitted &&
              correctAnswer != null &&
              _isSelectedOption(option) &&
              !_isCorrectOption(option);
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
                    color: _getOptionColor(context, option),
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

        if (isFeedbackVisible && correctAnswer != null)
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
    final isSelectionCorrect = _answersMatch(selectedAnswer, correctAnswer);
    return Container(
      key: ValueKey('feedback_${selectedAnswer}_$correctAnswer'),
      margin: EdgeInsets.only(top: ResponsiveUtils.verticalSpacing(context) * 1.5),
      padding: ResponsiveUtils.cardPadding(context),
      decoration: BoxDecoration(
        color: isSelectionCorrect
          ? Theme.of(context).colorScheme.tertiary.withValues(alpha: 0.15)
          : Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            isSelectionCorrect
              ? Icons.check_circle
              : Icons.error_outline,
            color: isSelectionCorrect
              ? Theme.of(context).colorScheme.tertiary
              : Theme.of(context).colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isSelectionCorrect
                ? l10n.correctFeedback
                : l10n.incorrectFeedback,
              style: TextStyle(
                color: isSelectionCorrect
                  ? Theme.of(context).colorScheme.tertiary
                  : Theme.of(context).colorScheme.onErrorContainer,
                fontWeight: AppWeight.emphasis,
              ),
            ),
          ),
          Flexible(
            child: Text(
              isSelectionCorrect ? l10n.selectedRightOption : l10n.tryAgain,
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: isSelectionCorrect
                    ? null
                    : Theme.of(context).colorScheme.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool _isSelectedOption(String option) => selectedAnswer == option;

  bool _isCorrectOption(String option) =>
      correctAnswer != null && _answersMatch(option, correctAnswer);

  /// Normalized answer comparison shared with the grading path
  /// ([AnswerComparator]) so UI verdicts agree with the markscheme verdict.
  static bool _answersMatch(String? a, String? b) =>
      a != null && b != null && AnswerComparator.areEquivalent(a, b);

  String _optionSemanticsLabel(String option, AppLocalizations l10n) {
    if (!isSubmitted || correctAnswer == null) return option;
    final buf = StringBuffer(option);
    if (_isCorrectOption(option)) {
      buf.write(', ${l10n.correctFeedback}');
    }
    if (_isSelectedOption(option) && !_isCorrectOption(option)) {
      buf.write(', ${l10n.incorrectFeedback}');
    }
    return buf.toString();
  }

  Color _getOptionColor(BuildContext context, String option) {
    if (isSubmitted && correctAnswer != null) {
      if (_isCorrectOption(option)) {
        return Theme.of(context).colorScheme.tertiaryContainer;
      }
      if (_isSelectedOption(option)) {
        return Theme.of(context).colorScheme.errorContainer;
      }
    }
    return Colors.transparent;
  }
}
