import 'package:studyking/core/errors/result.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/practice/data/repositories/mastery_graph_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class SyllabusProgressCard extends StatefulWidget {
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
  State<SyllabusProgressCard> createState() => _SyllabusProgressCardState();
}

class _SyllabusProgressCardState extends State<SyllabusProgressCard> {
  static final Logger _logger = const Logger('SyllabusProgressCard');

  Future<_ProgressData>? _progress;

  bool get _hasOverrides =>
      widget.masteryStatesOverride != null &&
      widget.totalTopicsOverride != null;

  @override
  void initState() {
    super.initState();
    if (!_hasOverrides) _startProgressLoad();
  }

  @override
  void didUpdateWidget(covariant SyllabusProgressCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_hasOverrides) return;
    if (_progress == null ||
        oldWidget.goal.subjectId != widget.goal.subjectId ||
        oldWidget.studentId != widget.studentId ||
        oldWidget.topicRepository != widget.topicRepository ||
        oldWidget.masteryGraphRepository != widget.masteryGraphRepository) {
      _startProgressLoad();
    }
  }

  void _startProgressLoad() {
    final load = _loadProgress();
    // The FutureBuilder below renders the error; mark it handled so an
    // error completing before the next frame is not reported as uncaught.
    load.ignore();
    _progress = load;
  }

  void _retry() {
    setState(_startProgressLoad);
  }

  @override
  Widget build(BuildContext context) {
    if (_hasOverrides) {
      return _buildContent(
        context,
        widget.masteryStatesOverride!,
        widget.totalTopicsOverride!,
      );
    }
    return FutureBuilder<_ProgressData>(
      future: _progress,
      builder: (context, snapshot) {
        final l10n = AppLocalizations.of(context)!;
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _buildLoading(context, l10n);
        }
        if (snapshot.hasError) {
          return _buildError(context, l10n);
        }
        final data = snapshot.data;
        if (data == null) {
          return _buildEmpty(context);
        }
        return _buildContent(context, data.masteryStates, data.totalTopics,
            data.firstTopicId);
      },
    );
  }

  Future<_ProgressData> _loadProgress() async {
    final topicRepo = widget.topicRepository ?? TopicRepository();
    final topicInit = await topicRepo.init();
    if (topicInit.isFailure) {
      // A failed box open must surface as an error state with retry (#2502),
      // never as a fabricated empty progress card.
      _logger.w(
        'Failed to open topics box for syllabus progress: '
        '${topicInit.error ?? 'unknown error'}',
      );
      throw ResultReadError(topicInit.error ?? 'Failed to open topics',
          errorKind: topicInit.errorKind);
    }
    final topicsResult = await topicRepo.getBySubject(widget.goal.subjectId);
    if (topicsResult.isFailure) {
      // A failed read must surface as an error state with retry, never as
      // a fabricated 0% progress card.
      _logger.w(
        'Failed to load topics for syllabus progress: '
        '${topicsResult.error ?? 'unknown error'}',
      );
      throw ResultReadError(topicsResult.error ?? 'Failed to load topics',
          errorKind: topicsResult.errorKind);
    }
    final allTopics = topicsResult.data ?? [];
    final totalTopics = allTopics.length;

    final masteryRepo =
        widget.masteryGraphRepository ?? MasteryGraphRepository();
    final masteryInit = await masteryRepo.init();
    if (masteryInit.isFailure) {
      _logger.w(
        'Failed to open mastery box for syllabus progress: '
        '${masteryInit.error ?? 'unknown error'}',
      );
      throw ResultReadError(masteryInit.error ?? 'Failed to open mastery',
          errorKind: masteryInit.errorKind);
    }
    final masteryResult =
        await masteryRepo.getAllMasteryStates(widget.studentId);
    if (masteryResult.isFailure) {
      _logger.w(
        'Failed to load mastery for syllabus progress: '
        '${masteryResult.error ?? 'unknown error'}',
      );
      throw ResultReadError(masteryResult.error ?? 'Failed to load mastery',
          errorKind: masteryResult.errorKind);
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

    return _ProgressData(
      masteryStates: states,
      totalTopics: totalTopics,
      firstTopicId:
          allTopics.map((t) => t.id).where((id) => id.isNotEmpty).firstOrNull,
    );
  }

  /// Wraps [child] in the card surface unless this instance is [embedded], in
  /// which case the parent already provides the card and its padding.
  Widget _chrome(BuildContext context, Widget child) {
    if (widget.embedded) return child;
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
          LinearProgressIndicator(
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

  Widget _buildError(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    return _chrome(
      context,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.error_outline,
                color: theme.colorScheme.error,
                size: AppIconSize.inline,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.somethingWentWrong,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: _retry,
              icon: const Icon(Icons.refresh),
              label: Text(l10n.retry),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    List<MasteryState> masteryStates,
    int totalTopics, [
    String? firstTopicId,
  ]) {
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
        // Embedded in a parent card: the parent already shows the subject
        // title, so only the inline icon remains (one card, one title).
        if (!widget.embedded) ...[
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
                      ? l10n.subjectSyllabus(widget.goal.subjectTitle)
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
            if (widget.embedded) ...[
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
          borderRadius: AppRadius.circularXs,
          child: LinearProgressIndicator(
            value: progress,
            minHeight: AppTheme.regularProgressHeight,
            borderRadius: AppTheme.progressRadius,
            backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
            valueColor: AlwaysStoppedAnimation<Color>(progressColor),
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
                onPressed: _firstTopicId(masteryStates, firstTopicId) == null
                    ? null
                    : () => Navigator.pushNamed(
                        context,
                        AppRoutes.tutor,
                        arguments: TutorArgs(
                          topicId: _firstTopicId(masteryStates, firstTopicId)!,
                          topicTitle: widget.goal.subjectTitle.isNotEmpty
                              ? widget.goal.subjectTitle
                              : _firstTopicId(masteryStates, firstTopicId)!,
                          subjectId: widget.goal.subjectId,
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

  /// The topic "Start lesson" opens: one with mastery evidence, else the
  /// subject's first topic, so a fresh subject can start too (#4188).
  String? _firstTopicId(List<MasteryState> masteryStates, String? fallback) {
    for (final state in masteryStates) {
      if (state.topicId.isNotEmpty) return state.topicId;
    }
    return fallback;
  }
}

class _ProgressData {
  final List<MasteryState> masteryStates;
  final int totalTopics;
  final String? firstTopicId;

  const _ProgressData({
    required this.masteryStates,
    required this.totalTopics,
    this.firstTopicId,
  });
}
