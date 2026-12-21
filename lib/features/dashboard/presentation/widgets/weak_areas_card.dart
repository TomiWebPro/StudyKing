import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider;
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class WeakAreasCard extends ConsumerWidget {
  static final Logger _logger = const Logger('WeakAreasCard');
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
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final filteredMastery = syllabusTopicIds == null
        ? allMastery
        : allMastery.where((s) => syllabusTopicIds!.contains(s.topicId)).toList();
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
                      onTap: onTopicTap != null ? () => onTopicTap!(state.topicId) : null,
                      borderRadius: BorderRadius.circular(AppRadius.xs),
                      child: Text(
                        resolveTopicName(state.topicId),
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
                    onPressed: () => _practiceWeakArea(context, ref, state.topicId),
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
                    onPressed: () => _practiceAllWeakAreas(context, ref, weakStates),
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

  void _practiceWeakArea(BuildContext context, WidgetRef ref, String topicId) async {
    if (topicId.isEmpty) return;
    final l10n = AppLocalizations.of(context)!;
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
  }

  void _practiceAllWeakAreas(BuildContext context, WidgetRef ref, List<MasteryState> weakStates) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final questionRepo = ref.read(questionRepositoryProvider);
      final allQResult = await questionRepo.getAll();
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
  }
}
