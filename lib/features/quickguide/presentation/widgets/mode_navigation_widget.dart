// ignore_for_file: discarded_futures, unawaited_futures
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Quick navigation from the Quick Guide to every study mode.
///
/// Practice and AI Tutor need a subject (and, for the tutor, a topic)
/// context; when none exists they explain what to create instead of
/// pushing a route that would land on the router's error screen (#1438).
class ModeNavigationWidget extends ConsumerWidget {
  const ModeNavigationWidget({super.key});

  static final Logger _logger = const Logger('ModeNavigationWidget');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final subjects = ref.watch(subjectListProvider).valueOrNull ?? const [];
    final primarySubject = subjects.firstOrNull;

    return Container(
      padding: ResponsiveUtils.listPadding(context),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        border: Border(
          bottom: BorderSide(color: colorScheme.outlineVariant, width: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            headingLevel: 2,
            child: Text(
              l10n.chooseStudyMode,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: AppWeight.title),
            ),
          ),
          const SizedBox(height: 12),
          FocusTraversalGroup(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildModeCard(
                    context,
                    icon: Icons.smart_toy,
                    title: l10n.aiTutor,
                    subtitle: l10n.interactiveConversationalLessons,
                    color: colorScheme.primary,
                    onTap: () => _openTutor(context, ref, primarySubject),
                  ),
                  _buildModeCard(
                    context,
                    icon: Icons.quiz,
                    title: l10n.practice,
                    subtitle: l10n.quickGuidePracticeSubtitle,
                    color: colorScheme.tertiary,
                    onTap: () => _openPractice(context, primarySubject),
                  ),
                  _buildModeCard(
                    context,
                    icon: Icons.menu_book,
                    title: l10n.lessonsTab,
                    subtitle: l10n.quickGuideLessonsSubtitle,
                    color: colorScheme.secondary,
                    onTap: () =>
                        Navigator.pushNamed(context, AppRoutes.topicList),
                  ),
                  _buildModeCard(
                    context,
                    icon: Icons.auto_awesome,
                    title: l10n.mentor,
                    subtitle: l10n.personalStudyAssistantPlanner,
                    color: colorScheme.secondary,
                    onTap: () => Navigator.pushNamed(context, AppRoutes.mentor),
                  ),
                  _buildModeCard(
                    context,
                    icon: Icons.event_note,
                    title: l10n.studyPlannerShort,
                    subtitle: l10n.quickGuidePlannerSubtitle,
                    color: colorScheme.tertiary,
                    onTap: () =>
                        Navigator.pushNamed(context, AppRoutes.planner),
                  ),
                  _buildModeCard(
                    context,
                    icon: Icons.timer_outlined,
                    title: l10n.focusTab,
                    subtitle: l10n.quickGuideFocusSubtitle,
                    color: colorScheme.primary,
                    onTap: () =>
                        Navigator.pushNamed(context, AppRoutes.focusMode),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  void _openPractice(BuildContext context, Subject? subject) {
    if (subject == null) {
      _showNeedsSubjectDialog(context);
      return;
    }
    Navigator.pushNamed(
      context,
      AppRoutes.practiceSession,
      arguments: PracticeSessionArgs(subjectId: subject.id),
    );
  }

  Future<void> _openTutor(
    BuildContext context,
    WidgetRef ref,
    Subject? subject,
  ) async {
    if (subject == null) {
      _showNeedsSubjectDialog(context);
      return;
    }
    final topicsResult = await ref.read(topicRepositoryProvider).getAll();
    if (!context.mounted) return;
    if (topicsResult.isFailure) {
      _logger.w('Failed to load topics for AI Tutor', topicsResult.error);
      _showNeedsSubjectDialog(context);
      return;
    }
    final topics = topicsResult.data ?? const <Topic>[];
    final subjectTopic = topics
        .where(
          (t) => t.subjectId == subject.id || subject.topicIds.contains(t.id),
        )
        .firstOrNull;
    if (subjectTopic == null) {
      _showNeedsSubjectDialog(context);
      return;
    }
    Navigator.pushNamed(
      context,
      AppRoutes.tutor,
      arguments: TutorArgs(
        topicId: subjectTopic.id,
        topicTitle: subjectTopic.title,
        subjectId: subject.id,
      ),
    );
  }

  void _showNeedsSubjectDialog(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.aiTutor),
        content: Text(l10n.tutorNeedsSubject),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.ok)),
        ],
      ),
    );
  }

  Widget _buildModeCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: SizedBox(
        width: 150,
        child: Semantics(
          button: true,
          label: '$title: $subtitle',
          onTap: onTap,
          // One node carries both the label and the tap action; the InkWell's
          // own (unlabeled) node is excluded (#1368).
          excludeSemantics: true,
          child: Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: AppRadius.circularMd,
              side: BorderSide(color: color.withValues(alpha: 0.3)),
            ),
            child: InkWell(
              borderRadius: AppRadius.circularMd,
              onTap: onTap,
              child: Padding(
                padding: ResponsiveUtils.cardPadding(context),
                child: Column(
                  children: [
                    ExcludeSemantics(
                      child: Icon(icon, color: color, size: 28),
                    ),
                    const SizedBox(height: 8),
                    ExcludeSemantics(
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontWeight: AppWeight.title,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(height: 4),
                    ExcludeSemantics(
                      child: Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
