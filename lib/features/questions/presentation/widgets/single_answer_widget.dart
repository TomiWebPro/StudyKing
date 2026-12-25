import 'package:flutter/material.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/utils/answer_comparator.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../core/widgets/rich_content_renderer.dart';

class SingleAnswerWidget extends StatelessWidget {
  final List<String> options;
  final String? correctAnswer;
  final String? selectedAnswer;
  final bool? isCorrect;
  final bool isFeedbackVisible;
  final ValueChanged<String?> onAnswerSelected;
  final bool isSubmitted;
  final bool reduceMotion;

  const SingleAnswerWidget({
    super.key,
    required this.options,
    this.correctAnswer,
    this.selectedAnswer,
    this.isCorrect,
    this.isFeedbackVisible = false,
    required this.isSubmitted,
    required this.onAnswerSelected,
    this.reduceMotion = false,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final archive = R99Style.maybeOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...options.map((option) {
          final isIncorrect = isSubmitted &&
              isCorrect != null &&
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
                borderRadius: AppRadius.circularSm,
                child: Container(
                  padding: ResponsiveUtils.cardPadding(context),
                  decoration: archive != null
                      // Lines on a form; the mark in front is what is chosen.
                      ? BoxDecoration(
                          color: _getOptionColor(context, option),
                          border: Border(
                            bottom: BorderSide(
                              color: selectedAnswer == option
                                  ? archive.accentText
                                  : archive.lineStrong,
                              width: selectedAnswer == option ? 2 : 1,
                            ),
                          ),
                        )
                      : BoxDecoration(
                    color: _getOptionColor(context, option),
                    borderRadius: AppRadius.circularSm,
                    border: Border.all(
                      color: selectedAnswer == option
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.outline,
                      width: 2,
                    ),
                  ),
                  child: Row(
                    children: [
                      if (archive != null)
                        R99Choice(
                          selected: selectedAnswer == option,
                          color: isIncorrect
                              ? theme.colorScheme.onErrorContainer
                              : selectedAnswer == option
                              ? archive.accentText
                              : archive.textMuted,
                        )
                      else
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

        if (isFeedbackVisible && isCorrect != null)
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
    final isSelectionCorrect = isCorrect!;
    return Container(
      key: ValueKey('feedback_${selectedAnswer}_$correctAnswer'),
      margin: EdgeInsets.only(top: ResponsiveUtils.verticalSpacing(context) * 1.5),
      padding: ResponsiveUtils.cardPadding(context),
      decoration: BoxDecoration(
        color: isSelectionCorrect
          ? Theme.of(context).colorScheme.tertiary.withValues(alpha: 0.15)
          : Theme.of(context).colorScheme.errorContainer,
        borderRadius: AppRadius.circularSm,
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

  // The model supplies the selected answer's verdict. The rubric can
  // separately highlight the expected option after a wrong selection.
  bool _isCorrectOption(String option) {
    if (_isSelectedOption(option)) return isCorrect == true;
    return isCorrect == false && correctAnswer != null &&
        AnswerComparator.areEquivalent(option, correctAnswer!);
  }

  String _optionSemanticsLabel(String option, AppLocalizations l10n) {
    if (!isSubmitted || isCorrect == null) return option;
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
    if (isSubmitted && isCorrect != null) {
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
