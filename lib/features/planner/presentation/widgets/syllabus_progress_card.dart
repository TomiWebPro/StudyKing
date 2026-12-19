import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/practice/data/repositories/mastery_graph_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class SyllabusProgressCard extends StatelessWidget {
  final String studentId;
  final SyllabusGoal goal;
  final List<MasteryState>? masteryStatesOverride;
  final int? totalTopicsOverride;

  /// When true the card renders its content without its own [Card] chrome and
  /// without the repeated subject-title header, for embedding inside a parent
  /// card that already provides the surface and padding (see
  /// [SubjectProgressTabs]). The parent is responsible for padding.
  final bool embedded;

  /// Injectable repositories for the default (non-overridden) load path;
  /// tests substitute in-memory fakes so no Hive box is opened.
  final TopicRepository? topicRepository;
  final MasteryGraphRepository? masteryGraphRepository;

  const SyllabusProgressCard({
    super.key,
    required this.studentId,
    required this.goal,
    this.masteryStatesOverride,
    this.totalTopicsOverride,
    this.embedded = false,
    this.topicRepository,
    this.masteryGraphRepository,
  });

  @override
  Widget build(BuildContext context) {
    if (masteryStatesOverride != null && totalTopicsOverride != null) {
      return _buildContent(
        context,
        masteryStatesOverride!,
        totalTopicsOverride!,
      );
    }
    return FutureBuilder<_ProgressData>(
      future: _loadProgress(),
      builder: (context, snapshot) {
        final l10n = AppLocalizations.of(context)!;
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _buildLoading(context, l10n);
        }
        final data = snapshot.data;
        if (data == null) {
          return _buildEmpty(context);
        }
        return _buildContent(context, data.masteryStates, data.totalTopics);
      },
    );
  }

  Future<_ProgressData> _loadProgress() async {
    final topicRepo = topicRepository ?? TopicRepository();
    await topicRepo.init();
    final topicsResult = await topicRepo.getBySubject(goal.subjectId);
    final allTopics = topicsResult.data ?? [];
    final totalTopics = allTopics.length;

    final masteryRepo = masteryGraphRepository ?? MasteryGraphRepository();
    await masteryRepo.init();
    final masteryResult = await masteryRepo.getAllMasteryStates(studentId);
    // Scope the mastery states to this subject's topics (mirrors the pattern
    // in dashboard_data_providers.dart): getAllMasteryStates returns states
    // for ALL subjects, while totalTopics counts only this subject's topics.
    // Without this filter, masteredCount mixes in proficient topics from other
    // subjects and progress can exceed 1.0 (e.g. "Mastered 13 / 5", 260%).
    final topicIds = allTopics.map((t) => t.id).toSet();
    final states = (masteryResult.data ?? [])
        .where((m) => topicIds.contains(m.topicId))
        .toList();

    return _ProgressData(masteryStates: states, totalTopics: totalTopics);
  }

  /// Wraps [child] in the card surface unless this instance is [embedded], in
  /// which case the parent already provides the card and its padding.
  Widget _chrome(BuildContext context, Widget child) {
    if (embedded) return child;
    return Card(
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: child,
      ),
    );
  }

  Widget _buildLoading(BuildContext context, AppLocalizations l10n) {
    return _chrome(
      context,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LinearProgressIndicator(
            minHeight: AppTheme.regularProgressHeight,
            borderRadius: AppTheme.progressRadius,
          ),
          const SizedBox(height: 12),
          Text(l10n.loadingSyllabusProgress),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return _chrome(
      context,
      Text(
        AppLocalizations.of(context)!.noDataUploaded,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    List<MasteryState> masteryStates,
    int totalTopics,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final subjectMasteryStates = masteryStates
        .where((s) => s.topicId.isNotEmpty)
        .toList();

    final masteredCount = subjectMasteryStates
        .where((s) => s.masteryLevel.index >= MasteryLevel.proficient.index)
        .length;

    final progress = totalTopics > 0 ? masteredCount / totalTopics : 0.0;
    // One semantic color for one value: the shared progress ramp never paints
    // ordinary progress as an error, and the bar and the percent label agree.
    final progressColor = AppTheme.progressColor(progress, context);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!embedded) ...[
          Row(
            children: [
              Icon(
                Icons.menu_book,
                color: Theme.of(context).colorScheme.primary,
                size: AppIconSize.inline,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  goal.subjectTitle.isNotEmpty
                      ? '${goal.subjectTitle} ${l10n.syllabusLabel}'
                      : l10n.syllabusLabel,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: AppWeight.emphasis,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            if (embedded) ...[
              Icon(
                Icons.menu_book,
                color: Theme.of(context).colorScheme.primary,
                size: AppIconSize.inline,
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                masteredCount == 0
                    ? l10n.noProgressYet
                    : '${l10n.mastered} $masteredCount / $totalTopics',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            Text(
              formatPercent(
                progress * 100,
                l10n.localeName,
                minFractionDigits: 0,
                maxFractionDigits: 0,
              ),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: AppWeight.emphasis,
                color: progressColor,
              ),
            ),
          ],
        ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.xs),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: AppTheme.regularProgressHeight,
                borderRadius: AppTheme.progressRadius,
                backgroundColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(progressColor),
              ),
            ),
            if (masteredCount == 0 && totalTopics > 0) ...[
              const SizedBox(height: 12),
              Text(
                l10n.subjectNotPracticedYet(goal.subjectTitle),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.upload_file, size: AppIconSize.small),
                    label: Text(l10n.uploadMaterials),
                    onPressed: () => Navigator.pushNamed(
                      context,
                      AppRoutes.upload,
                      arguments: goal.subjectId,
                    ),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.quiz_outlined, size: AppIconSize.small),
                    label: Text(l10n.practiceQuestions),
                    onPressed: () => Navigator.pushNamed(
                      context,
                      AppRoutes.practiceSession,
                      arguments: PracticeSessionArgs(
                        subjectId: goal.subjectId,
                      ),
                    ),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.school, size: AppIconSize.small),
                    label: Text(l10n.startLesson),
                    // The tutor route needs a concrete topic. Use the
                    // first known topic for this subject; when none is
                    // known yet the chip stays disabled instead of
                    // pretending to act.
                    onPressed: _firstTopicId(masteryStates) == null
                        ? null
                        : () => Navigator.pushNamed(
                            context,
                            AppRoutes.tutor,
                            arguments: TutorArgs(
                              topicId: _firstTopicId(masteryStates)!,
                              topicTitle: goal.subjectTitle.isNotEmpty
                                  ? goal.subjectTitle
                                  : _firstTopicId(masteryStates)!,
                              subjectId: goal.subjectId,
                            ),
                          ),
                  ),
                ],
              ),
            ],
          ],
        );
    return _chrome(context, content);
  }

  String? _firstTopicId(List<MasteryState> masteryStates) {
    for (final state in masteryStates) {
      if (state.topicId.isNotEmpty) return state.topicId;
    }
    return null;
  }
}

class _ProgressData {
  final List<MasteryState> masteryStates;
  final int totalTopics;

  const _ProgressData({required this.masteryStates, required this.totalTopics});
}
