// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/r99/r99_press.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/widgets/status_badge.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/handlers.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show
        ShellTab,
        ShellTabRequest,
        shellTabRequestProvider,
        shellTabReselectedProvider;
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/study_streak.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/providers/study_progress_provider.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_revision_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show questionRepositoryProvider, sourceRepositoryProvider;
import 'package:studyking/features/practice/services/exam_session_service.dart';
import 'package:studyking/features/practice/services/mistake_review_service.dart';
import 'package:studyking/features/practice/services/practice_data_service.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/practice/presentation/widgets/mistake_review_widget.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_empty_state.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_mode_grid.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_mode_sheet.dart';
import 'package:studyking/features/practice/presentation/widgets/source_practice_sheet.dart';
import 'package:studyking/features/practice/presentation/widgets/spaced_repetition_sheet.dart';
import 'package:studyking/features/practice/presentation/widgets/subject_practice_card.dart';
import 'package:studyking/features/practice/presentation/widgets/subject_selection_sheet.dart';
import 'package:studyking/features/practice/presentation/widgets/topic_selection_sheet.dart';
import 'package:studyking/features/practice/presentation/widgets/weak_areas_sheet.dart';
import 'package:studyking/features/practice/data/models/practice_models.dart';
import 'package:studyking/features/planner/providers/plan_repository_provider.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/services/prerequisite_check_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/widgets/widgets.dart';

/// Consecutive days with practice activity ending on [now]'s
/// calendar day under the canonical study-streak anchor
/// (today-or-yesterday grace, see [currentStreakDays]).
///
/// A day counts as activity when it holds a qualifying study
/// [Session] ([sessionQualifiesForStudyStreak]) or a [MasteryState]
/// with a real attempt ([MasteryState.totalAttempts] > 0). A
/// never-attempted mastery row must not count: `MasteryState.initial`
/// used to stamp `lastAttempt: now`, so merely viewing or planning a
/// topic counted today as practiced and the streak broke the next
/// day (#2450). Day stepping, the anchor and the qualification rules
/// live in `study_streak.dart` - do not copy them back here.
int computePracticeStreak({
  required DateTime now,
  required List<Session> sessions,
  required List<MasteryState> allMastery,
  Set<DateTime> restDays = const {},
}) {
  final qualifyingDays = qualifyingStudyDays(sessions);
  for (final mastery in allMastery) {
    if (mastery.totalAttempts > 0) {
      qualifyingDays.add(mastery.lastAttempt.dateOnly);
    }
  }
  return currentStreakLength(qualifyingDays, now, restDays: restDays);
}

class PracticeScreen extends ConsumerStatefulWidget {
  const PracticeScreen({super.key, this.prerequisiteCheckService});

  /// Optional injection point for widget tests; the app uses the real
  /// Hive-backed service when this is null.
  final PrerequisiteCheckService? prerequisiteCheckService;

  @override
  ConsumerState<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends ConsumerState<PracticeScreen>
    with AutomaticKeepAliveClientMixin {
  static final Logger _logger = const Logger('PracticeScreen');
  late final PracticeDataService _dataService;
  late final SpacedRepetitionService _srService;
  late final MistakeReviewService _mistakeReviewService;
  late final QuestionRepository _questionRepo;
  late final StudentIdService _studentIdService;
  late final SessionRepository _sessionRepo;
  late final StudyProgressTracker _progressTracker;
  late final PrerequisiteCheckService _prereqCheck;
  List<Subject> _subjects = [];
  bool _isLoading = true;
  String? _loadError;
  Map<String, int> _dueCounts = {};
  bool _isLoadingDueCounts = false;
  bool _dueCountsLoadFailed = false;
  int _totalQuestionCount = 0;
  int _customQuestionCount = 0;
  int _questionsToday = 0;
  bool _questionCountLoadFailed = false;
  bool _isLoadingActivity = true;
  bool _activityLoadFailed = false;
  int _weeklyAccuracy = 0;
  int _weeklyActivity = 0;
  int _practiceStreak = 0;
  int _weakTopicCount = 0;
  int _mediumTopicCount = 0;
  int _strongTopicCount = 0;
  List<Session> _recentSessions = [];
  /// One in-flight launch at a time (#1952): a double tap while a launcher
  /// is still awaiting its data must not stack a second session route.
  bool _isStarting = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _srService = ref.read(spacedRepetitionServiceProvider);
    _mistakeReviewService = ref.read(mistakeReviewServiceProvider);
    _questionRepo = ref.read(questionRepositoryProvider);
    _studentIdService = ref.read(studentIdServiceProvider);
    _sessionRepo = ref.read(sessionRepositoryProvider);
    _progressTracker = ref.read(studyProgressTrackerProvider);
    _prereqCheck = widget.prerequisiteCheckService ?? PrerequisiteCheckService();
    _dataService = PracticeDataService(
      srService: _srService,
      questionRepo: _questionRepo,
      subjectRepo: ref.read(subjectRepositoryProvider),
      studentIdService: _studentIdService,
    );
    _loadSubjects();
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _loadSubjects() async {
    try {
      final result = await _dataService.fetchSubjects();
      if (!mounted) return;
      if (result.isFailure) {
        setState(() {
          _isLoading = false;
          _loadError = AppLocalizations.of(context)!.somethingWentWrong;
        });
        return;
      }
      setState(() {
        _subjects = result.data ?? [];
        _isLoading = false;
        _loadError = null;
      });
      _loadDueCounts();
      _loadQuestionCount();
      _loadActivity();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = AppLocalizations.of(context)!.somethingWentWrong;
      });
      AppErrorHandler.handleError(
        context,
        e,
        'Subjects Load',
        retry: true,
        retryCallback: _retryLoadSubjects,
      );
    }
  }

  Future<void> _retryLoadSubjects() => _loadSubjects();

  Future<void> _loadDueCounts() async {
    // #2104: callers invoke this after awaiting a pushed route
    // (_onSessionResult, _navigateToExam); the screen may already be
    // disposed, and the first setState below has no mounted check.
    if (!mounted) return;
    if (_subjects.isEmpty) return;
    setState(() => _isLoadingDueCounts = true);
    try {
      final dueCountsResult = await _dataService.loadDueCounts(_subjects);
      if (!mounted) return;
      if (dueCountsResult.isFailure) {
        // Keep the last known counts (#1350): a failed read is not "no due
        // questions", the retry banner already offers a retry.
        _logger.w('Failed to load due counts', dueCountsResult.error);
        setState(() {
          _isLoadingDueCounts = false;
          _dueCountsLoadFailed = true;
        });
        return;
      }
      setState(() {
        _dueCounts = dueCountsResult.data ?? {};
        _isLoadingDueCounts = false;
        // #1809: a successful reload must clear a stale failure flag.
        _dueCountsLoadFailed = false;
      });
    } catch (e) {
      _logger.w('Failed to load due counts', e);
      if (mounted) {
        setState(() {
          _isLoadingDueCounts = false;
          _dueCountsLoadFailed = true;
        });
      }
    }
  }

  Future<void> _loadQuestionCount() async {
    try {
      final allQuestionsResult = await _dataService.fetchAllQuestions();
      if (allQuestionsResult.isFailure) {
        // A failed read is not an empty bank (#1350): keep the last known
        // counts and let the existing retry banner offer a retry.
        _logger.w('Failed to load question count', allQuestionsResult.error);
        if (mounted) setState(() => _questionCountLoadFailed = true);
        return;
      }
      final allQuestions = allQuestionsResult.data ?? const <Question>[];
      final studentId = _studentIdService.getStudentId().data ?? '';
      final now = DateTime.now();
      final today = now.dateOnly;

      var attemptLoadFailed = false;
      final attemptRepo = ref.read(attemptRepositoryProvider);
      try {
        final result = await attemptRepo.getByStudent(studentId);
        if (result.isFailure) {
          _logger.w('Failed to load attempts count', result.error);
          attemptLoadFailed = true;
        } else {
          final allAttempts = result.data ?? [];
          _questionsToday = allAttempts
              .where((a) => a.timestamp.isAfter(today))
              .length;
        }
      } catch (e) {
        _logger.w('Failed to load attempts count', e);
        attemptLoadFailed = true;
      }

      if (!mounted) return;
      setState(() {
        _totalQuestionCount = allQuestions.length;
        _customQuestionCount = allQuestions
            .where((q) => q.model == null)
            .length;
        // #1809: a successful reload must clear a stale failure flag.
        _questionCountLoadFailed = attemptLoadFailed;
      });
    } catch (e) {
      _logger.w('Failed to load question count', e);
      if (mounted) setState(() => _questionCountLoadFailed = true);
    }
  }

  Future<void> _loadActivity() async {
    try {
      final student = _studentIdService.getStudentId();
      if (student.isFailure) throw StateError(student.error ?? 'No student');
      final studentId = student.data!;
      final statsResult = await _progressTracker.getOverallStats(studentId);
      if (statsResult.isFailure) {
        throw StateError(statsResult.error ?? 'Missing stats');
      }
      final stats = statsResult.data!;
      final weeklyAcc = stats['accuracy'] as int? ?? 0;
      final weeklyAct = stats['weeklyActivity'] as int? ?? 0;

      if (!mounted) return;
      final allMasteryResult = await ref
          .read(masteryGraphServiceProvider)
          .getAllTopicMastery(studentId);
      if (allMasteryResult.isFailure) {
        throw StateError(allMasteryResult.error ?? 'Missing allMastery');
      }
      final allMastery = allMasteryResult.data!;
      int weak = 0, medium = 0, strong = 0;
      for (final ms in allMastery) {
        switch (ms.masteryLevel) {
          case MasteryLevel.novice:
          case MasteryLevel.browsing:
          case MasteryLevel.developing:
            weak++;
          case MasteryLevel.proficient:
            medium++;
          case MasteryLevel.expert:
            strong++;
        }
      }

      final sessionsResult = await _sessionRepo.getByStudent(studentId);
      if (sessionsResult.isFailure) {
        throw StateError(sessionsResult.error ?? 'Missing sessions');
      }
      final sessions = sessionsResult.data!;
      // Planned rest days are neutral in the streak walk (#3958): the
      // plan is the only source that knows them. A failed read keeps
      // today's behaviour (no rest days) instead of zeroing the streak.
      var restDays = const <DateTime>{};
      final planRepo = ref.read(planRepositoryProvider);
      final initResult = await planRepo.init();
      if (initResult.isFailure) {
        _logger.w(
          'Failed to init plan repository for practice streak',
          initResult.error,
        );
      } else {
        final planResult = await planRepo.loadPlan(studentId);
        if (planResult.isFailure) {
          _logger.w(
            'Failed to load plan for practice streak',
            planResult.error,
          );
        } else {
          restDays = planResult.data?.restDays ?? const <DateTime>{};
        }
      }
      final now = DateTime.now();
      final streak = computePracticeStreak(
        now: now,
        sessions: sessions,
        allMastery: allMastery,
        restDays: restDays,
      );

      final recentSessions =
          sessions.where((s) => s.completed && s.endTime != null).toList()
            ..sort((a, b) => b.endTime!.compareTo(a.endTime!));
      final recent = recentSessions.take(3).toList();

      if (!mounted) return;
      setState(() {
        _isLoadingActivity = false;
        // #1809: a successful reload must clear a stale failure flag.
        _activityLoadFailed = false;
        _weeklyAccuracy = weeklyAcc;
        _weeklyActivity = weeklyAct;
        _practiceStreak = streak;
        _weakTopicCount = weak;
        _mediumTopicCount = medium;
        _strongTopicCount = strong;
        _recentSessions = recent;
      });
    } catch (e) {
      _logger.w('Failed to load activity stats', e);
      if (!mounted) return;
      setState(() {
        _isLoadingActivity = false;
        _activityLoadFailed = true;
      });
    }
  }

  Future<void> _startPractice(Subject subject) async {
    if (_isStarting) return;
    _isStarting = true;
    try {
      final canProceed = await _canLaunchForSubjects([subject.id]);
      if (!canProceed) return;
      if (!mounted) return;

      final allQuestionsResult = await _dataService.fetchAllQuestions();
      if (allQuestionsResult.isFailure) {
        _logger.w(
          'Failed to load questions for subject practice',
          allQuestionsResult.error,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.errorOccurred)),
        );
        return;
      }
      final allQuestions = allQuestionsResult.data ?? const <Question>[];
      final subjectQuestions = allQuestions
          .where((q) => q.subjectId == subject.id)
          .toList();
      if (subjectQuestions.isEmpty) {
        if (!mounted) return;
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.noQuestionsAvailable)));
        return;
      }

      final scorer = ref.read(readinessScorerProvider);
      final scoredResult = await scorer.scoreQuestions(subjectQuestions);
      if (scoredResult.isFailure) {
        _logger.w('Failed to score subject questions', scoredResult.error);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.errorOccurred)),
        );
        return;
      }
      final scored = scoredResult.data!;
      final orderedIds = scored.map((s) => s.question.id).toList();

      if (!mounted) return;
      final result =
          await Navigator.pushNamed(
                context,
                AppRoutes.practiceSession,
                arguments: PracticeSessionArgs(
                  subjectId: subject.id,
                  orderedQuestionIds: orderedIds,
                  questionCount: orderedIds.length,
                ),
              )
              as PracticeSessionResult?;
      _onSessionResult(result);
    } catch (e) {
      _logger.w('Failed to start subject practice', e);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.errorOccurred)),
      );
    } finally {
      _isStarting = false;
    }
  }

  /// Loads the topic ids of [subjectId].
  ///
  /// A read failure is returned as a failure - callers must report it and
  /// abort the launch. Only a successful empty list means "no topics".
  Future<Result<List<String>>> _getSubjectTopicIds(String subjectId) async {
    try {
      final repo = ref.read(topicRepositoryProvider);
      final initResult = await repo.init();
      if (initResult.isFailure) {
        _logger.w('Failed to initialize topics box', initResult.error);
        return Result.failure(
          initResult.error,
          errorKind: initResult.errorKind,
        );
      }
      final result = await repo.getBySubject(subjectId);
      if (result.isFailure) {
        _logger.w('Failed to get subject topic IDs', result.error);
        return Result.failure(result.error, errorKind: result.errorKind);
      }
      return Result.success((result.data ?? []).map((t) => t.id).toList());
    } catch (e) {
      _logger.w('Failed to get subject topic IDs', e);
      return Result.failure(e.toString(), errorKind: classifyResultError(e));
    }
  }

  /// Loads the topics of [subjectIds] and runs the prerequisite gate.
  ///
  /// Returns false when a topic read or prerequisite check fails (an error
  /// is shown) or the student cancels the gate dialog, so a failed read is
  /// never mistaken for "no topics, no prerequisites" (#3969).
  Future<bool> _canLaunchForSubjects(List<String> subjectIds) async {
    final topicIds = <String>[];
    for (final subjectId in subjectIds) {
      final result = await _getSubjectTopicIds(subjectId);
      if (result.isFailure) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppLocalizations.of(context)!.errorOccurred)),
          );
        }
        return false;
      }
      topicIds.addAll(result.data!);
    }
    return _checkPrerequisitesForTopicIds(topicIds);
  }

  Future<bool> _checkPrerequisitesForTopicIds(List<String> topicIds) async {
    if (topicIds.isEmpty) return true;
    final allUnmetTopics = <String, Topic>{};
    for (final topicId in topicIds) {
      final result = await _prereqCheck.checkPrerequisites(
        topicId: topicId,
        studentId: _studentIdService.getStudentId().data ?? '',
      );
      if (result.isFailure) {
        _logger.w('Failed to check prerequisites for $topicId', result.error);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppLocalizations.of(context)!.errorOccurred)),
          );
        }
        return false;
      }
      if (!result.data!.isReady &&
          result.data!.unmetPrerequisiteTopics.isNotEmpty) {
        for (final t in result.data!.unmetPrerequisiteTopics) {
          allUnmetTopics[t.id] = t;
        }
      }
    }
    if (allUnmetTopics.isEmpty) return true;
    if (!mounted) return false;
    // #1196: "Practice Prerequisites" must launch practice for the unmet
    // topics, not silently abort the launch. The dialog returns true for
    // that button and false for "Continue Anyway".
    var practicePrerequisitesRequested = false;
    final dialogResult = await PrerequisiteCheckService.showPrerequisiteDialog(
      context,
      unmetTopics: allUnmetTopics.values.toList(),
      onPracticePrerequisites: () => practicePrerequisitesRequested = true,
    );
    if (practicePrerequisitesRequested) {
      await _launchPracticeForTopics(allUnmetTopics.values.toList());
      return false;
    }
    return dialogResult != true;
  }

  /// Starts a practice session over [topics] (used by the prerequisite
  /// dialog's "Practice Prerequisites" action, #1196).
  Future<void> _launchPracticeForTopics(List<Topic> topics) async {
    final topicIds = topics.map((t) => t.id).toSet();
    final allQuestionsResult = await _dataService.fetchAllQuestions();
    if (allQuestionsResult.isFailure) {
      _logger.w(
        'Failed to load prerequisite questions',
        allQuestionsResult.error,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.errorOccurred)),
      );
      return;
    }
    final prerequisiteQuestions =
        (allQuestionsResult.data ?? const <Question>[])
            .where((q) => topicIds.contains(q.topicId))
            .toList();
    if (prerequisiteQuestions.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.noQuestionsAvailable),
        ),
      );
      return;
    }
    final scorer = ref.read(readinessScorerProvider);
    final scoredResult = await scorer.scoreQuestions(prerequisiteQuestions);
    if (scoredResult.isFailure) {
      _logger.w('Failed to score prerequisite questions', scoredResult.error);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.errorOccurred)),
      );
      return;
    }
    final scored = scoredResult.data!;
    final orderedIds = scored.map((s) => s.question.id).toList();
    if (!mounted) return;
    final result = await Navigator.pushNamed(
      context,
      AppRoutes.practiceSession,
      arguments: PracticeSessionArgs(
        subjectId: prerequisiteQuestions.first.subjectId,
        orderedQuestionIds: orderedIds,
        questionCount: orderedIds.length,
      ),
    ) as PracticeSessionResult?;
    _onSessionResult(result);
  }

  Future<void> _startTopicPractice(String topicId) async {
    if (_isStarting) return;
    _isStarting = true;
    try {
      final canProceed = await _checkPrerequisitesForTopicIds([topicId]);
      if (!canProceed) return;

      final allQuestionsResult = await _dataService.fetchAllQuestions();
      if (allQuestionsResult.isFailure) {
        _logger.w(
          'Failed to load questions for topic practice',
          allQuestionsResult.error,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.errorOccurred)),
        );
        return;
      }
      final allQuestions = allQuestionsResult.data ?? const <Question>[];
      final topicQuestions = allQuestions
          .where((q) => q.topicId == topicId)
          .toList();
      if (topicQuestions.isEmpty) {
        if (!mounted) return;
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.noQuestionsAvailable)));
        return;
      }
      final scorer = ref.read(readinessScorerProvider);
      final scoredResult = await scorer.scoreQuestions(topicQuestions);
      if (scoredResult.isFailure) {
        _logger.w('Failed to score topic questions', scoredResult.error);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.errorOccurred)),
        );
        return;
      }
      final scored = scoredResult.data!;
      final orderedIds = scored.map((s) => s.question.id).toList();
      if (!mounted) return;
      final tResult =
          await Navigator.pushNamed(
                context,
                AppRoutes.practiceSession,
                arguments: PracticeSessionArgs(
                  subjectId: topicQuestions.first.subjectId,
                  topicId: topicId,
                  orderedQuestionIds: orderedIds,
                  questionCount: orderedIds.length,
                ),
              )
              as PracticeSessionResult?;
      _onSessionResult(tResult);
    } catch (e) {
      _logger.w('Error starting practice session', e);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.failedToStartPractice),
        ),
      );
    } finally {
      _isStarting = false;
    }
  }

  Future<void> _launchWeakAreasForSubject(
    MasteryGraphService masteryService,
    Subject subject,
  ) async {
    if (_isStarting) return;
    _isStarting = true;
    final l10n = AppLocalizations.of(context)!;
    try {
      final studentId = _studentIdService.getStudentId().data ?? '';
      final allQuestionsResult = await _dataService.fetchAllQuestions();
      if (allQuestionsResult.isFailure) {
        _logger.w(
          'Failed to load questions for weak-areas practice',
          allQuestionsResult.error,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.errorOccurred)),
          );
        }
        return;
      }
      final allQuestions = allQuestionsResult.data ?? const <Question>[];
      final subjectQuestions = allQuestions
          .where((q) => q.subjectId == subject.id)
          .toList();
      final minAttempts = (subjectQuestions.length * 0.3).ceil().clamp(3, 50);

      final attemptRepo = ref.read(attemptRepositoryProvider);
      final attemptResult = await attemptRepo.getByStudent(studentId);
      if (attemptResult.isFailure) {
        _logger.w(
          'Failed to load attempts for weak-areas practice',
          attemptResult.error,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.errorOccurred)));
        return;
      }
      final allAttempts = attemptResult.data ?? [];
      final subjectAttempts = allAttempts
          .where((a) => a.subjectId == subject.id)
          .toList();
      if (subjectAttempts.length < minAttempts) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.insufficientAttemptsForWeakAreas(subject.name, minAttempts),
            ),
          ),
        );
        return;
      }

      final insufficientData = allAttempts.length < minAttempts * 3;
      final weakTopicsResult = await masteryService.getWeakTopics(studentId);
      if (weakTopicsResult.isFailure) {
        _logger.w(
          'Failed to load weak topics for weak-areas practice',
          weakTopicsResult.error,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.errorOccurred)));
        return;
      }
      if (weakTopicsResult.data == null || weakTopicsResult.data!.isEmpty) {
        if (!mounted) return;
        if (insufficientData) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                l10n.insufficientAttemptsForWeakAreas('', minAttempts),
              ),
            ),
          );
        } else {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(l10n.noWeakAreasFound)));
        }
        return;
      }
      final weakTopicIds = weakTopicsResult.data!.map((s) => s.topicId).toSet();
      if (allQuestions.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.noQuestionsAvailable)));
        return;
      }
      final weakQuestions = allQuestions
          .where(
            (q) =>
                weakTopicIds.contains(q.topicId) && q.subjectId == subject.id,
          )
          .toList();
      if (weakQuestions.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.noWeakAreasQuestions)));
        return;
      }

      final scorer = ref.read(readinessScorerProvider);
      final scoredResult = await scorer.scoreQuestions(weakQuestions);
      if (scoredResult.isFailure) {
        _logger.w('Failed to score weak-area questions', scoredResult.error);
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.errorOccurred)));
        return;
      }
      final scored = scoredResult.data!;
      final orderedQuestionIds = scored.map((s) => s.question.id).toList();

      if (!mounted) return;
      final result =
          await Navigator.pushNamed(
                context,
                AppRoutes.practiceSession,
                arguments: PracticeSessionArgs(
                  subjectId: subject.id,
                  topicId: scored.firstOrNull?.question.topicId,
                  questionCount: orderedQuestionIds.length,
                  orderedQuestionIds: orderedQuestionIds,
                ),
              )
              as PracticeSessionResult?;
      _onSessionResult(result);
    } catch (e) {
      _logger.w('Failed to start weak-areas practice', e);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.errorOccurred)));
      }
    } finally {
      _isStarting = false;
    }
  }

  void _onSessionResult(PracticeSessionResult? result) {
    // #2104: the session route may outlive this screen; never touch
    // state or kick a reload once disposed.
    if (!mounted) return;
    if (result != null) {
      _questionsToday += result.questionsAnswered;
    }
    _loadDueCounts();
    // This screen is kept alive, so accuracy / weekly activity / streak /
    // mastery chips / recent sessions (loaded by _loadActivity) would
    // otherwise stay stale until pull-to-refresh.
    unawaited(_loadActivity());
  }

  void _startSpacedRepetitionSession(Subject subject) async {
    if (_isStarting) return;
    _isStarting = true;
    try {
      final canProceed = await _canLaunchForSubjects([subject.id]);
      if (!canProceed) return;
      final result = await _srService.getPracticeQuestions(subject.id);
      if (result.isFailure) {
        _logger.w(
          'Failed to load spaced repetition questions for ${subject.id}',
          result.error,
        );
        if (!mounted) return;
        SpacedRepetitionSheet.showLoadError(
          context,
          onRetry: () => _startSpacedRepetitionSession(subject),
        );
        return;
      }
      if (result.data == null || result.data!.isEmpty) {
        if (!mounted) return;
        SpacedRepetitionSheet.showAllCaughtUp(context);
        return;
      }
      if (!mounted) return;
      final dueQuestions = result.data!;
      dueQuestions.sort(
        (a, b) => (a.nextReview ?? DateTime.now()).compareTo(
          b.nextReview ?? DateTime.now(),
        ),
      );
      final dueQuestionIds = dueQuestions.map((q) => q.id).toList();
      final srResult =
          await Navigator.pushNamed(
                context,
                AppRoutes.practiceSession,
                arguments: PracticeSessionArgs(
                  subjectId: subject.id,
                  questionCount: dueQuestions.length,
                  isSpacedRepetition: true,
                  orderedQuestionIds: dueQuestionIds,
                ),
              )
              as PracticeSessionResult?;
      _onSessionResult(srResult);
    } catch (e) {
      _logger.w('Failed to start spaced repetition session', e);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.errorOccurred)),
        );
      }
    } finally {
      _isStarting = false;
    }
  }

  /// Says so before a page opens that has nothing to show.
  bool _isMissingQuestions() {
    if (_subjects.isEmpty ||
        _totalQuestionCount != 0 ||
        _questionCountLoadFailed) {
      return false;
    }
    final l10n = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        // With a room behind it the page says the rest already.
        content: Text(
          hasRoomBehind(context)
              ? l10n.noQuestionsAvailable
              : l10n.noQuestionsPracticeHint,
        ),
        action: SnackBarAction(
          label: l10n.uploadMaterials,
          onPressed: () {
            if (mounted) Navigator.pushNamed(context, AppRoutes.upload);
          },
        ),
      ),
    );
    return true;
  }

  void _startExamMode() {
    if (_subjects.isEmpty || _isMissingQuestions()) return;
    if (_subjects.length == 1) {
      _navigateToExam(_subjects.first);
    } else {
      SubjectSelectionSheet.show(
        context,
        subjects: _subjects,
        onSubjectSelected: (subject) => _navigateToExam(subject),
      );
    }
  }

  Future<void> _startAtRiskPractice() async {
    if (_isStarting || _isMissingQuestions()) return;
    _isStarting = true;
    final l10n = AppLocalizations.of(context)!;
    try {
      final masteryService = ref.read(masteryGraphServiceProvider);
      await masteryService.init();
      final studentId = _studentIdService.getStudentId().data ?? '';
      if (_subjects.isNotEmpty) {
        final canProceed = await _canLaunchForSubjects(
          _subjects.map((s) => s.id).toList(),
        );
        if (!canProceed) return;
      }
      final atRiskResult = await masteryService.getAtRiskQuestions(studentId);
      if (atRiskResult.isFailure) {
        _logger.w(
          'Failed to load at-risk questions for at-risk practice',
          atRiskResult.error,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.errorOccurred)));
        return;
      }
      if (atRiskResult.data == null || atRiskResult.data!.isEmpty) {
        // Praise needs a reason: without an answer nothing is known yet.
        final states = await masteryService.getAllTopicMastery(studentId);
        final unknown = states.data?.isEmpty ?? false;
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              unknown ? l10n.noAnswersForWeakAreas : l10n.noWeakAreasFound,
            ),
          ),
        );
        return;
      }
      final atRiskQuestionIds = atRiskResult.data!
          .map((s) => s.questionId)
          .toSet();
      final allQuestionsResult = await _questionRepo.getAll();
      if (allQuestionsResult.isFailure) {
        // getAll() reports box errors as Result.failure (it does not
        // throw), so without this check a failed read would be
        // indistinguishable from "no weak-area questions" (#2788).
        _logger.w(
          'Failed to load questions for at-risk practice',
          allQuestionsResult.error,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.errorOccurred)));
        return;
      }
      final allQuestions = allQuestionsResult.data ?? [];
      final atRiskQuestions = allQuestions
          .where((q) => atRiskQuestionIds.contains(q.id))
          .toList();
      if (atRiskQuestions.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.noWeakAreasQuestions)));
        return;
      }
      final scorer = ref.read(readinessScorerProvider);
      final scoredResult = await scorer.scoreQuestions(atRiskQuestions);
      if (scoredResult.isFailure) {
        _logger.w('Failed to score at-risk questions', scoredResult.error);
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.errorOccurred)));
        return;
      }
      final scored = scoredResult.data!;
      final orderedIds = scored.map((s) => s.question.id).toList();
      if (!mounted) return;
      final result =
          await Navigator.pushNamed(
                context,
                AppRoutes.practiceSession,
                arguments: PracticeSessionArgs(
                  subjectId: atRiskQuestions.first.subjectId,
                  orderedQuestionIds: orderedIds,
                  questionCount: orderedIds.length,
                ),
              )
              as PracticeSessionResult?;
      _onSessionResult(result);
    } catch (e) {
      _logger.w('Failed to start at-risk questions practice', e);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.errorOccurred)));
      }
    } finally {
      _isStarting = false;
    }
  }

  Future<void> _navigateToExam(Subject subject) async {
    if (_isStarting) return;
    _isStarting = true;
    try {
      final canProceed = await _canLaunchForSubjects([subject.id]);
      if (!canProceed) return;
      if (!mounted) return;
      await Navigator.pushNamed(
        context,
        AppRoutes.examSession,
        arguments: ExamSessionArgs(
          subjectId: subject.id,
          subjectName: subject.name,
        ),
      );
      _loadDueCounts();
    } finally {
      _isStarting = false;
    }
  }

  Future<void> _showExamHistory() async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final historyResult = await ExamSessionService.getSavedExamResults();
      if (historyResult.isFailure) {
        _logger.w('Failed to load exam history', historyResult.error);
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(l10n.noExamHistory)));
        }
        return;
      }
      final allResults = historyResult.data ?? [];
      if (!mounted || allResults.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(l10n.noExamHistory)));
        }
        return;
      }
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.examHistory),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: allResults.take(20).map((entry) {
                final rawResult = entry['result'];
                final result = rawResult is Map
                    ? Map<String, dynamic>.from(rawResult)
                    : null;
                if (result == null) return const SizedBox.shrink();
                final accuracy =
                    (result['accuracy'] as num?)?.toDouble() ?? 0.0;
                final totalCorrect =
                    (result['totalCorrect'] as num?)?.toInt() ?? 0;
                final totalIncorrect =
                    (result['totalIncorrect'] as num?)?.toInt() ?? 0;
                final totalSkipped =
                    (result['totalSkipped'] as num?)?.toInt() ?? 0;
                final totalQuestions =
                    totalCorrect + totalIncorrect + totalSkipped;
                final startTime = result['startTime'] as String? ?? '';
                final date = startTime.length >= 10
                    ? startTime.substring(0, 10)
                    : startTime;
                return ListTile(
                  dense: true,
                  title: Text(
                    '${formatPercentWhole(accuracy * 100, l10n.localeName)} — $totalQuestions ${l10n.questionsLabel}',
                  ),
                  subtitle: Text(date),
                );
              }).toList(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10n.close),
            ),
          ],
        ),
      );
    } catch (e) {
      _logger.w('Failed to load exam history', e);
    }
  }

  void _showSourcePracticeSheet() async {
    final l10n = AppLocalizations.of(context)!;
    try {
      if (_subjects.isNotEmpty) {
        final canProceed = await _canLaunchForSubjects(
          _subjects.map((s) => s.id).toList(),
        );
        if (!canProceed) return;
      }
      final allQuestionsResult = await _dataService.fetchAllQuestions();
      if (allQuestionsResult.isFailure) {
        _logger.w(
          'Failed to load questions for source practice',
          allQuestionsResult.error,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.errorOccurred)),
        );
        return;
      }
      final allQuestions = allQuestionsResult.data ?? const <Question>[];
      final sourceMap = <String, Set<String>>{};
      for (final q in allQuestions) {
        for (final sourceId in q.sourceIds) {
          sourceMap.putIfAbsent(sourceId, () => {});
          sourceMap[sourceId]!.add(q.id);
        }
      }

      final allSources = await _getAllSources();

      final sourceItems = allSources.map((source) {
        final questionCount = sourceMap[source.id]?.length ?? 0;
        return SourceItemData(
          id: source.id,
          title: source.title,
          questionCount: questionCount,
          status: source.statusEnum,
        );
      }).toList();

      if (sourceItems.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.noSourcesAvailable)));
        return;
      }

      if (!mounted) return;
      SourcePracticeSheet.show(
        context,
        sources: sourceItems,
        onSourceSelected: (sourceId, sourceTitle) async {
          final sourceQuestions = allQuestions
              .where((q) => q.sourceIds.contains(sourceId))
              .toList();
          if (sourceQuestions.isNotEmpty) {
            final sourceSubjectId = sourceQuestions.first.subjectId;
            final canProceed = await _canLaunchForSubjects([sourceSubjectId]);
            if (!canProceed) return;
            if (!mounted) return;
            Navigator.pushNamed(
              context,
              AppRoutes.practiceSession,
              arguments: PracticeSessionArgs(
                subjectId: sourceSubjectId,
                sourceId: sourceId,
                questionCount: sourceQuestions.length,
              ),
            ).then((r) => _onSessionResult(r as PracticeSessionResult?));
          } else if (mounted) {
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(l10n.noQuestionsAvailable),
                content: Text(l10n.sourceWithNoQuestions),
                actions: [
                  TextButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      Navigator.pushNamed(context, AppRoutes.upload);
                    },
                    child: Text(l10n.uploadMaterials),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(l10n.ok),
                  ),
                ],
              ),
            );
          }
        },
      );
    } catch (e) {
      _logger.w('Failed to load practice sources', e);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.errorOccurred)));
      }
    }
  }

  Future<List<Source>> _getAllSources() async {
    try {
      final repo = ref.read(sourceRepositoryProvider);
      await repo.init();
      final result = await repo.getAll();
      if (result.isFailure) {
        _logger.w('Failed to load sources for practice screen', result.error);
        return [];
      }
      return result.data ?? [];
    } catch (e) {
      _logger.w('Failed to load sources for practice screen', e);
      return [];
    }
  }

  void _showSubjectSelector() {
    SubjectSelectionSheet.show(
      context,
      subjects: _subjects,
      onSubjectSelected: (subject) {
        _startPractice(subject);
      },
    );
  }

  void _showPracticeModeDialog() {
    PracticeModeSheet.show(
      context,
      subjects: _subjects,
      onSubjectSelected: (subject) => _startPractice(subject),
    );
  }

  /// Opens the review of uncorrected mistakes from earlier sessions
  /// (#2898): with one subject go straight in, otherwise ask which subject.
  void _openPendingMistakeReview() {
    if (_subjects.isEmpty) return;
    if (_subjects.length == 1) {
      unawaited(_reviewPendingMistakes(_subjects.first));
      return;
    }
    unawaited(SubjectSelectionSheet.show(
      context,
      subjects: _subjects,
      onSubjectSelected: _reviewPendingMistakes,
    ));
  }

  Future<void> _reviewPendingMistakes(Subject subject) async {
    final studentId = _studentIdService.getStudentId().data ?? '';
    final result = await _mistakeReviewService.getPendingMistakes(
      studentId: studentId,
      subjectId: subject.id,
    );
    if (!mounted) return;
    if (result.isFailure) {
      _logger.w('Failed to load pending mistakes', result.error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
      );
      return;
    }
    final mistakes = result.data ?? [];
    if (mistakes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.noMistakesToReview)),
      );
      return;
    }
    unawaited(MistakeReviewWidget.show(
      context,
      mistakes: mistakes,
      onRedo: () {
        Navigator.pop(context);
        _startPendingMistakeRedo(subject, mistakes);
      },
      onDismiss: () => Navigator.pop(context),
    ));
  }

  /// Launches a focused redo session with the questions behind [mistakes],
  /// so mistakes from earlier sessions become practice instead of dead ends.
  void _startPendingMistakeRedo(Subject subject, List<MistakeEntry> mistakes) {
    final redoQuestions = _mistakeReviewService.extractRedoQuestions(mistakes);
    if (redoQuestions.isEmpty) return;
    unawaited(Navigator.pushNamed(
      context,
      AppRoutes.practiceSession,
      arguments: PracticeSessionArgs(
        subjectId: subject.id,
        orderedQuestionIds: redoQuestions.map((q) => q.id).toList(),
        questionCount: redoQuestions.length,
      ),
    ).then((result) => _onSessionResult(result as PracticeSessionResult?)));
  }

  Future<void> _showTopicSelector() async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final topicsResult =
          await _dataService.loadTopicsWithNames(_questionRepo);
      if (topicsResult.isFailure) {
        _logger.w('Failed to load practice topics', topicsResult.error);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.practiceLoadFailed),
            action: SnackBarAction(
              label: l10n.retry,
              onPressed: _showTopicSelector,
            ),
          ),
        );
        return;
      }
      final topics = topicsResult.data ?? const <String, String>{};
      if (topics.isEmpty) {
        if (!mounted) return;
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.noTopicsAvailable),
            content: Text(l10n.uploadMaterialsToGenerateTopics),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  Navigator.pushNamed(context, AppRoutes.upload);
                },
                child: Text(l10n.uploadMaterials),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l10n.ok),
              ),
            ],
          ),
        );
        return;
      }
      if (!mounted) return;
      TopicSelectionSheet.show(
        context,
        topics: topics,
        onTopicSelected: (topicId) => _startTopicPractice(topicId),
      );
    } catch (e) {
      _logger.w('Failed to load practice topics', e);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.errorOccurred)));
      }
    }
  }

  void _showSpacedRepetitionSubjectSelector() {
    final subjectsWithDue = _subjects
        .where((s) => (_dueCounts[s.id] ?? 0) > 0)
        .toList();
    if (subjectsWithDue.isEmpty) {
      SpacedRepetitionSheet.showAllCaughtUp(context);
      return;
    }
    SpacedRepetitionSheet.showSubjectPicker(
      context,
      subjectsWithDue: subjectsWithDue,
      dueCounts: _dueCounts,
      onSubjectSelected: (subject) => _startSpacedRepetitionSession(subject),
    );
  }

  Future<void> _startMyQuestionsPractice() async {
    if (_isStarting) return;
    _isStarting = true;
    final l10n = AppLocalizations.of(context)!;
    try {
      final allQuestionsResult = await _questionRepo.getAll();
      final allQuestions = allQuestionsResult.data ?? [];
      final customQuestions = allQuestions
          .where((q) => q.model == null)
          .toList();
      if (customQuestions.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.noQuestionsAvailable)));
        return;
      }
      final subjectId = customQuestions.first.subjectId;
      final canProceed = await _canLaunchForSubjects([subjectId]);
      if (!canProceed) return;
      if (!mounted) return;
      final result =
          await Navigator.pushNamed(
                context,
                AppRoutes.practiceSession,
                arguments: PracticeSessionArgs(
                  subjectId: subjectId,
                  questionCount: customQuestions.length,
                  orderedQuestionIds: customQuestions.map((q) => q.id).toList(),
                ),
              )
              as PracticeSessionResult?;
      _onSessionResult(result);
    } catch (e) {
      _logger.w('Failed to start custom practice session', e);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.errorOccurred)));
      }
    } finally {
      _isStarting = false;
    }
  }

  Future<void> _startWeakAreasPractice() async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final masteryService = ref.read(masteryGraphServiceProvider);
      await masteryService.init();
      if (_subjects.isEmpty) return;
      if (_subjects.length == 1) {
        final canProceed = await _canLaunchForSubjects([_subjects.first.id]);
        if (!canProceed) return;
        await _launchWeakAreasForSubject(masteryService, _subjects.first);
        return;
      }
      if (!mounted) return;
      WeakAreasSheet.show(
        context,
        subjects: _subjects,
        onSubjectSelected: (subject) async {
          final canProceed = await _canLaunchForSubjects([subject.id]);
          if (!canProceed) return;
          await _launchWeakAreasForSubject(masteryService, subject);
        },
      );
    } catch (e) {
      _logger.w('Failed to show weak-areas selector', e);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.errorOccurred)));
      }
    }
  }

  /// "Start practice" means the start of the page, and so does its own tab.
  void _showTop(ShellTabRequest? previous, ShellTabRequest? request) {
    final page = PrimaryScrollController.maybeOf(context);
    if (request?.tab == ShellTab.practice && (page?.hasClients ?? false)) {
      page!.jumpTo(0);
    }
  }

  bool get _useLargePhoneLayout =>
      ResponsiveUtils.breakpointOf(context).isXs &&
      MediaQuery.textScalerOf(context).scale(16) > 20;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = AppLocalizations.of(context)!;
    ref.listen(subjectsRevisionProvider, (_, _) => _loadSubjects());
    ref.listen<ShellTabRequest?>(shellTabRequestProvider, _showTop);
    ref.listen<ShellTabRequest?>(shellTabReselectedProvider, _showTop);
    final button = _buildFloatingActionButton();
    return Scaffold(
      appBar: ScreenAppBar(toolbarHeight: ScreenAppBar.heightFor(context),title: N77Head(l10n.practice, fact: _subjects.isEmpty ? null : l10n.subjectsCount(_subjects.length)), actions: const []),
      // Keep every card inside a viewport that ends above the floating action.
      body: button == null
          ? _buildBody()
          : switch (R99Style.maybeOf(context)?.background ??
                N77Style.maybeOf(context)?.ground) {
              // Here the list goes on below the button, and its end can still
              // be scrolled clear of it.
              final ground? => R99FootFade(
                ground: ground,
                child: _buildBody(foot: 96),
              ),
              null => Padding(
                padding: EdgeInsets.only(bottom: 80 + MediaQuery.paddingOf(context).bottom),
                child: _buildBody(),
              ),
            },
      floatingActionButton: Padding(
        padding: EdgeInsetsDirectional.only(
          end: ResponsiveUtils.columnInset(
            context,
            ResponsiveUtils.flowMaxWidth,
          ),
        ),
        child: button,
      ),
    );
  }

  /// Builds the floating action button based on the current screen state.
  ///
  /// Three states:
  /// - No subjects → no FAB (hidden entirely; empty state guides the user).
  /// - Subjects exist but no questions → Upload Materials FAB.
  /// - Subjects exist with questions → Practice FAB (current behavior).
  Widget? _buildFloatingActionButton() {
    final l10n = AppLocalizations.of(context)!;

    // No subjects — hide FAB entirely. The PracticeEmptyState handles CTA.
    if (_subjects.isEmpty) return null;
    // The first of the modes is the button of the page there.
    if (N77Style.maybeOf(context) != null) return null;

    final needsMaterials = _totalQuestionCount == 0;
    // The empty page has the same button in its middle, and one is enough.
    if (needsMaterials && hasRoomBehind(context)) return null;
    final label = needsMaterials ? l10n.uploadMaterials : l10n.practice;
    final icon = Icon(needsMaterials ? Icons.upload : Icons.play_arrow);
    void activate() {
      if (needsMaterials) {
        Navigator.pushNamed(context, AppRoutes.upload);
      } else {
        _showSubjectSelector();
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final colors = Theme.of(context).colorScheme;
        final archive = R99Style.maybeOf(context);
        final city = N77Style.maybeOf(context);
        final background = city?.act ?? colors.primary;
        final foreground = city?.onAct ?? colors.onPrimary;
        if (archive != null) {
          final narrow = constraints.maxWidth < 360;
          return R99Floating(
            onPressed: activate,
            tooltip: narrow ? label : null,
            icon: icon,
            label: narrow ? null : Text(label, overflow: TextOverflow.ellipsis),
          );
        }
        if (constraints.maxWidth < 360) {
          return FloatingActionButton(
            onPressed: activate,
            tooltip: label,
            backgroundColor: background,
            foregroundColor: foreground,
            child: icon,
          );
        }
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: FloatingActionButton.extended(
            onPressed: activate,
            backgroundColor: background,
            foregroundColor: foreground,
            icon: icon,
            label: Flexible(
              child: Text(label, overflow: TextOverflow.ellipsis),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSummaryRow() {
    final l10n = AppLocalizations.of(context)!;
    final totalDue = _dueCounts.values.fold(0, (a, b) => a + b);
    // Below xs the cards are narrow enough that left-aligned content fills
    // them; from sm up each card owns a full column, so center the KPI ink
    // instead of stranding it against the left edge (#227).
    final startAligned = ResponsiveUtils.breakpointOf(context).isXs;
    return _metrics([
          MetricCard(accent: Theme.of(context).colorScheme.primary,
            icon: Icons.today,
            label: l10n.questionsToday,
            value: formatCompactNumber(_questionsToday, l10n.localeName),
            startAligned: startAligned,
          ),
          MetricCard(accent: Theme.of(context).colorScheme.tertiary,
            icon: Icons.schedule,
            label: l10n.dueForReview,
            tag: 'due',
            value: formatCompactNumber(totalDue, l10n.localeName),
            startAligned: startAligned,
          ),
          MetricCard(accent: Theme.of(context).colorScheme.secondary,
            icon: Icons.book,
            label: l10n.subjects,
            value: formatCompactNumber(_subjects.length, l10n.localeName),
            startAligned: startAligned,
          ),
    ]);
  }

  /// Two figures that say what to do next, and the others in a line.
  Widget _buildFigures(N77Style city) {
    final l10n = AppLocalizations.of(context)!, locale = l10n.localeName;
    final due = _dueCounts.values.fold(0, (a, b) => a + b);
    final known = !_isLoadingActivity && !_activityLoadFailed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        _metrics([
          MetricCard(
            accent: city.signalText,
            icon: Icons.schedule,
            label: l10n.dueForReview,
            tag: 'due',
            value: formatCompactNumber(due, locale),
          ),
          MetricCard(
            accent: city.signalText,
            icon: Icons.trending_up,
            label: l10n.accuracy,
            tag: 'accuracy',
            value: known
                ? formatPercentWhole(_weeklyAccuracy.toDouble(), locale)
                : '–',
          ),
        ]),
        N77Strip(
          style: city,
          items: [
            (l10n.questionsToday, formatCompactNumber(_questionsToday, locale)),
            if (known) ...[
              (l10n.thisWeek, formatCompactNumber(_weeklyActivity, locale)),
              (l10n.currentStreak, l10n.daysCount(_practiceStreak)),
            ],
          ],
        ),
      ],
    );
  }

  /// Lays the KPI cards out in rows and gives every value in the section one
  /// shared scale, so a long value no longer shrinks alone while its siblings
  /// keep the full size (#229).
  Widget _metrics(List<MetricCard> tiles) {
    if (tiles.isEmpty) return const SizedBox.shrink();
    final archive = R99Style.maybeOf(context);
    // Figures without a frame, or beside each other in frames with nothing but
    // a figure in them, need less room than cards.
    final columns = hasRoomBehind(context)
        ? (ResponsiveUtils.breakpointOf(context).isLg ||
                  MediaQuery.textScalerOf(context).scale(16) < 21
              ? 3
              : 2)
        : (ResponsiveUtils.breakpointOf(context).isXs ? 2 : 3);
    final gap = ResponsiveUtils.verticalSpacing(context);
    final valueStyle = archive == null
        ? AppTheme.kpiStyle(context)
        : R99Figure.valueStyle(context, archive);
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final perRow = math.min(columns, tiles.length);
        final cardWidth =
            (constraints.maxWidth - gap * (perRow - 1)) / perRow;
        var innerWidth = cardWidth;
        for (final tile in tiles) {
          final padding = tile.padding ?? ResponsiveUtils.cardPadding(context);
          innerWidth = math.min(innerWidth, cardWidth - padding.horizontal);
        }
        var widestValue = 0.0;
        for (final tile in tiles) {
          final painter = TextPainter(
            text: TextSpan(text: tile.value, style: valueStyle),
            textDirection: textDirection,
            textScaler: textScaler,
            maxLines: 1,
          )..layout();
          widestValue = math.max(widestValue, painter.width);
        }
        final scale =
            widestValue > innerWidth && innerWidth > 0 && widestValue > 0
            ? innerWidth / widestValue
            : 1.0;
        return ResponsiveUtils.cardRows(
          [for (final tile in tiles) _withValueScale(tile, scale)],
          columns: columns,
          gap: gap,
        );
      },
    );
  }

  MetricCard _withValueScale(MetricCard tile, double scale) => MetricCard(
    key: tile.key,
    icon: tile.icon,
    value: tile.value,
    unit: tile.unit,
    label: tile.label,
    accent: tile.accent,
    valueColor: tile.valueColor,
    minLabelHeight: tile.minLabelHeight,
    padding: tile.padding,
    valueScale: scale,
    startAligned: tile.startAligned,
    tag: tile.tag,
  );

  Widget _buildActivitySection() {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    // Recent Sessions row hierarchy (#231): the subject is the primary label,
    // the date is secondary metadata in a lighter ink, and the score is the
    // emphasised result with tabular figures so percentages keep a stable
    // width across rows.
    final subjectStyle = theme.textTheme.bodyMedium?.copyWith(
      color: cs.onSurface,
    );
    final dateStyle = theme.textTheme.labelMedium?.copyWith(
      color: cs.onSurfaceVariant,
    );
    final scoreStyle = theme.textTheme.labelMedium?.copyWith(
      color: cs.onSurfaceVariant,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final isXs = ResponsiveUtils.breakpointOf(context).isXs;
    if (_activityLoadFailed) {
      return ErrorRetryWidget(
        title: l10n.practiceLoadFailed,
        retryLabel: l10n.retry,
        onRetry: () {
          setState(() {
            _activityLoadFailed = false;
            _isLoadingActivity = true;
          });
          _loadActivity();
        },
      );
    }
    if (_isLoadingActivity) {
      return Card(
        child: Padding(
          padding: ResponsiveUtils.cardPadding(context),
          child: LinearProgressIndicator(
            minHeight: AppTheme.regularProgressHeight,
            borderRadius: AppTheme.progressRadius,
          ),
        ),
      );
    }
    final startAligned = ResponsiveUtils.breakpointOf(context).isXs;
    return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // In 2077 they stand at the head of the page.
            if (N77Style.maybeOf(context) == null) _metrics([
              MetricCard(accent: Theme.of(context).colorScheme.primary,
                icon: Icons.trending_up,
                label: l10n.accuracy,
                tag: 'accuracy',
                value: formatPercentWhole(
                  _weeklyAccuracy.toDouble(),
                  l10n.localeName,
                ),
                startAligned: startAligned,
              ),
              MetricCard(accent: Theme.of(context).colorScheme.tertiary,
                icon: Icons.calendar_today,
                label: l10n.thisWeek,
                // Without a frame three figures share a line of a phone.
                value: hasRoomBehind(context)
                    ? formatCompactNumber(_weeklyActivity, l10n.localeName)
                    : l10n.questionsCountLabel(_weeklyActivity),
                startAligned: startAligned,
              ),
              MetricCard(accent: Theme.of(context).colorScheme.secondary,
                icon: Icons.local_fire_department,
                label: l10n.currentStreak,
                value: l10n.daysCount(_practiceStreak),
                startAligned: startAligned,
              ),
            ]),
            if (_weakTopicCount > 0 ||
                _mediumTopicCount > 0 ||
                _strongTopicCount > 0)
              Padding(
                padding: EdgeInsets.only(
                  top: N77Style.maybeOf(context) != null
                      ? 0
                      : ResponsiveUtils.verticalSpacing(context) / 2,
                ),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (_weakTopicCount > 0)
                      _buildMasteryChip(
                        context,
                        l10n.topicMasteryCount(
                          _weakTopicCount,
                          l10n.masteryLevelDeveloping,
                        ),
                        N77Style.lowOf(context),
                      ),
                    if (_mediumTopicCount > 0)
                      _buildMasteryChip(
                        context,
                        l10n.topicMasteryCount(
                          _mediumTopicCount,
                          l10n.masteryLevelProficient,
                        ),
                        theme.colorScheme.tertiary,
                      ),
                    if (_strongTopicCount > 0)
                      _buildMasteryChip(
                        context,
                        l10n.topicMasteryCount(
                          _strongTopicCount,
                          l10n.masteryLevelExpert,
                        ),
                        theme.colorScheme.primary,
                      ),
                  ],
                ),
              ),
            if (_recentSessions.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(
                  top: N77Style.maybeOf(context) != null
                      ? 28
                      : ResponsiveUtils.verticalSpacing(context) / 2,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionHeader(
                      icon: Icons.history,
                      title: l10n.recentSessions,
                    ),
                    ...(_recentSessions.take(3).map((s) {
                      final score = s.questionsAnswered > 0
                          ? formatPercentWhole(
                              s.correctAnswers / s.questionsAnswered * 100,
                              l10n.localeName,
                            )
                          : '-';
                      final date = formatDate(s.startTime, l10n: l10n);
                      final subject = _subjects
                          .where((item) => item.id == s.subjectId)
                          .firstOrNull;
                      if (subject != null && _useLargePhoneLayout) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(subject.name, style: subjectStyle),
                              Wrap(
                                spacing: 12,
                                children: [
                                  Text(date, style: dateStyle),
                                  Text(score, style: scoreStyle),
                                ],
                              ),
                            ],
                          ),
                        );
                      }
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        child: Row(
                          children: [
                            Icon(
                              Icons.check_circle,
                              size: AppIconSize.small,
                              color: cs.onSurfaceVariant,
                            ),
                            const SizedBox(width: 6),
                            if (subject != null)
                              // Phones keep the right-aligned metadata edge;
                              // from sm up the row stays one visual group, so
                              // the metadata follows the subject instead of
                              // being pushed to the opposite edge (#231).
                              isXs
                                  ? Expanded(
                                      child: Text(
                                        subject.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: subjectStyle,
                                      ),
                                    )
                                  : Flexible(
                                      child: Text(
                                        subject.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: subjectStyle,
                                      ),
                                    ),
                            const SizedBox(width: 8),
                            Text(date, style: dateStyle),
                            const SizedBox(width: 8),
                            Text(score, style: scoreStyle),
                          ],
                        ),
                      );
                    })),
                  ],
                ),
              ),
          ],
    );
  }

  Widget _buildMasteryChip(BuildContext context, String label, Color color) {
    final theme = Theme.of(context);
    return StatusBadge(
      label: label,
      emphasis: true,
      foreground: theme.colorScheme.onSurface,
      indicatorColor: color,
    );
  }

  Widget _buildNoQuestionsBanner() {
    final l10n = AppLocalizations.of(context)!;
    return Card(
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: ResponsiveUtils.cardPadding(context),
          child: Column(
            children: [
              Icon(
                Icons.quiz_outlined,
                size: ResponsiveUtils.emptyStateIconSize(context),
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
              Text(
                l10n.noQuestionsPracticeHint,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
              FilledButton.icon(
                onPressed: () => Navigator.pushNamed(context, AppRoutes.upload),
                icon: const Icon(Icons.upload),
                label: Text(l10n.uploadMaterials),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody({double foot = 0}) {
    final city = N77Style.maybeOf(context) != null;
    final sectionGap = SizedBox(
      height: city ? 32 : ResponsiveUtils.verticalSpacing(context) * 2,
    );
    final l10n = AppLocalizations.of(context)!;
    if (_isLoading) return const LoadingScreen();
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: ResponsiveUtils.screenPadding(context),
          child: ErrorRetryWidget(
            title: l10n.practiceLoadFailed,
            retryLabel: l10n.retry,
            onRetry: _retryLoadSubjects,
          ),
        ),
      );
    }
    if (_subjects.isEmpty) return const Center(child: PracticeEmptyState());
    return RefreshIndicator(
      onRefresh: _loadSubjects,
      child: SingleChildScrollView(
        primary: true,
        padding: ResponsiveUtils.centeredPadding(
          context,
          ResponsiveUtils.listPadding(context) +
              EdgeInsets.only(bottom: city ? 40 : foot),
          ResponsiveUtils.flowMaxWidth,
        ),
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_dueCountsLoadFailed || _questionCountLoadFailed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ErrorRetryWidget(
                  title: l10n.practiceLoadFailed,
                  retryLabel: l10n.retry,
                  onRetry: () {
                    setState(() {
                      _dueCountsLoadFailed = false;
                      _questionCountLoadFailed = false;
                    });
                    _loadDueCounts();
                    _loadQuestionCount();
                  },
                ),
              ),
            if (N77Style.maybeOf(context) case final city?) ...[
              _buildFigures(city),
              const SizedBox(height: 28),
            ] else ...[
              _buildSummaryRow(),
              SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
              _buildActivitySection(),
              sectionGap,
            ],
            if (_totalQuestionCount == 0)
              _buildNoQuestionsBanner()
            else
              PracticeModeGrid(
                isLoadingDueCounts: _isLoadingDueCounts,
                dueCounts: _dueCounts,
                totalQuestionCount: _totalQuestionCount,
                customQuestionCount: _customQuestionCount,
                hasSubjects: _subjects.isNotEmpty,
                isNewUser: _practiceStreak < 3 && _weeklyActivity < 10,
                onQuickPractice: _showPracticeModeDialog,
                onSpacedRepetition: _showSpacedRepetitionSubjectSelector,
                onTopicFocus: _showTopicSelector,
                onWeakAreas: _startWeakAreasPractice,
                onMyQuestions: _startMyQuestionsPractice,
              ),
            sectionGap,
            if (city) ...[_buildActivitySection(), sectionGap],
            _buildExtraModes(),
            sectionGap,
            _buildSubjectSection(context),
          ],
        ),
      ),
    );
  }

  Widget _buildExtraModes() {
    final l10n = AppLocalizations.of(context)!;
    final columns = switch (ResponsiveUtils.breakpointOf(context)) {
      ScreenBreakpoint.xs => 1,
      ScreenBreakpoint.sm => 2,
      ScreenBreakpoint.md => 3,
      ScreenBreakpoint.lg => 5,
    };
    final modeCards = [
      _ExtraModeCard(
        icon: Icons.timer,
        iconColor: Theme.of(context).colorScheme.primary,
        title: l10n.examMode,
        description: l10n.examModeDescription,
        onTap: _startExamMode,
      ),
      _ExtraModeCard(
        icon: Icons.source,
        iconColor:
            N77Style.maybeOf(context)?.signalText ??
            Theme.of(context).colorScheme.secondary,
        title: l10n.sourcePractice,
        description: l10n.sourcePracticeDescription,
        onTap: _showSourcePracticeSheet,
      ),
      _ExtraModeCard(
        icon: Icons.warning,
        iconColor: N77Style.lowOf(context),
        title: l10n.atRiskQuestions,
        description: l10n.atRiskQuestionsDescription,
        onTap: _startAtRiskPractice,
      ),
      _ExtraModeCard(
        icon: Icons.refresh,
        iconColor: N77Style.lowOf(context),
        title: l10n.reviewPendingMistakes,
        description: l10n.reviewPendingMistakesDescription,
        onTap: _openPendingMistakeReview,
      ),
      _ExtraModeCard(
        icon: Icons.quiz_outlined,
        iconColor: Theme.of(context).colorScheme.tertiary,
        title: l10n.questionBankLink,
        description: l10n.browseAndManageQuestions,
        onTap: () => Navigator.pushNamed(context, AppRoutes.questionBank),
      ),
      _ExtraModeCard(
        icon: Icons.history,
        iconColor: Theme.of(context).colorScheme.primary,
        title: l10n.examHistory,
        description: l10n.viewPastExamResults,
        onTap: _showExamHistory,
      ),
    ];
    return Column(
      children: [
        SectionHeader(icon: Icons.apps, title: l10n.additionalModes),
        ResponsiveUtils.cardRows(modeCards, columns: columns),
      ],
    );
  }

  Widget _buildSubjectSection(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_subjects.length > 1)
          SectionHeader(icon: Icons.book, title: l10n.yourSubjects),
        ..._subjects.map(
          (subject) => SubjectPracticeCard(
            subject: subject,
            dueCount: _dueCounts[subject.id] ?? 0,
            hasQuestions: _totalQuestionCount > 0,
            onTap: () => _startPractice(subject),
          ),
        ),
      ],
    );
  }
}

class _ExtraModeCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String description;
  final VoidCallback onTap;

  const _ExtraModeCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.description,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.zero,
      child: Card(
        child: Semantics(
          button: true,
          label: '$title, $description',
          child: InkWell(
            borderRadius: AppRadius.circularMd,
            onTap: onTap,
            child: Padding(
              padding: ResponsiveUtils.cardPadding(context),
              child: Column(
                children: [
                  Icon(icon, size: AppIconSize.large, color: iconColor),
                  SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: AppWeight.emphasis,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(
                    height: ResponsiveUtils.verticalSpacing(context) / 2,
                  ),
                  Text(
                    description,
                    style: Theme.of(context).textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
