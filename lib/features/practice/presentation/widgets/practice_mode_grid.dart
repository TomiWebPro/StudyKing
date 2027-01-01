// ignore_for_file: discarded_futures, unawaited_futures
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_mode_card.dart';
import 'package:studyking/features/practice/services/practice_session_sizer.dart';

class PracticeModeGrid extends StatelessWidget {
  final bool isLoadingDueCounts;
  final Map<String, int> dueCounts;
  final bool hasSubjects;
  final int totalQuestionCount;
  final int customQuestionCount;
  final bool isNewUser;
  final VoidCallback onQuickPractice;
  final VoidCallback onSpacedRepetition;
  final VoidCallback onTopicFocus;
  final VoidCallback onWeakAreas;
  final VoidCallback onMyQuestions;

  const PracticeModeGrid({
    super.key,
    required this.isLoadingDueCounts,
    required this.dueCounts,
    required this.hasSubjects,
    this.totalQuestionCount = 0,
    this.customQuestionCount = 0,
    this.isNewUser = false,
    required this.onQuickPractice,
    required this.onSpacedRepetition,
    required this.onTopicFocus,
    required this.onWeakAreas,
    required this.onMyQuestions,
  });

  void _showDisabledCardDialog(
    BuildContext context,
    String title,
    String message,
    String actionLabel,
    VoidCallback action,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(AppLocalizations.of(ctx)!.cancel),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              action();
            },
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isNewUser) ...[
          Card(
            color: Theme.of(
              context,
            ).colorScheme.primaryContainer.withValues(alpha: 0.3),
            child: Padding(
              padding: ResponsiveUtils.cardPadding(context),
              child: Row(
                children: [
                  Icon(
                    Icons.lightbulb_outline,
                    size: AppIconSize.inline,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.firstPracticeBanner,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        ],
        SectionHeader(icon: Icons.grid_view, title: l10n.practiceModes),
        LayoutBuilder(
          builder: (context, constraints) {
            // Count the gaps as well as the cards when enforcing the minimum.
            final ledger = R99Style.maybeOf(context) != null;
            final city = N77Style.maybeOf(context) != null;
            final gap = ledger
                ? 0.0
                : city
                ? 10.0
                : 12.0;
            final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
            // Five enlarged cards still fit in the full desktop column.
            const desktopCard = (ResponsiveUtils.flowMaxWidth - 4 * 12) / 5;
            final minimum = largeText ? desktopCard : 160.0;
            final columns = ledger
                ? 1
                // Keys as wide as their words need, two beside each other.
                : city
                ? (constraints.maxWidth / (largeText ? 460 : 340)).floor().clamp(
                    1,
                    2,
                  )
                : ((constraints.maxWidth + gap) / (minimum + gap)).floor().clamp(
                    largeText ? 1 : 2,
                    5,
                  );
            final titles = [
              l10n.quickPractice,
              l10n.spacedRepetition,
              l10n.topicFocus,
              l10n.weakAreas,
              l10n.manual,
            ];
            // Only reserve a taller title where a neighbor actually wraps.
            final heights = List<double>.filled(titles.length, 0);
            final painter = TextPainter(
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              locale: Localizations.localeOf(context),
              textAlign: TextAlign.center,
            );
            final style = PracticeModeCard.titleStyle(context);
            for (var start = 0; start < titles.length; start += columns) {
              final end = (start + columns).clamp(0, titles.length);
              // A short last row keeps the width of the others.
              final count = city || ledger ? end - start : columns;
              if (count == 1) continue;
              final width =
                  (constraints.maxWidth - gap * (count - 1)) / count -
                  ResponsiveUtils.cardPadding(context).horizontal;
              var height = 0.0;
              for (var i = start; i < end; i++) {
                painter.text = TextSpan(text: titles[i], style: style);
                painter.layout(maxWidth: width.clamp(0, double.infinity));
                if (painter.height > height) height = painter.height;
              }
              heights.fillRange(start, end, height);
            }
            painter.dispose();
            // What is due comes first, and has the key.
            final room = city || ledger;
            final due =
                room &&
                !isLoadingDueCounts &&
                dueCounts.values.any((count) => count > 0);
            final cards = <Widget>[
                PracticeModeCard(
                  order: due ? 2 : 1,
                  action: room && !due ? l10n.startPractice : null,
                  icon: Icons.flash_on,
                  title: titles[0],
                  minTitleHeight: heights[0],
                  subtitle: _getQuickPracticeSubtitle(l10n),
                  color: Theme.of(context).colorScheme.primary,
                  onTap: totalQuestionCount > 0 ? onQuickPractice : null,
                  onTapDisabled: totalQuestionCount == 0
                      ? () => _showDisabledCardDialog(
                          context,
                          l10n.quickPractice,
                          l10n.uploadMaterialsToCreateQuestions,
                          l10n.uploadMaterials,
                          () => Navigator.pushNamed(context, AppRoutes.upload),
                        )
                      : null,
                ),
                PracticeModeCard(
                  order: due ? 1 : 2,
                  action: due ? l10n.startPractice : null,
                  icon: Icons.schedule,
                  title: titles[1],
                  minTitleHeight: heights[1],
                  subtitle: _getSpacedRepetitionSubtitle(l10n),
                  color: Theme.of(context).colorScheme.tertiary,
                  onTap: !isLoadingDueCounts && dueCounts.values.any((c) => c > 0)
                      ? onSpacedRepetition
                      : null,
                  onTapDisabled: !isLoadingDueCounts &&
                          dueCounts.values.every((c) => c <= 0)
                      ? () => _showDisabledCardDialog(
                          context,
                          l10n.spacedRepetition,
                          l10n.noReviewsScheduled,
                          l10n.practice,
                          onQuickPractice,
                        )
                      : null,
                  // The subtitle says it; only the styles that set the figure
                  // apart show it a second time.
                  badge: () {
                    if (!ledger && !city) return null;
                    final total = dueCounts.values.fold(0, (a, b) => a + b);
                    return total > 0 ? total : null;
                  }(),
                ),
                PracticeModeCard(
                  order: 3,
                  icon: Icons.category,
                  title: titles[2],
                  minTitleHeight: heights[2],
                  subtitle: l10n.practiceSpecificTopics,
                  color: Theme.of(context).colorScheme.secondary,
                  onTap: onTopicFocus,
                ),
                PracticeModeCard(
                  order: 4,
                  icon: Icons.bar_chart,
                  title: titles[3],
                  minTitleHeight: heights[3],
                  subtitle: l10n.focusOnMistakes,
                  color: N77Style.lowOf(context),
                  onTap: hasSubjects ? onWeakAreas : null,
                  onTapDisabled: !hasSubjects
                      ? () => _showDisabledCardDialog(
                          context,
                          l10n.weakAreas,
                          l10n.addFirstSubject,
                          l10n.subjects,
                          () => Navigator.pushNamed(
                            context,
                            AppRoutes.subjectSelection,
                          ),
                        )
                      : null,
                ),
                PracticeModeCard(
                  order: 5,
                  icon: Icons.person,
                  title: titles[4],
                  minTitleHeight: heights[4],
                  subtitle: l10n.questionsCount(customQuestionCount),
                  color: Theme.of(context).colorScheme.tertiary,
                  onTap: customQuestionCount > 0 ? onMyQuestions : null,
                  onTapDisabled: customQuestionCount == 0
                      ? () => _showDisabledCardDialog(
                          context,
                          l10n.manual,
                          l10n.noQuestionsAvailable,
                          l10n.createQuestion,
                          () => Navigator.pushNamed(
                            context,
                            AppRoutes.questionBank,
                          ),
                        )
                      : null,
                ),
              ];
            if (!room) {
              return ResponsiveUtils.cardRows(
                cards,
                columns: columns,
                gap: gap,
                keepColumnWidth: true,
              );
            }
            final first = cards.removeAt(due ? 1 : 0);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: gap,
              children: [
                first,
                ResponsiveUtils.cardRows(cards, columns: columns, gap: gap),
              ],
            );
          },
        ),
      ],
    );
  }

  String _getQuickPracticeSubtitle(AppLocalizations l10n) {
    if (totalQuestionCount == 0) return l10n.uploadMaterialsToCreateQuestions;
    if (totalQuestionCount < 10) return l10n.questionsCount(totalQuestionCount);
    // Quick Practice loads the selected subject's questions through
    // PracticeSessionSizer (capped) and orders them by readiness score,
    // never randomly. The global count is only an upper bound for the
    // selected subject, so never promise a fixed 10 random ones (#2462).
    final cap = PracticeSessionSizer.defaultSessionQuestionCap;
    final sessionMax = totalQuestionCount < cap ? totalQuestionCount : cap;
    return l10n.quickPracticeUpToQuestions(sessionMax);
  }

  String _getSpacedRepetitionSubtitle(AppLocalizations l10n) {
    if (isLoadingDueCounts) return l10n.loading;
    final totalDue = dueCounts.values.fold(0, (a, b) => a + b);
    if (totalDue == 0) return l10n.noReviewsScheduled;
    return l10n.dueQuestionsCount(totalDue);
  }
}
