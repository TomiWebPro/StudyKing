import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/status_badge.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class EmptyDashboardChecklist extends StatefulWidget {
  final ChecklistProgress progress;

  const EmptyDashboardChecklist({
    super.key,
    this.progress = const ChecklistProgress(),
  });

  @override
  State<EmptyDashboardChecklist> createState() =>
      _EmptyDashboardChecklistState();
}

class _EmptyDashboardChecklistState extends State<EmptyDashboardChecklist> {
  bool _showCelebration = false;

  @override
  void initState() {
    super.initState();
    if (widget.progress.isComplete) {
      _showCelebration = true;
    }
  }

  @override
  void didUpdateWidget(EmptyDashboardChecklist oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.progress.isComplete && widget.progress.isComplete) {
      setState(() => _showCelebration = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    if (_showCelebration) {
      return Card(
        child: Padding(
          padding: ResponsiveUtils.cardPadding(context),
          child: Column(
            children: [
              Icon(
                Icons.celebration,
                size: ResponsiveUtils.emptyStateIconSize(context),
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Text(
                l10n.setupCompleteTitle,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                l10n.setupCompleteDesc,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              Text(
                l10n.suggestedNextActions,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: AppWeight.title,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              _buildSuggestionChip(
                context,
                Icons.quiz_outlined,
                l10n.suggestedPrompts,
              ),
              const SizedBox(height: 8),
              _buildSuggestionChip(
                context,
                Icons.smart_toy,
                l10n.scheduleAiTutorDesc,
              ),
              const SizedBox(height: 8),
              _buildSuggestionChip(context, Icons.auto_awesome, l10n.mentor),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => setState(() => _showCelebration = false),
                child: Text(l10n.getStarted),
              ),
            ],
          ),
        ),
      );
    }

    final items = <_ChecklistData>[
      _ChecklistData(
        icon: Icons.library_add,
        title: l10n.addSubject,
        subtitle: l10n.addSubjectDesc,
        stepNumber: 1,
        onTap: () => Navigator.pushNamed(context, AppRoutes.subjectSelection),
        completed: widget.progress.hasSubjects,
      ),
      _ChecklistData(
        icon: Icons.upload_file,
        title: l10n.uploadMaterial,
        subtitle: l10n.uploadMaterialDesc,
        hint: l10n.configureApiKey,
        stepNumber: 2,
        onTap: () => Navigator.pushNamed(context, AppRoutes.upload),
        completed: widget.progress.hasSources,
      ),
      _ChecklistData(
        icon: Icons.quiz_outlined,
        title: l10n.startPracticing,
        subtitle: l10n.takePracticeQuizDesc,
        hint: l10n.uploadMaterial,
        stepNumber: 3,
        onTap: () => Navigator.pushNamed(context, AppRoutes.subjectSelection),
        completed: widget.progress.hasPracticeSessions,
      ),
      _ChecklistData(
        icon: Icons.smart_toy,
        title: l10n.scheduleAiTutor,
        subtitle: l10n.scheduleAiTutorDesc,
        hint: l10n.generatePlan,
        stepNumber: 4,
        onTap: () => Navigator.pushNamed(context, AppRoutes.planner),
        completed: widget.progress.hasScheduledLessons,
      ),
    ];

    final firstIncompleteIndex = items.indexWhere((item) => !item.completed);

    return Card(
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              icon: Icons.rocket_launch,
              title: l10n.gettingStarted,
              trailing: widget.progress.isEmpty
                  ? null
                  : StatusBadge(
                      label:
                          '${widget.progress.completedCount} / ${widget.progress.totalCount}',
                      background: theme.colorScheme.primaryContainer,
                      foreground: theme.colorScheme.onPrimaryContainer,
                    ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.gettingStartedDesc,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            ResponsiveUtils.cardRows(
              items.asMap().entries.map((entry) {
                final i = entry.key;
                final item = entry.value;
                final isFirstIncomplete = i == firstIncompleteIndex;
                final showStepNumber = item.completed;
                final showHint =
                    !item.completed && item.hint != null && isFirstIncomplete;

                return Semantics(
                  button: true,
                  child: InkWell(
                    onTap: item.completed ? null : item.onTap,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 200),
                      opacity: item.completed ? 0.6 : 1.0,
                      child: Container(
                        decoration: isFirstIncomplete
                            ? BoxDecoration(
                                border: Border.all(
                                  color: theme.colorScheme.primary.withValues(
                                    alpha: 0.4,
                                  ),
                                ),
                                borderRadius: BorderRadius.circular(
                                  AppRadius.md,
                                ),
                              )
                            : null,
                        padding: EdgeInsets.all(isFirstIncomplete ? 3 : 4),
                        child: Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: item.completed
                                    ? theme.colorScheme.primaryContainer
                                    : isFirstIncomplete
                                    ? theme.colorScheme.primary.withValues(
                                        alpha: 0.15,
                                      )
                                    : theme.colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.md,
                                ),
                              ),
                              child: Icon(
                                item.completed ? Icons.check_circle : item.icon,
                                color: item.completed
                                    ? theme.colorScheme.primary
                                    : isFirstIncomplete
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      if (showStepNumber)
                                        Padding(
                                          padding:
                                              const EdgeInsetsDirectional.only(
                                                end: 6,
                                              ),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: theme
                                                  .colorScheme
                                                  .surfaceContainerHighest,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    AppRadius.sm,
                                                  ),
                                            ),
                                            child: Text(
                                              '${item.stepNumber}',
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                    color: theme
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                    fontWeight: AppWeight.title,
                                                  ),
                                            ),
                                          ),
                                        ),
                                      Flexible(
                                        child: Text(
                                          item.title,
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                                fontWeight: AppWeight.title,
                                                decoration: item.completed
                                                    ? TextDecoration.lineThrough
                                                    : null,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (isFirstIncomplete)
                                        Padding(
                                          padding:
                                              const EdgeInsetsDirectional.only(
                                                end: 6,
                                              ),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: theme.colorScheme.primary,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    AppRadius.sm,
                                                  ),
                                            ),
                                            child: Text(
                                              l10n.nextStep,
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                    color: theme
                                                        .colorScheme
                                                        .onPrimary,
                                                    fontWeight:
                                                        AppWeight.emphasis,
                                                  ),
                                            ),
                                          ),
                                        ),
                                      Padding(
                                        padding: EdgeInsets.zero,
                                        child: Text(
                                          item.completed
                                              ? l10n.completed
                                              : item.subtitle,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: item.completed
                                                    ? theme.colorScheme.primary
                                                    : isFirstIncomplete
                                                    ? theme.colorScheme.primary
                                                    : theme
                                                          .colorScheme
                                                          .onSurfaceVariant,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (showHint && item.hint != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.info_outline,
                                            size: AppIconSize.badge,
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                          const SizedBox(width: 4),
                                          Flexible(
                                            child: Text(
                                              item.hint!,
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                    color: theme
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                    fontStyle: FontStyle.italic,
                                                  ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (!item.completed)
                              DirectionalChevron(
                                color: isFirstIncomplete
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
              columns: ResponsiveUtils.breakpointOf(context).isLg ? 2 : 1,
              gap: 16,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSuggestionChip(
    BuildContext context,
    IconData icon,
    String label,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: AppIconSize.inline,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}

class _ChecklistData {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? hint;
  final int stepNumber;
  final VoidCallback onTap;
  final bool completed;

  const _ChecklistData({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.hint,
    required this.stepNumber,
    required this.onTap,
    this.completed = false,
  });
}
