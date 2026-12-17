import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/widgets/loading_screen.dart';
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

class _StudyPlanTabState extends ConsumerState<StudyPlanTab> {
  static final Logger _logger = const Logger('StudyPlanTab');
  String? _selectedSubjectId;
  final TextEditingController _daysController = TextEditingController();
  final TextEditingController _hoursController = TextEditingController();
  final TextEditingController _planNameController = TextEditingController();
  final List<SyllableEntry> _syllabusEntries = [];
  bool _useMultiSyllabus = false;
  List<Subject> _allSubjects = [];
  bool _subjectsLoadFailed = false;
  bool _showValidation = false;

  @override
  void initState() {
    super.initState();
    _loadSubjects();
  }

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

  Future<void> _loadSubjects() async {
    try {
      final repo = ref.read(subjectRepositoryProvider);
      await repo.init();
      final result = await repo.getAll();
      if (result.isFailure) {
        _logger.w('Failed to load subjects', result.error);
        if (mounted) setState(() => _subjectsLoadFailed = true);
        return;
      }
      if (mounted) {
        setState(() {
          _allSubjects = result.data ?? [];
          _subjectsLoadFailed = false;
          if (_allSubjects.isNotEmpty && _selectedSubjectId == null) {
            _selectedSubjectId = _allSubjects.first.id;
          }
        });
      }
    } catch (e) {
      _logger.w('Failed to load subjects', e);
      if (mounted) {
        setState(() => _subjectsLoadFailed = true);
      }
    }
  }

  Future<void> _generatePlan() async {
    final l10nGen = AppLocalizations.of(context)!;

    if (_useMultiSyllabus) {
      final validEntries = _syllabusEntries
          .where(
            (e) =>
                e.selectedSubjectId != null &&
                e.selectedSubjectId!.isNotEmpty &&
                int.tryParse(e.daysController.text) != null &&
                int.tryParse(e.hoursController.text) != null &&
                int.parse(e.daysController.text) > 0 &&
                int.parse(e.hoursController.text) > 0,
          )
          .toList();

      if (validEntries.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10nGen.fillAllFieldsCorrectly)));
        return;
      }

      var totalTopics = 0;
      for (final entry in validEntries) {
        final topicRepo = ref.read(topicRepositoryProvider);
        await topicRepo.init();
        final topicsResult = await topicRepo.getBySubject(
          entry.selectedSubjectId!,
        );
        final topics = topicsResult.data ?? [];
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
      } else if (!await _confirmWorkloadFeasibility(
        totalTopics: totalTopics,
        targetDays: dims.days.clamp(1, 365),
        hoursPerDay: overallHours,
        l10n: l10nGen,
      )) {
        return;
      }

      await ref
          .read(plannerProvider.notifier)
          .generatePlanFromSyllabus(
            syllabusGoals: syllabusGoals,
            daysValue: dims.days.clamp(1, 365),
            hoursValue: overallHours,
            name: _planNameController.text.trim(),
            l10n: l10nGen,
          );
      return;
    }

    final selectedSubject = _selectedSubjectId != null
        ? _allSubjects.where((s) => s.id == _selectedSubjectId).firstOrNull
        : null;
    final daysValue = int.tryParse(_daysController.text);
    final hoursValue = int.tryParse(_hoursController.text);

    if (selectedSubject == null ||
        daysValue == null ||
        hoursValue == null ||
        daysValue <= 0 ||
        hoursValue <= 0 ||
        hoursValue > 24) {
      setState(() => _showValidation = true);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10nGen.fillAllFieldsCorrectly)));
      return;
    }

    final topicRepo = ref.read(topicRepositoryProvider);
    await topicRepo.init();
    final topicsResult = await topicRepo.getBySubject(selectedSubject.id);
    final hasTopics = (topicsResult.data ?? []).isNotEmpty;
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
      totalTopics: (topicsResult.data ?? []).length,
      targetDays: daysValue,
      hoursPerDay: hoursValue,
      l10n: l10nGen,
    )) {
      return;
    }

    await ref
        .read(plannerProvider.notifier)
        .generatePlan(
          course: selectedSubject.name,
          daysValue: daysValue,
          hoursValue: hoursValue,
          name: _planNameController.text.trim(),
          l10n: l10nGen,
        );
  }

  /// Shows a feasibility warning when the requested days/hours are far from
  /// what the resolved syllabus actually needs. Returns true when the student
  /// chose to generate anyway (or the estimate is balanced / not applicable).
  Future<bool> _confirmWorkloadFeasibility({
    required int totalTopics,
    required int targetDays,
    required int hoursPerDay,
    required AppLocalizations l10n,
  }) async {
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
      return Center(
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
        if (state.pendingActions.isNotEmpty) ...[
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
        if (_subjectsLoadFailed)
          ErrorRetryWidget(
            title: l10n.failedToLoadSubjects,
            onRetry: _loadSubjects,
          ),
        Text(
          l10n.createStudyPlan,
          style: Theme.of(context).textTheme.titleLarge,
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
              onSelectionChanged: (selection) =>
                  setState(() => _useMultiSyllabus = selection.single),
            ),
          ),
        ),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        if (_useMultiSyllabus)
          MultiSyllabusInput(
            entries: _syllabusEntries,
            allSubjects: _allSubjects,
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
                _syllabusEntries[index].selectedSubjectTitle = _allSubjects
                    .where((s) => s.id == subjectId)
                    .firstOrNull
                    ?.name;
                _syllabusEntries[index].subjectController.text =
                    _syllabusEntries[index].selectedSubjectTitle ?? '';
              });
            },
          )
        else ...[
          if (_allSubjects.isEmpty)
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
              initialValue: _selectedSubjectId,
              decoration: InputDecoration(labelText: l10n.courseSubject),
              hint: Text(l10n.courseHint),
              isExpanded: true,
              items: _allSubjects
                  .map(
                    (s) => DropdownMenuItem(
                      value: s.id,
                      child: Text(s.name, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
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
                  final invalid =
                      number == null || number < 1 || (!days && number > 24);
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
                          ? (days ? l10n.positiveDays : l10n.validHours)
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
                  children: [
                    for (final field in fields) Expanded(child: field),
                  ],
                );
              },
            ),
          ],
        ],
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        TextField(
          controller: _planNameController,
          decoration: InputDecoration(
            labelText: l10n.planName,
            hintText: l10n.newStudyPlan,
          ),
        ),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        SizedBox(
          width: ResponsiveUtils.breakpointOf(context).isXs
              ? double.infinity
              : null,
          child: FilledButton.icon(
            onPressed: state.isGenerating ? null : _generatePlan,
            icon: state.isGenerating
                ? ResponsiveUtils.loaderInTouchTarget(size: AppIconSize.inline)
                : const Icon(Icons.auto_awesome),
            label: Text(
              state.isGenerating ? l10n.generating : l10n.generatePlan,
            ),
          ),
        ),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        if (state.error != null)
          Container(
            padding: ResponsiveUtils.cardPadding(context),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Text(switch (state.error) {
              'failedToLoadPlan' ||
              'failedToLoadRoadmaps' => l10n.plannerLoadFailed,
              _ => state.error!,
            }, style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
          ),
        SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
        AvailabilityEditorCard(
          studentId:
              widget.fixedStudentId ?? ref.read(plannerServiceProvider).studentId,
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
          await ref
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
