import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/widgets/loading_screen.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/features/planner/presentation/widgets/progress_overlay_widget.dart';
import 'adherence_banner.dart';
import 'daily_plans_section.dart';
import 'missed_lessons_section.dart';
import 'multi_syllabus_input.dart';
import 'pace_adjustment_card.dart';
import 'pending_actions_section.dart';
import 'scheduled_lessons_section.dart';
import 'subject_progress_tabs.dart';
import 'plan_summary_card.dart';
import 'lesson_booking_sheet.dart';
import 'availability_editor_card.dart';
import '../../../../../l10n/generated/app_localizations.dart';

class StudyPlanTab extends ConsumerStatefulWidget {
  final String? fixedStudentId;

  const StudyPlanTab({super.key, this.fixedStudentId});

  @override
  ConsumerState<StudyPlanTab> createState() => _StudyPlanTabState();
}

class _StudyPlanTabState extends ConsumerState<StudyPlanTab>
    with AutomaticKeepAliveClientMixin {
  static final Logger _logger = const Logger('StudyPlanTab');
  String? _selectedSubjectId;
  final TextEditingController _daysController = TextEditingController();
  final TextEditingController _hoursController = TextEditingController();
  final TextEditingController _planNameController = TextEditingController();
  final List<SyllableEntry> _syllabusEntries = [];
  bool _useMultiSyllabus = false;
  bool _showValidation = false;
  bool _isSubmittingPlan = false;

  @override
  void dispose() {
    _daysController.dispose();
    _hoursController.dispose();
    _planNameController.dispose();
    for (final entry in _syllabusEntries) {
      entry.dispose();
    }
    super.dispose();
  }

  /// The subject the form acts on: the explicit selection when it still
  /// exists in the list, otherwise the first loaded subject.
  String? _effectiveSubjectId(List<Subject> subjects) {
    final selected = _selectedSubjectId;
    if (selected != null && subjects.any((s) => s.id == selected)) {
      return selected;
    }
    return subjects.firstOrNull?.id;
  }

  /// Placeholder for the subject slot while the shared list is loading: a
  /// disabled dropdown with a localized hint, so no empty-state card or
  /// "Create subject" action is shown for a list that simply is not here yet.
  Widget _buildSubjectsLoading(BuildContext context, AppLocalizations l10n) {
    return DropdownButtonFormField<String>(
      isDense: true,
      style: Theme.of(context).textTheme.bodyLarge,
      decoration: InputDecoration(labelText: l10n.courseSubject),
      hint: Text(l10n.loadingSubjects),
      isExpanded: true,
      items: const [],
      onChanged: null,
    );
  }

  Future<void> _generatePlan() async {
    // #3454: the first awaits (topic reads) run before the notifier sets
    // `isGenerating`, so a double tap re-entered this method and persisted
    // two plans. Guard synchronously for the whole run.
    if (_isSubmittingPlan) return;
    setState(() => _isSubmittingPlan = true);
    try {
      await _generatePlanOnce();
    } finally {
      if (mounted) setState(() => _isSubmittingPlan = false);
    }
  }

  Future<void> _generatePlanOnce() async {
    final l10nGen = AppLocalizations.of(context)!;
    // Capture the notifier before any await: this tab is disposed when
    // switched offscreen, and `ref` must not be used after disposal.
    final plannerNotifier = ref.read(plannerProvider.notifier);

    if (_useMultiSyllabus) {
      // One invalid row blocks generation: silently dropping it would build
      // a plan from a subset of what the student entered.
      final validations = _syllabusEntries.map(validateSyllableEntry).toList();
      final hasInvalidEntry = validations.any((v) => v.isInvalid);
      final validEntries = [
        for (var i = 0; i < _syllabusEntries.length; i++)
          if (validations[i].isTouched && validations[i].isValid)
            _syllabusEntries[i],
      ];

      if (hasInvalidEntry || validEntries.isEmpty) {
        setState(() => _showValidation = true);
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10nGen.fillAllFieldsCorrectly)));
        return;
      }

      final topicRepo = ref.read(topicRepositoryProvider);
      var totalTopics = 0;
      for (final entry in validEntries) {
        await topicRepo.init();
        final topicsResult = await topicRepo.getBySubject(
          entry.selectedSubjectId!,
        );
        if (topicsResult.isFailure) {
          // A failed read is not an empty subject: never tell the student to
          // create topics that may already exist (#2130).
          _logger.w(
            'Failed to load topics for ${entry.selectedSubjectId}',
            topicsResult.error,
          );
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10nGen.failedToLoadTopics),
              action: SnackBarAction(
                label: l10nGen.retry,
                onPressed: () => _generatePlan(),
              ),
            ),
          );
          return;
        }
        final topics = topicsResult.data!;
        if (topics.isEmpty) {
          final subjectName =
              entry.selectedSubjectTitle ?? entry.selectedSubjectId!;
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10nGen.subjectNoTopics(subjectName))),
            );
          }
          return;
        }
        totalTopics += topics.length;
      }

      final syllabusGoals = validEntries
          .map(
            (e) => SyllabusGoal(
              subjectId: e.selectedSubjectId!,
              subjectTitle:
                  e.selectedSubjectTitle ?? e.subjectController.text.trim(),
              targetDays: int.parse(e.daysController.text),
              targetHoursPerDay: int.parse(e.hoursController.text),
            ),
          )
          .toList();

      // Duplicate subjects must be rejected — same rule as add-subject path.
      final subjectIds = syllabusGoals.map((g) => g.subjectId).toSet();
      if (subjectIds.length != syllabusGoals.length) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10nGen.subjectAlreadyInPlan)));
        return;
      }

      // Duration must be the longest goal's target — averaging silently
      // truncates long subjects (matches PlannerService.addSubjectToPlan).
      // Hours are summed (not clamped) so the multi-create path and the
      // add-subject path produce identical plan dimensions for identical inputs.
      final dims = PlannerService.computeSyllabusDimensions(syllabusGoals);
      final overallHours = dims.hours;

      if (overallHours > 24) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10nGen.planHoursExceedsDailyCap(overallHours, 24)),
          ),
        );
        // Match the single-subject path (:195-207) and adjustPace /
        // updateSyllabusGoalHours, which all reject >24h: generating here
        // would persist a daily target the rest of the planner refuses.
        return;
      }
      if (!await _confirmWorkloadFeasibility(
        totalTopics: totalTopics,
        targetDays: dims.days.clamp(1, 365),
        hoursPerDay: overallHours,
        l10n: l10nGen,
      )) {
        return;
      }

      await plannerNotifier.generatePlanFromSyllabus(
        syllabusGoals: syllabusGoals,
        daysValue: dims.days.clamp(1, 365),
        hoursValue: overallHours,
        name: _planNameController.text.trim(),
        l10n: l10nGen,
      );
      return;
    }

    final subjects =
        ref.read(subjectListProvider).valueOrNull ?? const <Subject>[];
    final effectiveSubjectId = _effectiveSubjectId(subjects);
    final selectedSubject = effectiveSubjectId != null
        ? subjects.where((s) => s.id == effectiveSubjectId).firstOrNull
        : null;
    final daysValue = int.tryParse(_daysController.text);
    final hoursValue = int.tryParse(_hoursController.text);

    if (selectedSubject == null ||
        daysValue == null ||
        hoursValue == null ||
        daysValue <= 0 ||
        daysValue > PlanGenerationConfig.maxPlanDurationDays ||
        hoursValue <= 0 ||
        hoursValue > 24) {
      // The fields say themselves what is wrong with them. Without a subject
      // there are no fields to say it.
      setState(() => _showValidation = true);
      if (subjects.isEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10nGen.addSubjectFirst)));
      }
      return;
    }

    final topicRepo = ref.read(topicRepositoryProvider);
    await topicRepo.init();
    final topicsResult = await topicRepo.getBySubject(selectedSubject.id);
    if (topicsResult.isFailure) {
      // A failed read is not an empty subject: never offer "Add Topic" for a
      // subject whose topics merely could not be read (#2130).
      _logger.w(
        'Failed to load topics for ${selectedSubject.id}',
        topicsResult.error,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10nGen.failedToLoadTopics),
          action: SnackBarAction(
            label: l10nGen.retry,
            onPressed: () => _generatePlan(),
          ),
        ),
      );
      return;
    }
    final hasTopics = topicsResult.data!.isNotEmpty;
    if (!hasTopics) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10nGen.errorWithMessage(
              l10nGen.subjectNoTopics(selectedSubject.name),
            ),
          ),
          duration: const Duration(seconds: 6),
          action: SnackBarAction(
            label: l10nGen.addTopic,
            onPressed: () {
              Navigator.pushNamed(
                context,
                AppRoutes.subjectDetail,
                arguments: selectedSubject,
              );
            },
          ),
        ),
      );
      return;
    }

    if (!await _confirmWorkloadFeasibility(
      totalTopics: topicsResult.data!.length,
      targetDays: daysValue,
      hoursPerDay: hoursValue,
      l10n: l10nGen,
    )) {
      return;
    }

    await plannerNotifier.generatePlan(
      course: selectedSubject.name,
      subjectId: selectedSubject.id,
      daysValue: daysValue,
      hoursValue: hoursValue,
      name: _planNameController.text.trim(),
      l10n: l10nGen,
    );
  }

  /// The Create Plan form (text controllers, picked subject, syllabus
  /// entries) lives in this State; without keep-alive the offscreen
  /// TabBarView page is disposed and switching tabs silently wipes it.
  @override
  bool get wantKeepAlive => true;

  /// Shows a feasibility warning when the requested days/hours are far from
  /// what the resolved syllabus actually needs. Returns true when the student
  /// chose to generate anyway (or the estimate is balanced / not applicable).
  Future<bool> _confirmWorkloadFeasibility({
    required int totalTopics,
    required int targetDays,
    required int hoursPerDay,
    required AppLocalizations l10n,
  }) async {
    // This runs after topic-read awaits: the tab may have been disposed
    // meanwhile, and `ref` must not be used after disposal.
    if (!mounted) return false;
    if (totalTopics <= 0 || targetDays <= 0 || hoursPerDay <= 0) return true;
    final resolver = ref.read(plannerServiceProvider).syllabusResolver;
    final assessment = resolver.assessWorkload(
      totalTopics: totalTopics,
      targetDays: targetDays,
      hoursPerDay: hoursPerDay,
    );
    if (assessment == null || !assessment.needsAdjustment) return true;
    if (!mounted) return false;

    final percent = (assessment.ratio * 100).round();
    final message = assessment.isTooAmbitious
        ? l10n.planFeasibilityTooAmbitious(
            percent,
            assessment.suggestedDays,
            assessment.suggestedHoursPerDay,
          )
        : l10n.planFeasibilityTooLight(
            percent,
            assessment.suggestedDays,
            assessment.suggestedHoursPerDay,
          );

    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.planFeasibilityTitle),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.letMeAdjust),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.generateAnyway),
          ),
        ],
      ),
    );
    return proceed == true;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(plannerProvider);

    if (state.isGenerating && state.plan == null) {
      return const LoadingScreen();
    }

    final padding = ResponsiveUtils.centeredPadding(
      context,
      ResponsiveUtils.screenPadding(context),
      ResponsiveUtils.formMaxWidth,
    );
    if (state.plan == null && !ResponsiveUtils.breakpointOf(context).isXs) {
      // The form starts under its tabs at any window height (#4272).
      return Align(
        alignment: Alignment.topCenter,
        child: SingleChildScrollView(
          padding: padding,
          child: _buildPlanHeader(context, state, l10n),
        ),
      );
    }
    return FocusTraversalGroup(
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: padding,
            sliver: SliverToBoxAdapter(
              child: _buildPlanHeader(context, state, l10n),
            ),
          ),
          SliverPadding(
            padding: padding.copyWith(top: 0),
            sliver: DailyPlansSection(
              onStartTutoring: _openTutorMode,
              onScheduleLesson: _openLessonBooking,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlanHeader(
    BuildContext context,
    PlannerState state,
    AppLocalizations l10n,
  ) {
    final subjectsAsync = ref.watch(subjectListProvider);
    final subjects = subjectsAsync.valueOrNull ?? const <Subject>[];
    final effectiveSubjectId = _effectiveSubjectId(subjects);
    final subjectDropdown = safeDropdown<String>(
      items: subjects.map(
        (s) => DropdownMenuItem(
          value: s.id,
          child: Text(s.name, overflow: TextOverflow.ellipsis),
        ),
      ),
      current: effectiveSubjectId,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (state.isGenerating)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: LinearProgressIndicator(
              minHeight: AppTheme.regularProgressHeight,
              borderRadius: AppTheme.progressRadius,
            ),
          ),
        if (state.pendingActions.isNotEmpty ||
            state.actionsNeedingReview.isNotEmpty) ...[
          const PendingActionsSection(),
          SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        ],
        if (state.adherenceDeviation != null &&
            state.adherenceDeviation!.requiresRegeneration) ...[
          const AdherenceBanner(),
          SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        ],
        if (state.plan != null) ...[
          _PlanProgressSection(),
          SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        ],
        if (state.scheduledLessons.isNotEmpty) ...[
          const ScheduledLessonsSection(),
          SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        ],
        if (state.missedLessons.isNotEmpty) ...[
          const MissedLessonsSection(),
          SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        ],
        // Already large: scaling it further than 1.5x only wraps it (#234).
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.5,
          child: Text(
            l10n.createStudyPlan,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SizedBox(
            width: 420,
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              style: ButtonStyle(
                minimumSize: WidgetStatePropertyAll(
                  Size(
                    0,
                    MediaQuery.textScalerOf(context).scale(30).clamp(48, 96),
                  ),
                ),
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                ),
              ),
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(l10n.oneSubjectPlan, textAlign: TextAlign.center),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(
                    l10n.severalSubjectsPlan,
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
              direction:
                  ResponsiveUtils.breakpointOf(context).isXs ||
                      MediaQuery.textScalerOf(context).scale(14) > 21
                  ? Axis.vertical
                  : Axis.horizontal,
              selected: {_useMultiSyllabus},
              onSelectionChanged: (selection) => setState(() {
                _useMultiSyllabus = selection.single;
                _showValidation = false;
              }),
            ),
          ),
        ),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        if (_useMultiSyllabus)
          MultiSyllabusInput(
            entries: _syllabusEntries,
            allSubjects: subjects,
            showValidation: _showValidation,
            onAddEntry: () =>
                setState(() => _syllabusEntries.add(SyllableEntry())),
            onRemoveEntry: (index) {
              setState(() {
                _syllabusEntries[index].dispose();
                _syllabusEntries.removeAt(index);
              });
            },
            onSubjectChanged: (index, subjectId) {
              setState(() {
                _syllabusEntries[index].selectedSubjectId = subjectId;
                _syllabusEntries[index].selectedSubjectTitle = subjects
                    .where((s) => s.id == subjectId)
                    .firstOrNull
                    ?.name;
                _syllabusEntries[index].subjectController.text =
                    _syllabusEntries[index].selectedSubjectTitle ?? '';
              });
            },
          )
        else if (subjectsAsync.hasError && !subjectsAsync.hasValue)
          ErrorRetryWidget(
            title: l10n.failedToLoadSubjects,
            onRetry: () => ref.invalidate(subjectListProvider),
          )
        else if (!subjectsAsync.hasValue)
          _buildSubjectsLoading(context, l10n)
        else if (subjects.isEmpty)
          Card(
            margin: const EdgeInsets.only(bottom: 16),
            child: Padding(
              padding: ResponsiveUtils.cardPadding(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.noSubjectsYet,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    l10n.addSubjectFirst,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.add),
                    label: Text(l10n.createSubject),
                    onPressed: () => Navigator.pushNamed(
                      context,
                      AppRoutes.subjectSelection,
                    ),
                  ),
                ],
              ),
            ),
          )
        else ...[
          DropdownButtonFormField<String>(
            isDense: true,
            style: Theme.of(context).textTheme.bodyLarge,
            initialValue: subjectDropdown.value,
            decoration: InputDecoration(
              labelText: l10n.courseSubject,
              errorText: _showValidation && effectiveSubjectId == null
                  ? l10n.requiredField
                  : null,
            ),
            hint: Text(l10n.courseHint),
            isExpanded: true,
            items: subjectDropdown.items,
            onChanged: (v) => setState(() => _selectedSubjectId = v),
          ),
          SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < ResponsiveUtils.xsMax;
              Widget numberField(
                TextEditingController controller, {
                required bool days,
              }) {
                final number = int.tryParse(controller.text);
                final daysOverLimit =
                    days &&
                    number != null &&
                    number > PlanGenerationConfig.maxPlanDurationDays;
                final invalid =
                    number == null ||
                    number < 1 ||
                    daysOverLimit ||
                    (!days && number > 24);
                return TextField(
                  controller: controller,
                  keyboardType: TextInputType.number,
                  onChanged: (_) {
                    if (_showValidation) setState(() {});
                  },
                  decoration: InputDecoration(
                    labelText: days ? l10n.days : l10n.hoursPerDay,
                    helperText: days ? l10n.daysHelper : l10n.hoursHelper,
                    helperMaxLines: 4,
                    errorMaxLines: 4,
                    errorText: _showValidation && invalid
                        ? (days
                              ? (daysOverLimit
                                    ? l10n.maxDays(
                                        PlanGenerationConfig
                                            .maxPlanDurationDays,
                                      )
                                    : l10n.positiveDays)
                              : l10n.validHours)
                        : null,
                  ),
                );
              }

              final fields = [
                numberField(_daysController, days: true),
                numberField(_hoursController, days: false),
              ];
              if (narrow) {
                return Column(
                  spacing: ResponsiveUtils.verticalSpacing(context),
                  children: fields,
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: ResponsiveUtils.horizontalSpacing(context),
                children: [for (final field in fields) Expanded(child: field)],
              );
            },
          ),
        ],
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        TextField(
          controller: _planNameController,
          decoration: InputDecoration(
            labelText: l10n.planName,
            hintText: l10n.newStudyPlan,
          ),
        ),
        SizedBox(
          height: hasRoomBehind(context)
              ? 20
              : ResponsiveUtils.verticalSpacing(context),
        ),
        SizedBox(
          width: ResponsiveUtils.breakpointOf(context).isXs
              ? double.infinity
              : N77Style.maybeOf(context) == null
              ? null
              : N77Key.width,
          child: FilledButton.icon(
            onPressed: state.isGenerating || _isSubmittingPlan
                ? null
                : _generatePlan,
            icon: state.isGenerating || _isSubmittingPlan
                ? ResponsiveUtils.loaderInTouchTarget(size: AppIconSize.inline)
                : const Icon(Icons.auto_awesome),
            label: Text(
              state.isGenerating || _isSubmittingPlan
                  ? l10n.generating
                  : l10n.generatePlan,
            ),
          ),
        ),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        if (state.error != null)
          Container(
            padding: ResponsiveUtils.cardPadding(context),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.errorContainer,
              borderRadius: AppRadius.circularSm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  // Only an error from before the screen opened stands here;
                  // a new one is told by the message at the foot.
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      switch (state.error) {
                        'failedToLoadPlan' ||
                        'failedToLoadRoadmaps' ||
                        'failedToLoadPendingActions' ||
                        'failedToCheckAdherence' => l10n.plannerLoadFailed,
                        'failedToSwitchPlan' => l10n.planSwitchFailed,
                        _ => state.error!,
                      },
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ),
                if (state.error == 'failedToLoadPlan' ||
                    state.error == 'failedToLoadRoadmaps' ||
                    state.error == 'failedToLoadPendingActions')
                  TextButton(
                    onPressed: () {
                      final notifier = ref.read(plannerProvider.notifier);
                      if (state.error == 'failedToLoadPendingActions') {
                        unawaited(notifier.loadPendingActions());
                      } else if (state.error == 'failedToLoadRoadmaps') {
                        unawaited(notifier.loadRoadmaps());
                      } else {
                        unawaited(notifier.loadExistingPlan());
                      }
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(
                        context,
                      ).colorScheme.onErrorContainer,
                    ),
                    child: Text(l10n.retry),
                  ),
                // The banner outlives its source (an error set while this tab
                // was unmounted is never consumed by the screen listener), so
                // it must be dismissable (#3675).
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(
                      context,
                    ).colorScheme.onErrorContainer,
                  ),
                  onPressed: () =>
                      ref.read(plannerProvider.notifier).clearError(),
                  icon: const Icon(Icons.close, size: AppIconSize.small),
                  label: Text(l10n.dismiss),
                ),
              ],
            ),
          ),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        AvailabilityEditorCard(
          studentId:
              widget.fixedStudentId ??
              ref.read(plannerServiceProvider).studentId,
        ),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
        if (state.plan != null) ...[
          if (state.plan!.syllabusGoals.isNotEmpty)
            SubjectProgressTabs(fixedStudentId: widget.fixedStudentId)
          else ...[
            PlanSummaryCard(
              summary: state.plan!.summary,
              syllabusGoals: state.plan!.syllabusGoals,
              advisorAnalysis: PlanSummaryCard.analysisFromPlan(state.plan),
            ),
            SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
          ],
          const PaceAdjustmentCard(),
          SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        ],
      ],
    );
  }

  void _openTutorMode(
    String topicId,
    String topicTitle,
    String subjectId, {
    int durationMinutes = 45,
    String? scheduledSessionId,
  }) {
    if (topicId.isEmpty || !mounted) return;
    Navigator.pushNamed(
      context,
      AppRoutes.tutor,
      arguments: TutorArgs(
        topicId: topicId,
        topicTitle: topicTitle,
        subjectId: subjectId,
        durationMinutes: durationMinutes,
        scheduledSessionId: scheduledSessionId,
      ),
    );
  }

  Future<void> _openLessonBooking(
    String topicId,
    String topicTitle,
    String subjectId,
  ) async {
    if (!mounted) return;
    final l10nCtx = AppLocalizations.of(context)!;
    final plannerService = ref.read(plannerServiceProvider);
    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => LessonBookingSheet(
        topicId: topicId,
        topicTitle: topicTitle,
        subjectId: subjectId,
        plannerService: plannerService,
        onSchedule: (scheduledTime, durationMinutes) async {
          return ref
              .read(plannerProvider.notifier)
              .scheduleLesson(
                topicId: topicId,
                topicTitle: topicTitle,
                subjectId: subjectId,
                scheduledTime: scheduledTime,
                l10n: l10nCtx,
                durationMinutes: durationMinutes,
              );
        },
      ),
    );
  }
}

class _PlanProgressSection extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final progressAsync = ref.watch(planProgressProvider);
    return progressAsync.when(
      data: (data) {
        if (data.totalPlanDays == 0) {
          return Card(
            child: Padding(
              padding: ResponsiveUtils.cardPadding(context),
              child: Row(
                children: [
                  Icon(
                    Icons.bar_chart,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    size: AppIconSize.inline,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.noDataUploaded,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        return ProgressOverlayWidget(data: data);
      },
      loading: () =>
          const Padding(padding: EdgeInsets.all(16), child: LoadingIndicator()),
      error: (err, _) => Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: ErrorRetryWidget(
          title: l10n.plannerLoadFailed,
          onRetry: () => ref.invalidate(planProgressProvider),
        ),
      ),
    );
  }
}
