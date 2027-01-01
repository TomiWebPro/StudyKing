import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/in_flight_guard.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider;
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class WeakAreasCard extends ConsumerStatefulWidget {
  final List<MasteryState> allMastery;
  final String Function(String) resolveTopicName;
  final void Function(String topicId)? onTopicTap;
  final Set<String>? syllabusTopicIds;

  const WeakAreasCard({
    super.key,
    required this.allMastery,
    required this.resolveTopicName,
    this.onTopicTap,
    this.syllabusTopicIds,
  });

  @override
  ConsumerState<WeakAreasCard> createState() => _WeakAreasCardState();
}

class _WeakAreasCardState extends ConsumerState<WeakAreasCard>
    with InFlightStateMixin<WeakAreasCard> {
  static final Logger _logger = const Logger('WeakAreasCard');

  /// One key for both launchers: while any practice launch is in flight a
  /// second tap (on either button) is dropped instead of stacking a
  /// duplicate practice route.
  static const String _practiceKey = 'practice';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final filteredMastery = widget.syllabusTopicIds == null
        ? widget.allMastery
        : widget.allMastery
            .where((s) => widget.syllabusTopicIds!.contains(s.topicId))
            .toList();
    // Reuse the canonical mastery rule (#3882) instead of re-deriving a
    // weaker threshold: the card must show the same topics the mentor,
    // snapshot and practice targeting treat as weak.
    final weakStates =
        filteredMastery.where(MasteryStateRepository.isWeakTopic).toList();
    if (weakStates.isEmpty) {
      return Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Center(
          child: Text(
            l10n.noWeakAreasFound,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final isLaunching = isInFlight(_practiceKey);

    return Padding(
      padding: ResponsiveUtils.cardPadding(context),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
          SectionHeader(icon: Icons.warning_amber_rounded, title: l10n.weakAreasAccuracy),
            const Divider(),
            ...weakStates.take(5).map((state) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: widget.onTopicTap != null
                          ? () => widget.onTopicTap!(state.topicId)
                          : null,
                      borderRadius: AppRadius.circularXs,
                      child: Text(
                        widget.resolveTopicName(state.topicId),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ),
                  Text(
                    formatPercent(state.accuracy * 100, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
                    style: TextStyle(
                      fontWeight: AppWeight.title,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.play_arrow, size: AppIconSize.inline),
                    tooltip: l10n.practiceThisTopic,
                    onPressed: isLaunching
                        ? null
                        : () => _practiceWeakArea(context, state.topicId),
                  ),
                ],
              ),
            )),
            if (weakStates.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: isLaunching
                        ? null
                        : () => _practiceAllWeakAreas(context, weakStates),
                    icon: const Icon(Icons.play_arrow),
                    label: Text(l10n.practiceAllWeakAreas),
                    style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.primary),
                  ),
                ),
              ),
          ],
        ),
    );
  }

  Future<void> _practiceWeakArea(BuildContext context, String topicId) async {
    if (topicId.isEmpty) return;
    final l10n = AppLocalizations.of(context)!;
    await runInFlight<void>(_practiceKey, () async {
      try {
        final questionRepo = ref.read(questionRepositoryProvider);
        final allQResult = await questionRepo.getAll();
        if (allQResult.isFailure) {
          // A failed read must not look like an empty question bank.
          _logger.w('Failed to load questions for weak-area practice',
              allQResult.error);
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.failedToLoadQuestions),
              action: SnackBarAction(
                label: l10n.retry,
                onPressed: () => _practiceWeakArea(context, topicId),
              ),
            ),
          );
          return;
        }
        final allQuestions = allQResult.data ?? [];
        final topicQuestions = allQuestions.where((q) => q.topicId == topicId).toList();
        if (topicQuestions.isEmpty) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10n.noQuestionsAvailable)));
          return;
        }
        final scorer = ref.read(readinessScorerProvider);
        final scoredResult = await scorer.scoreQuestions(topicQuestions);
        if (scoredResult.isFailure) {
          _logger.w('Failed to score weak-area questions', scoredResult.error);
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10n.somethingWentWrong)));
          return;
        }
        final scored = scoredResult.data!;
        final orderedIds = scored.map((s) => s.question.id).toList();
        final subjectId = topicQuestions.first.subjectId;
        if (!context.mounted) return;
        await Navigator.pushNamed(
          context,
          AppRoutes.practiceSession,
          arguments: PracticeSessionArgs(
            subjectId: subjectId,
            topicId: topicId,
            orderedQuestionIds: orderedIds,
            questionCount: orderedIds.length,
          ),
        );
      } catch (e) {
        _logger.w('Failed to practice weak area', e);
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.somethingWentWrong)));
      }
    });
  }

  Future<void> _practiceAllWeakAreas(
      BuildContext context, List<MasteryState> weakStates) async {
    final l10n = AppLocalizations.of(context)!;
    await runInFlight<void>(_practiceKey, () async {
      try {
        final questionRepo = ref.read(questionRepositoryProvider);
        final allQResult = await questionRepo.getAll();
        if (allQResult.isFailure) {
          // A failed read must not look like "no weak areas".
          _logger.w('Failed to load questions for weak-areas practice',
              allQResult.error);
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.failedToLoadQuestions),
              action: SnackBarAction(
                label: l10n.retry,
                onPressed: () => _practiceAllWeakAreas(context, weakStates),
              ),
            ),
          );
          return;
        }
        final allQuestions = allQResult.data ?? [];
        // Single derivation: the same syllabus-filtered weak states drive the
        // rows and this action (#534).
        final weakTopicIds = weakStates.map((s) => s.topicId).toSet();
        final weakQuestions = allQuestions
            .where((q) => weakTopicIds.contains(q.topicId))
            .toList();
        if (weakQuestions.isEmpty) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10n.noWeakAreasQuestions)));
          return;
        }
        final questionsBySubject = <String, List<Question>>{};
        for (final q in weakQuestions) {
          questionsBySubject.putIfAbsent(q.subjectId, () => []).add(q);
        }
        if (questionsBySubject.length > 1) {
          // A practice session runs in one subject; never pick an arbitrary one.
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10n.selectSyllabusToPracticeWeakAreas)));
          return;
        }
        final scorer = ref.read(readinessScorerProvider);
        final scoredResult = await scorer.scoreQuestions(weakQuestions);
        if (scoredResult.isFailure) {
          _logger.w('Failed to score weak-area questions', scoredResult.error);
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10n.somethingWentWrong)));
          return;
        }
        final scored = scoredResult.data!;
        final orderedIds = scored.map((s) => s.question.id).toList();
        final subjectId = questionsBySubject.keys.first;
        if (!context.mounted) return;
        await Navigator.pushNamed(
          context,
          AppRoutes.practiceSession,
          arguments: PracticeSessionArgs(
            subjectId: subjectId,
            orderedQuestionIds: orderedIds,
            questionCount: orderedIds.length,
          ),
        );
      } catch (e) {
        _logger.w('Failed to practice weak areas', e);
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.somethingWentWrong)));
      }
    });
  }
}
