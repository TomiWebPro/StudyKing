import 'package:flutter/material.dart';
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
  static const Object _practiceKey = 'practice';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final filteredMastery = widget.syllabusTopicIds == null
        ? widget.allMastery
        : widget.allMastery
            .where((s) => widget.syllabusTopicIds!.contains(s.topicId))
            .toList();
    final weakStates = filteredMastery.where((s) => s.accuracy < 0.6).toList();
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
                      borderRadius: BorderRadius.circular(AppRadius.xs),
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
                        : () => _practiceAllWeakAreas(context),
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
        final allQuestions = allQResult.data ?? [];
        final topicQuestions = allQuestions.where((q) => q.topicId == topicId).toList();
        if (topicQuestions.isEmpty) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10n.noQuestionsAvailable)));
          return;
        }
        final scorer = ref.read(readinessScorerProvider);
        final scored = await scorer.scoreQuestions(topicQuestions);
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

  Future<void> _practiceAllWeakAreas(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    await runInFlight<void>(_practiceKey, () async {
      try {
        final questionRepo = ref.read(questionRepositoryProvider);
        final allQResult = await questionRepo.getAll();
        final allQuestions = allQResult.data ?? [];
        final weakTopicIds = widget.allMastery
            .where((s) => s.accuracy < 0.6)
            .map((s) => s.topicId)
            .toSet();
        final weakQuestions = allQuestions
            .where((q) => weakTopicIds.contains(q.topicId))
            .toList();
        if (weakQuestions.isEmpty) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10n.noWeakAreasQuestions)));
          return;
        }
        final scorer = ref.read(readinessScorerProvider);
        final scored = await scorer.scoreQuestions(weakQuestions);
        final orderedIds = scored.map((s) => s.question.id).toList();
        final subjectId = weakQuestions.first.subjectId;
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
