import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_mode_card.dart';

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
              padding: const EdgeInsets.all(12),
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
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 700;
            final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
            final columns = wide
                ? 5
                : largeText && constraints.maxWidth < 500
                ? 1
                : 2;
            return ResponsiveUtils.cardRows([
              PracticeModeCard(
                icon: Icons.flash_on,
                title: l10n.quickPractice,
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
                icon: Icons.schedule,
                title: l10n.spacedRepetition,
                subtitle: _getSpacedRepetitionSubtitle(l10n),
                color: Theme.of(context).colorScheme.tertiary,
                onTap: dueCounts.values.any((c) => c > 0)
                    ? onSpacedRepetition
                    : null,
                onTapDisabled: dueCounts.values.every((c) => c <= 0)
                    ? () => _showDisabledCardDialog(
                        context,
                        l10n.spacedRepetition,
                        l10n.noReviewsScheduled,
                        l10n.practice,
                        onQuickPractice,
                      )
                    : null,
                badge: () {
                  final total = dueCounts.values.fold(0, (a, b) => a + b);
                  return total > 0 ? total : null;
                }(),
              ),
              PracticeModeCard(
                icon: Icons.category,
                title: l10n.topicFocus,
                subtitle: l10n.practiceSpecificTopics,
                color: Theme.of(context).colorScheme.secondary,
                onTap: onTopicFocus,
              ),
              PracticeModeCard(
                icon: Icons.bar_chart,
                title: l10n.weakAreas,
                subtitle: l10n.focusOnMistakes,
                color: Theme.of(context).colorScheme.error,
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
                icon: Icons.person,
                title: l10n.manual,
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
            ], columns: columns);
          },
        ),
      ],
    );
  }

  String _getQuickPracticeSubtitle(AppLocalizations l10n) {
    if (totalQuestionCount == 0) return l10n.uploadMaterialsToCreateQuestions;
    if (totalQuestionCount < 10) return l10n.questionsCount(totalQuestionCount);
    return l10n.randomQuestions(10);
  }

  String _getSpacedRepetitionSubtitle(AppLocalizations l10n) {
    final totalDue = dueCounts.values.fold(0, (a, b) => a + b);
    if (isLoadingDueCounts) return l10n.comingSoon;
    if (totalDue == 0) return l10n.noReviewsScheduled;
    return l10n.dueQuestionsCount(totalDue);
  }
}
