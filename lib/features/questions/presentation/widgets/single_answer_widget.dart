import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/n77_shapes.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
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
    final city = N77Style.maybeOf(context);
    final gap = ResponsiveUtils.verticalSpacing(context) * 0.75;
    final answers = [
        ...options.map((option) {
          final isIncorrect = isSubmitted &&
              isCorrect != null &&
              _isSelectedOption(option) &&
              !_isCorrectOption(option);
          final isRight =
              isSubmitted && isCorrect != null && _isCorrectOption(option);
          return Padding(
            padding: EdgeInsets.only(bottom: gap),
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
                      : city != null
                      ? ShapeDecoration(
                          color: _getOptionColor(context, option),
                          shape: N77CutBorder(
                            side: BorderSide(
                              color: isIncorrect
                                  ? city.danger
                                  : isRight
                                  ? city.good
                                  : selectedAnswer == option
                                  ? city.signal
                                  : city.lineStrong,
                              width: isRight || selectedAnswer == option
                                  ? 2
                                  : 1,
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
                      else if (city != null)
                        N77Choice(
                          selected: selectedAnswer == option,
                          color: isIncorrect
                              ? theme.colorScheme.error
                              : isRight
                              ? city.good
                              : selectedAnswer == option
                              ? city.signalText
                              : city.textSoft,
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
                        child: ExcludeSemantics(
                          child: RichContentRenderer(
                            content: option,
                            textStyle: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: AppWeight.title,
                              color: isIncorrect
                                  ? theme.colorScheme.onErrorContainer
                                  : null,
                            ),
                          ),
                        ),
                      ),
                      if (city != null && isIncorrect)
                        Icon(Icons.close, color: theme.colorScheme.error)
                      else if (city != null && isRight)
                        Icon(Icons.check, color: city.good),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (city == null)
          ...answers
        else
          _keys(answers, gap),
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

  /// Two beside each other where there is room for it and they are short.
  Widget _keys(List<Widget> answers, double gap) => LayoutBuilder(
    builder: (context, constraints) {
      final two =
          constraints.maxWidth >= 560 &&
          MediaQuery.textScalerOf(context).scale(16) < 21 &&
          options.every((option) => option.length <= 48);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!two)
            ...answers
          else
            for (var i = 0; i < answers.length; i += 2)
              Row(
                spacing: gap,
                children: [
                  Expanded(child: answers[i]),
                  Expanded(
                    child: i + 1 < answers.length
                        ? answers[i + 1]
                        : const SizedBox(),
                  ),
                ],
              ),
        ],
      );
    },
  );

  Widget _buildFeedbackContent(BuildContext context, AppLocalizations l10n) {
    final isSelectionCorrect = isCorrect!;
    final city = N77Style.maybeOf(context);
    final right = city?.good ?? Theme.of(context).colorScheme.tertiary;
    return Container(
      key: ValueKey('feedback_${selectedAnswer}_$correctAnswer'),
      margin: EdgeInsets.only(top: ResponsiveUtils.verticalSpacing(context) * 1.5),
      padding: ResponsiveUtils.cardPadding(context),
      decoration: city != null
          ? ShapeDecoration(
              color: isSelectionCorrect
                  ? right.withValues(alpha: 0.14)
                  : Theme.of(context).colorScheme.errorContainer,
              shape: const N77CutBorder(cuts: N77Cuts.end(12)),
            )
          : BoxDecoration(
        color: isSelectionCorrect
          ? right.withValues(alpha: 0.15)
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
              ? right
              : Theme.of(context).colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Flexible(
            // In a wide window the words would not be seen to belong together.
            flex: city == null ? 1 : 0,
            fit: city == null ? FlexFit.tight : FlexFit.loose,
            child: Text(
              isSelectionCorrect
                ? l10n.correctFeedback
                : l10n.incorrectFeedback,
              style: TextStyle(
                color: isSelectionCorrect
                  ? right
                  : Theme.of(context).colorScheme.onErrorContainer,
                fontWeight: AppWeight.emphasis,
              ),
            ),
          ),
          if (city != null) const SizedBox(width: 12),
          Flexible(
            child: Text(
              isSelectionCorrect ? l10n.selectedRightOption : l10n.tryAgain,
              textAlign: city == null ? TextAlign.end : TextAlign.start,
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
        return N77Style.maybeOf(context)?.good.withValues(alpha: 0.14) ??
            Theme.of(context).colorScheme.tertiaryContainer;
      }
      if (_isSelectedOption(option)) {
        return Theme.of(context).colorScheme.errorContainer.withValues(
          alpha: N77Style.maybeOf(context) == null ? 1 : 0.5,
        );
      }
    }
    return Colors.transparent;
  }
}
