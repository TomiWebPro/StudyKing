import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/in_flight_guard.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/features/dashboard/providers/dashboard_data_providers.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

final dashboardUpcomingLessonsProvider =
    FutureProvider.family<List<Session>, String>((ref, studentId) async {
      final plannerService = ref.watch(plannerServiceProvider);
      final result = await plannerService.getScheduledLessons();
      // Both repositories can contain several students after a restore (#535).
      return result
          .requireData(
            logger: NextUpCard._logger,
            context: 'Failed to load scheduled lessons',
          )
          .where((s) => s.studentId == studentId)
          .toList();
    });

final dashboardWeakTopicsProvider =
    FutureProvider.family<List<MasteryState>, String>((ref, studentId) async {
      // Reuse the dashboard's single mastery scan (#2306) instead of walking
      // the mastery box again; the shared predicate matches
      // `MasteryGraphService.getWeakTopics` (weak = attempted and below the
      // accuracy threshold), sorted weakest-first as before.
      final allMastery = await ref.watch(
        dashboardAllMasteryProvider(studentId).future,
      );
      final weak = allMastery
          .where(MasteryStateRepository.isWeakTopic)
          .toList();
      weak.sort((a, b) => a.accuracy.compareTo(b.accuracy));
      return weak;
    });

class NextUpCard extends ConsumerStatefulWidget {
  static final Logger _logger = const Logger('NextUpCard');

  final String studentId;

  const NextUpCard({super.key, required this.studentId});

  @override
  ConsumerState<NextUpCard> createState() => _NextUpCardState();
}

class _NextUpCardState extends ConsumerState<NextUpCard>
    with InFlightStateMixin<NextUpCard> {
  static const String _plannerKey = 'next-up:planner';
  static const String _reviewsKey = 'next-up:reviews';
  static const String _weakTopicsKey = 'next-up:weak-topics';

  @override
  Widget build(BuildContext context) {
    final studentId = widget.studentId;
    final dueReviewsAsync = ref.watch(dashboardDueReviewsProvider(studentId));
    final upcomingLessonsAsync = ref.watch(
      dashboardUpcomingLessonsProvider(studentId),
    );
    final weakTopicsAsync = ref.watch(dashboardWeakTopicsProvider(studentId));
    final subjectsAsync = ref.watch(subjectListProvider);
    final topicTitles =
        ref.watch(topicTitlesProvider).valueOrNull ?? const <String, String>{};
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final l10n = AppLocalizations.of(context)!;
    // A failed or still-loading due-reviews read must never render as
    // "All caught up": errors surface through the dashboard's retry widget
    // and loading shows a spinner until the real count arrives.
    if (dueReviewsAsync.hasError && !dueReviewsAsync.hasValue) {
      return const SizedBox.shrink();
    }
    final placeholder = Card(
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        // The dashboard loading skeleton already announces once (#260);
        // the card placeholder must not queue a second announcement.
        child: const Center(
          child: LoadingIndicator(strokeWidth: 2, announce: false),
        ),
      ),
    );
    if (dueReviewsAsync.isLoading && !dueReviewsAsync.hasValue) {
      return placeholder;
    }
    final dueReviews = dueReviewsAsync.valueOrNull;
    final dueCount = dueReviews?.totalDue ?? 0;
    final dueSubjects =
        dueReviews?.subjectBreakdown.where((s) => s.dueCount > 0).toList() ??
        const <SubjectDueCount>[];
    final upcomingLessons = upcomingLessonsAsync.valueOrNull ?? [];
    final weakTopics = weakTopicsAsync.valueOrNull ?? const <MasteryState>[];
    final weakCount = weakTopics.length;
    final subjects = subjectsAsync.valueOrNull ?? const [];
    final subjectNames = {
      for (final subject in subjects) subject.id: subject.name,
    };
    final nextLesson = upcomingLessons.isEmpty ? null : upcomingLessons[0];
    // A failed read is not an empty one: say which part is missing.
    final lessonsFailed =
        upcomingLessonsAsync.hasError && !upcomingLessonsAsync.isLoading;
    final weakFailed = weakTopicsAsync.hasError && !weakTopicsAsync.isLoading;
    final nothingFound =
        dueCount == 0 && upcomingLessons.isEmpty && weakCount == 0;
    final failed = lessonsFailed || weakFailed;

    if (nothingFound &&
        !failed &&
        (!upcomingLessonsAsync.hasValue || !weakTopicsAsync.hasValue)) {
      return placeholder;
    }

    if (nothingFound && !failed) {
      return Card(
        child: Padding(
          padding: ResponsiveUtils.cardPadding(context),
          child: Row(
            children: [
              Icon(
                Icons.check_circle,
                color: cs.primary,
                size: AppIconSize.inline,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.allCaughtUp,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(icon: Icons.trending_up, title: l10n.nextUp),
            if (nextLesson != null)
              _buildActionTile(
                context: context,
                guardKey: _plannerKey,
                icon: Icons.schedule,
                iconColor: cs.tertiary,
                title:
                    nextLesson.tutorMetadata?.topicTitle ??
                    nextLesson.topicId ??
                    l10n.scheduledLesson,
                subtitle: l10n.upcomingLessonsCount(upcomingLessons.length),
                launch: () async {
                  await Navigator.pushNamed(context, AppRoutes.planner);
                },
              ),
            if (lessonsFailed)
              _buildRetryRow(
                l10n.nextUpLessonsUnavailable,
                () =>
                    ref.invalidate(dashboardUpcomingLessonsProvider(studentId)),
              ),
            if (dueCount > 0)
              _buildActionTile(
                context: context,
                guardKey: _reviewsKey,
                icon: Icons.autorenew,
                iconColor: cs.primary,
                title: l10n.reviewsDueCount(dueCount),
                subtitle: l10n.dueForReviewSubtitle,
                launch: () => _openDueReviews(context, dueSubjects, dueCount),
              ),
            if (weakCount > 0)
              _buildActionTile(
                context: context,
                guardKey: _weakTopicsKey,
                icon: Icons.psychology,
                iconColor: cs.error,
                title: l10n.weakTopicsCount(weakCount),
                subtitle: l10n.practiceWeakAreas,
                launch: () => _openWeakTopics(
                  context,
                  weakTopics,
                  subjectNames,
                  topicTitles,
                ),
              ),
            if (weakFailed)
              _buildRetryRow(l10n.nextUpWeakTopicsUnavailable, () {
                ref.invalidate(dashboardAllMasteryProvider(studentId));
                ref.invalidate(dashboardWeakTopicsProvider(studentId));
              }),
          ],
        ),
      ),
    );
  }

  Widget _buildRetryRow(String message, VoidCallback onRetry) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(message, style: Theme.of(context).textTheme.bodySmall),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: AppIconSize.inline),
              label: Text(AppLocalizations.of(context)!.retry),
            ),
          ],
        ),
      ),
    );
  }

  /// Opens a spaced-repetition session for the subject(s) owning the due
  /// reviews: a single owner navigates directly, several owners ask the
  /// student to pick. Never substitutes an arbitrary subject.
  Future<void> _openDueReviews(
    BuildContext context,
    List<SubjectDueCount> dueSubjects,
    int dueCount,
  ) async {
    if (dueSubjects.isEmpty) {
      _showAddSubjectMessage(context);
      return;
    }
    if (dueSubjects.length == 1) {
      await _openPracticeSession(
        context,
        subjectId: dueSubjects[0].subjectId,
        isSpacedRepetition: true,
      );
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    final sorted = [...dueSubjects]
      ..sort((a, b) => b.dueCount.compareTo(a.dueCount));
    await _showPracticePicker(
      context,
      title: l10n.reviewsDueCount(dueCount),
      entries: [
        for (final subject in sorted)
          _PracticePickerEntry.action(
            icon: Icons.autorenew,
            title: subject.subjectName,
            subtitle: l10n.dueQuestionsCount(subject.dueCount),
            onTap: () => _openPracticeSession(
              context,
              subjectId: subject.subjectId,
              isSpacedRepetition: true,
            ),
          ),
      ],
    );
  }

  /// Opens practice for the weak topic(s): a single subject navigates
  /// directly (adding the topic when it is the only weak one), several
  /// subjects open a picker grouped by subject then topic. Entries whose
  /// subject is unknown stay visible but disabled - never guessed.
  Future<void> _openWeakTopics(
    BuildContext context,
    List<MasteryState> weakTopics,
    Map<String, String> subjectNames,
    Map<String, String> topicTitles,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final grouped = <String, List<MasteryState>>{};
    for (final state in weakTopics) {
      grouped.putIfAbsent(state.subjectId, () => []).add(state);
    }
    if (grouped.isEmpty) {
      _showAddSubjectMessage(context);
      return;
    }
    if (grouped.length == 1) {
      final subjectId = grouped.keys.single;
      if (subjectId.isNotEmpty) {
        final topics = grouped[subjectId]!;
        await _openPracticeSession(
          context,
          subjectId: subjectId,
          topicId: topics.length == 1 ? topics[0].topicId : null,
        );
        return;
      }
    }
    final subjectIds = grouped.keys.toList()
      ..sort(
        (a, b) => _subjectLabel(
          subjectNames,
          a,
          l10n,
        ).compareTo(_subjectLabel(subjectNames, b, l10n)),
      );
    await _showPracticePicker(
      context,
      title: l10n.practiceWeakAreas,
      entries: [
        for (final subjectId in subjectIds) ...[
          _PracticePickerEntry.header(
            _subjectLabel(subjectNames, subjectId, l10n),
          ),
          for (final state in grouped[subjectId]!)
            _PracticePickerEntry.action(
              icon: Icons.psychology,
              title: topicTitles[state.topicId] ?? state.topicId,
              subtitle: formatPercent(
                state.accuracy * 100,
                l10n.localeName,
                minFractionDigits: 0,
                maxFractionDigits: 0,
              ),
              onTap: subjectId.isEmpty
                  ? null
                  : () => _openPracticeSession(
                      context,
                      subjectId: subjectId,
                      topicId: state.topicId,
                    ),
            ),
        ],
      ],
    );
  }

  static String _subjectLabel(
    Map<String, String> subjectNames,
    String subjectId,
    AppLocalizations l10n,
  ) {
    if (subjectId.isEmpty) return l10n.unknown;
    return subjectNames[subjectId] ?? subjectId;
  }

  Future<void> _openPracticeSession(
    BuildContext context, {
    required String subjectId,
    String? topicId,
    bool isSpacedRepetition = false,
  }) {
    return Navigator.pushNamed(
      context,
      AppRoutes.practiceSession,
      arguments: PracticeSessionArgs(
        subjectId: subjectId,
        topicId: topicId,
        isSpacedRepetition: isSpacedRepetition,
      ),
    );
  }

  void _showAddSubjectMessage(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context)!.addSubjectFirst)),
    );
  }

  Future<void> _showPracticePicker(
    BuildContext context, {
    required String title,
    required List<_PracticePickerEntry> entries,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.6,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final entry in entries)
                        if (entry.isHeader)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                            child: Text(
                              entry.title,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          )
                        else
                          ListTile(
                            leading: Icon(entry.icon ?? Icons.play_arrow),
                            title: Text(entry.title),
                            subtitle: entry.subtitle == null
                                ? null
                                : Text(entry.subtitle!),
                            enabled: entry.onTap != null,
                            onTap: entry.onTap == null
                                ? null
                                : () {
                                    Navigator.pop(sheetContext);
                                    entry.onTap!();
                                  },
                          ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildActionTile({
    required BuildContext context,
    required String guardKey,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required Future<void> Function() launch,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: RowLeading.icon(icon, color: iconColor),
      title: Text(
        title,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(fontWeight: AppWeight.medium),
      ),
      subtitle: Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
      trailing: DirectionalChevron(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      // The guard holds until the pushed route is popped, so a double tap
      // cannot stack two identical screens.
      onTap: isInFlight(guardKey)
          ? null
          : () {
              unawaited(runInFlight<void>(guardKey, launch));
            },
    );
  }
}

class _PracticePickerEntry {
  final bool isHeader;
  final IconData? icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  const _PracticePickerEntry.header(this.title)
    : isHeader = true,
      icon = null,
      subtitle = null,
      onTap = null;

  const _PracticePickerEntry.action({
    this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  }) : isHeader = false;
}
