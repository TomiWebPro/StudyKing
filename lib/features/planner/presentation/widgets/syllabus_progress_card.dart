import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider;
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart'
    show topicRepositoryProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';

class SyllabusProgressCard extends ConsumerStatefulWidget {
  final String studentId;
  final SyllabusGoal goal;
  final List<MasteryState>? masteryStatesOverride;
  final int? totalTopicsOverride;

  const SyllabusProgressCard({
    super.key,
    required this.studentId,
    required this.goal,
    this.masteryStatesOverride,
    this.totalTopicsOverride,
  });

  @override
  ConsumerState<SyllabusProgressCard> createState() =>
      _SyllabusProgressCardState();
}

class _SyllabusProgressCardState extends ConsumerState<SyllabusProgressCard> {
  static final Logger _logger = const Logger('SyllabusProgressCard');

  /// Cached read so parent rebuilds reuse the same in-flight/completed
  /// future instead of re-querying the topic and mastery boxes on every
  /// build (#1474).
  Future<Result<_ProgressData>>? _progressFuture;

  bool get _hasOverrides =>
      widget.masteryStatesOverride != null &&
      widget.totalTopicsOverride != null;

  @override
  void initState() {
    super.initState();
    if (!_hasOverrides) {
      _progressFuture = _loadProgress();
    }
  }

  @override
  void didUpdateWidget(covariant SyllabusProgressCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final goalChanged = oldWidget.goal.subjectId != widget.goal.subjectId ||
        oldWidget.studentId != widget.studentId;
    if (goalChanged) {
      _progressFuture = _hasOverrides ? null : _loadProgress();
    } else if (!_hasOverrides && _progressFuture == null) {
      // The shared data the parent passed went away (e.g. its provider
      // failed): fall back to one cached local read, not one per build.
      _progressFuture = _loadProgress();
    }
  }

  @override
  Widget build(BuildContext context) {
    final masteryStates = widget.masteryStatesOverride;
    final totalTopics = widget.totalTopicsOverride;
    if (masteryStates != null && totalTopics != null) {
      return _buildContent(context, masteryStates, totalTopics);
    }
    return FutureBuilder<Result<_ProgressData>>(
      future: _progressFuture,
      builder: (context, snapshot) {
        final l10n = AppLocalizations.of(context)!;
        if (snapshot.connectionState != ConnectionState.done) {
          return _buildLoading(context, l10n);
        }
        final result = snapshot.data;
        if (result == null || result.isFailure) {
          return _buildError(context, l10n);
        }
        final data = result.data!;
        return _buildContent(context, data.masteryStates, data.totalTopics);
      },
    );
  }

  Future<Result<_ProgressData>> _loadProgress() async {
    final topicRepo = ref.read(topicRepositoryProvider);
    final masteryService = ref.read(masteryGraphServiceProvider);

    final topicsResult = await topicRepo.getBySubject(widget.goal.subjectId);
    if (topicsResult.isFailure) {
      _logger.w(
        'Failed to load topics for ${widget.goal.subjectId}: '
        '${topicsResult.error}',
      );
      return Result.failure(topicsResult.error);
    }
    final allTopics = topicsResult.data ?? [];

    final masteryResult =
        await masteryService.getAllTopicMastery(widget.studentId);
    if (masteryResult.isFailure) {
      _logger.w(
        'Failed to load mastery states for ${widget.studentId}: '
        '${masteryResult.error}',
      );
      return Result.failure(masteryResult.error);
    }

    // Scope the mastery states to this subject's topics (mirrors the pattern
    // in dashboard_data_providers.dart): getAllMasteryStates returns states
    // for ALL subjects, while totalTopics counts only this subject's topics.
    // Without this filter, masteredCount mixes in proficient topics from other
    // subjects and progress can exceed 1.0 (e.g. "Mastered 13 / 5", 260%).
    final topicIds = allTopics.map((t) => t.id).toSet();
    final states = (masteryResult.data ?? [])
        .where((m) => topicIds.contains(m.topicId))
        .toList();

    return Result.success(
      _ProgressData(masteryStates: states, totalTopics: allTopics.length),
    );
  }

  Widget _buildLoading(BuildContext context, AppLocalizations l10n) {
    return Card(
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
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
      ),
    );
  }

  /// Read failures must be visible: rendering them as 0% tells the student
  /// they made no progress when the data simply could not be read (#1474).
  Widget _buildError(BuildContext context, AppLocalizations l10n) {
    return Card(
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.somethingWentWrong,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () {
                setState(() {
                  _progressFuture = _loadProgress();
                });
              },
              icon: const Icon(Icons.refresh, size: AppIconSize.small),
              label: Text(l10n.retry),
            ),
          ],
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

    return Card(
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
                    widget.goal.subjectTitle.isNotEmpty
                        ? '${widget.goal.subjectTitle} ${l10n.syllabusLabel}'
                        : l10n.syllabusLabel,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: AppWeight.emphasis,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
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
                    color: Theme.of(context).colorScheme.primary,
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
                valueColor: AlwaysStoppedAnimation<Color>(
                  _getProgressColor(context, progress),
                ),
              ),
            ),
            if (masteredCount == 0 && totalTopics > 0) ...[
              const SizedBox(height: 12),
              Text(
                l10n.subjectNotPracticedYet(widget.goal.subjectTitle),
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
                      arguments: widget.goal.subjectId,
                    ),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.quiz_outlined, size: AppIconSize.small),
                    label: Text(l10n.practiceQuestions),
                    onPressed: () => Navigator.pushNamed(
                      context,
                      AppRoutes.practiceSession,
                      arguments: PracticeSessionArgs(
                        subjectId: widget.goal.subjectId,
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
                              topicTitle: widget.goal.subjectTitle.isNotEmpty
                                  ? widget.goal.subjectTitle
                                  : _firstTopicId(masteryStates)!,
                              subjectId: widget.goal.subjectId,
                            ),
                          ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  String? _firstTopicId(List<MasteryState> masteryStates) {
    for (final state in masteryStates) {
      if (state.topicId.isNotEmpty) return state.topicId;
    }
    return null;
  }

  Color _getProgressColor(BuildContext context, double value) {
    if (value >= 0.8) return Theme.of(context).colorScheme.primary;
    if (value >= 0.5) return Theme.of(context).colorScheme.tertiary;
    return Theme.of(context).colorScheme.error;
  }
}

class _ProgressData {
  final List<MasteryState> masteryStates;
  final int totalTopics;

  const _ProgressData({required this.masteryStates, required this.totalTopics});
}
