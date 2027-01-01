// ignore_for_file: discarded_futures, unawaited_futures
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'dart:ui' show AppExitResponse;
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:async';
import 'package:uuid/uuid.dart';
import 'dart:math' as math;
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdValueProvider;
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/services/lesson_study_recorder.dart';
import '../../../core/routes/app_router.dart';
import '../../../core/widgets/widgets.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../core/utils/responsive.dart';
import '../../../core/utils/time_utils.dart';
import '../../../core/errors/handlers.dart';
import '../../lessons/providers/lesson_providers.dart';
import '../../teaching/providers/teaching_providers.dart';
import '../../teaching/data/models/lesson_recap_model.dart';
import '../../../core/utils/number_format_utils.dart';
import '../../../core/utils/logger.dart';
import 'widgets/lesson_block_card.dart';

class LessonDetailScreen extends ConsumerStatefulWidget {
  final LessonDetailArgs args;

  const LessonDetailScreen({
    super.key,
    required this.args,
  });

  @override
  ConsumerState<LessonDetailScreen> createState() =>
      _LessonDetailScreenState();
}

class _LessonDetailScreenState extends ConsumerState<LessonDetailScreen>
    with WidgetsBindingObserver {
  static final Logger _logger = const Logger('LessonDetailScreen');
  Lesson? _lesson;
  LessonRecapModel? _recap;
  Duration _elapsed = Duration.zero;
  Timer? _timer;
  bool _loadError = false;
  bool _recapError = false;

  /// Stable id of this visit's session row: the lifecycle checkpoint and the
  /// final record share it so a paused-then-killed visit is replaced, never
  /// duplicated, when the student leaves (#3569).
  final String _studySessionId = const Uuid().v4();

  /// Answer state per block id, owned here so submitted quiz/exercise
  /// answers survive a block card being disposed while scrolled out of
  /// the ListView and rebuilt when it scrolls back (#951).
  final Map<String, LessonBlockAnswerState> _answerStates = {};

  /// Shared recorder captured up front: [dispose] cannot safely touch `ref`.
  LessonStudyRecorder? _studyRecorder;
  String _studentId = '';
  final List<LessonStudyOutcome> _outcomes = [];
  final Set<String> _answeredBlockIds = {};
  bool _studyRecorded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _studyRecorder = ref.read(lessonStudyRecorderProvider);
    _studentId = ref.read(studentIdValueProvider);
    _loadLesson();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The OS can kill a backgrounded app without dispose(): checkpoint the
    // visit first so its study time and answered blocks survive (#3569).
    // `hidden` is synthesized before `paused` on mobile and is the desktop
    // minimize state; `detached` is the desktop window close; `inactive`
    // precedes both on desktop. `paused` stays for platforms that do not
    // synthesize `hidden`. Same states the practice/exam screens persist on
    // (#3437/#3482).
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        unawaited(_checkpointLessonStudy());
      case AppLifecycleState.resumed:
        break;
    }
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    // Desktop window close asks before exiting, so the final checkpoint can
    // be awaited instead of racing the process teardown (#3569).
    await _checkpointLessonStudy();
    return AppExitResponse.exit;
  }

  /// Collects one answered block for the session record written on leave.
  /// Blocks only report once (their submit button disappears afterwards);
  /// the id set keeps a rebuilt card from double-counting anyway.
  void _onBlockAnswered(LessonBlock block, bool? isCorrect, String answer) {
    if (!_answeredBlockIds.add(block.id)) return;
    _outcomes.add(LessonStudyOutcome(blockId: block.id, isCorrect: isCorrect));
    unawaited(_checkpointLessonStudy());
  }

  /// Persists the in-flight visit as one running session row, keyed by
  /// [_studySessionId]. Best-effort: a checkpoint failure is logged and the
  /// final record still lands on leave.
  Future<void> _checkpointLessonStudy() async {
    final lesson = _lesson;
    final recorder = _studyRecorder;
    if (lesson == null || recorder == null) return;
    final argsSubjectId = widget.args.subjectId;
    final subjectId =
        argsSubjectId != null && argsSubjectId.isNotEmpty ? argsSubjectId : null;
    try {
      final result = await recorder.checkpointStudy(
        sessionId: _studySessionId,
        studentId: _studentId,
        lesson: lesson,
        subjectId: subjectId,
        elapsed: _elapsed,
        outcomes: List<LessonStudyOutcome>.unmodifiable(_outcomes),
      );
      if (result.isFailure) {
        _logger.w(
          'Failed to checkpoint lesson study for ${lesson.id}',
          result.error,
        );
      }
    } catch (e) {
      _logger.w('Failed to checkpoint lesson study for ${lesson.id}', e);
    }
  }

  /// Persists the studied lesson (minutes, answered/correct counts, mastery)
  /// on the canonical recorder path. Best-effort: [dispose] cannot await, but
  /// every failure is logged instead of silently dropping the study time.
  void _recordLessonStudy() {
    if (_studyRecorded) return;
    _studyRecorded = true;
    final lesson = _lesson;
    final recorder = _studyRecorder;
    if (lesson == null || recorder == null) return;
    if (_elapsed <= Duration.zero && _outcomes.isEmpty) return;
    final argsSubjectId = widget.args.subjectId;
    final subjectId =
        argsSubjectId != null && argsSubjectId.isNotEmpty ? argsSubjectId : null;
    final recordFuture = recorder.recordStudy(
      studentId: _studentId,
      lesson: lesson,
      subjectId: subjectId,
      elapsed: _elapsed,
      outcomes: List<LessonStudyOutcome>.unmodifiable(_outcomes),
      checkpointSessionId: _studySessionId,
    );
    unawaited(recordFuture.then((result) {
      if (result.isFailure) {
        _logger.w(
          'Failed to record lesson study for ${lesson.id}',
          result.error,
        );
      }
    }).catchError((Object e) {
      _logger.w('Failed to record lesson study for ${lesson.id}', e);
    }));
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(Timeouts.second, (_) {
      if (mounted) {
        setState(() => _elapsed = _elapsed + Timeouts.second);
      }
    });
  }

  Future<void> _retryLoadLesson() => _loadLesson();

  Future<void> _loadRecap(String? lessonId) async {
    if (lessonId == null) return;
    try {
      final service = ref.read(lessonRecapServiceProvider);
      final result = await service.getRecapForLesson(lessonId);
      if (!mounted) return;
      if (result.isFailure) {
        // A failed recap read must not look like "no recap exists".
        _logger.w('Failed to load lesson recap for $lessonId', result.error);
        setState(() => _recapError = true);
        return;
      }
      setState(() {
        _recap = result.data;
        _recapError = false;
      });
    } catch (e) {
      _logger.w('Failed to load lesson recap', e);
      if (mounted) setState(() => _recapError = true);
    }
  }

  Future<void> _loadLesson() async {
    // A previous lesson/timer must not leak into this load: the leave
    // confirmation is driven by _elapsed, so it restarts from zero and the
    // timer only runs while a lesson with blocks is actually shown.
    _timer?.cancel();
    _elapsed = Duration.zero;
    try {
      final repo = ref.read(lessonRepositoryProvider);
      final lessonResult = await repo.get(widget.args.lessonId);
      if (!mounted) return;
      if (lessonResult.isFailure) {
        // A failed read must surface as an error with retry, never as an
        // endless skeleton, and it must not start the lesson timer (#376).
        _logger.w(
          'Failed to load lesson ${widget.args.lessonId}',
          lessonResult.error,
        );
        setState(() {
          _lesson = null;
          _recap = null;
          _recapError = false;
          _loadError = true;
        });
        return;
      }
      final lesson = lessonResult.data;
      setState(() {
        _lesson = lesson;
        _recap = null;
        _recapError = false;
        _loadError = false;
      });
      _loadRecap(lesson?.id);
      if (lesson != null && lesson.blocks.isNotEmpty) {
        _startTimer();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loadError = true);
        AppErrorHandler.handleError(
          context,
          e,
          'Lesson Detail Load',
          retry: true,
          retryCallback: _retryLoadLesson,
        );
      }
    }
  }

  Future<void> _approveLesson() async {
    final lesson = _lesson;
    if (lesson == null) return;
    try {
      final repo = ref.read(lessonRepositoryProvider);
      final result = await repo.setValidationStatus(
        lesson.id,
        ValidationStatus.approved,
      );
      if (!mounted) return;
      if (result.isFailure) {
        _logger.w('Failed to approve lesson ${lesson.id}', result.error);
        AppErrorHandler.handleError(
          context,
          result.error ?? 'Lesson approval failed',
          'Lesson Approve',
          retry: true,
          retryCallback: _approveLesson,
        );
        return;
      }
      final l10n = AppLocalizations.of(context)!;
      setState(() {
        _lesson = lesson.copyWith(
          validationStatus: ValidationStatus.approved,
        );
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.lessonApproved)),
      );
    } catch (e) {
      _logger.w('Failed to approve lesson', e);
    }
  }

  /// Trust surface for AI-generated lessons: marks the lesson as unreviewed and
  /// offers the only path to approve it (vision_next_term.md §4.3).
  /// The text of a lesson is there to be read, and is larger than that of a
  /// list.
  Widget _reading(N77Style? city, Widget block) {
    if (city == null) return block;
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.copyWith(
          bodyLarge: theme.textTheme.bodyLarge?.copyWith(
            fontSize: ResponsiveUtils.breakpointOf(context).isXs ? 20 : 22,
            height: 1.6,
          ),
        ),
      ),
      child: block,
    );
  }

  /// The two ways to go on: with the tutor in writing, or by voice.
  Widget _buildAsking(AppLocalizations l10n) {
    final phone = ResponsiveUtils.breakpointOf(context).isXs;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Flex(
        direction: phone ? Axis.vertical : Axis.horizontal,
        crossAxisAlignment: phone
            ? CrossAxisAlignment.stretch
            : CrossAxisAlignment.center,
        mainAxisSize: phone ? MainAxisSize.min : MainAxisSize.max,
        spacing: 12,
        children: [
          SizedBox(
            width: phone ? null : N77Key.width,
            child: FilledButton.icon(
              onPressed: _openTutorMode,
              icon: const Icon(Icons.smart_toy, size: AppIconSize.inline),
              label: Text(l10n.aiTutor),
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => _openTutorMode(byCall: true),
            icon: const Icon(Icons.call_outlined, size: AppIconSize.inline),
            label: Text(l10n.lessonByCall),
          ),
        ],
      ),
    );
  }

  Widget _buildReviewBanner(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      margin: ResponsiveUtils.listPadding(context),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.tertiaryContainer,
        borderRadius: AppRadius.circularMd,
      ),
      child: Row(
        children: [
          Icon(
            Icons.auto_awesome,
            size: AppIconSize.inline,
            color: theme.colorScheme.onTertiaryContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.aiGeneratedUnverified,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onTertiaryContainer,
              ),
            ),
          ),
          TextButton(
            onPressed: _approveLesson,
            child: Text(l10n.approve),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _recordLessonStudy();
    super.dispose();
  }

  static const int _defaultDurationMinutes = Timeouts.defaultLessonDurationMinutes;

  Future<void> _openTutorMode({bool byCall = false}) async {
    if (!mounted) return;
    final argsSubjectId = widget.args.subjectId ?? '';
    // #1853: carry the opened lesson id into the tutor so it reuses this
    // lesson (its recap is stored under this id), then reload on return so
    // the recap card appears without re-entering the screen.
    // The tutor records its own session: stop this screen's timer while it
    // runs so tutor time is never double-counted as lesson-study time.
    _timer?.cancel();
    await Navigator.pushNamed(
      context,
      AppRoutes.tutor,
      arguments: TutorArgs(
        byCall: byCall,
        topicId: widget.args.topicId,
        topicTitle: widget.args.topicTitle,
        subjectId: argsSubjectId.isNotEmpty
            ? argsSubjectId
            : _lesson?.subjectId ?? '',
        durationMinutes: _defaultDurationMinutes,
        lessonId: _lesson?.id ?? widget.args.lessonId,
      ),
    );
    if (mounted) await _loadLesson();
  }

  /// Turns the recap's assigned homework into an actionable next step: start
  /// adaptive practice scoped to the lesson's topic, so the off-period half of
  /// the teaching loop does not dead-end on inert homework text.
  Future<void> _practiceFromRecap() async {
    if (!mounted) return;
    final argsSubjectId = widget.args.subjectId ?? '';
    final subjectId = argsSubjectId.isNotEmpty
        ? argsSubjectId
        : _lesson?.subjectId ?? '';
    if (subjectId.isEmpty) return;
    // The practice route records its own session: stop this screen's timer
    // while it is on top so the same minutes are never counted twice as
    // lesson-study time (same invariant as _openTutorMode). Restart directly
    // on return - no reload is needed, and a failed reload would leave the
    // timer paused.
    _timer?.cancel();
    await Navigator.pushNamed(
      context,
      AppRoutes.practiceSession,
      arguments: PracticeSessionArgs(
        subjectId: subjectId,
        topicId: widget.args.topicId,
        isSpacedRepetition: true,
      ),
    );
    if (mounted) _startTimer();
  }

  /// Height of the bottom action bar.
  ///
  /// [BottomAppBar] fixes its height (80dp by default) while the FilledButton
  /// needs at least its 48dp touch target plus the theme's vertical padding.
  /// With a large text scale the label line grows, so the bar must grow too
  /// or the AI Tutor label gets clipped (issue #3436).
  double _bottomBarHeight(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    // 20dp is the 1x line box of the labelLarge button label; the button
    // adds the theme's 12dp vertical padding on both sides.
    final buttonHeight = math.max(48.0, scaler.scale(20) + 24.0);
    return math.max(80.0, buttonHeight + 16.0);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (_loadError) {
      return Scaffold(
        appBar: AppBar(title: N77Head(widget.args.topicTitle)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.error_outline,
                  size: AppIconSize.display,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.failedToLoadLesson,
                  style: Theme.of(context).textTheme.bodyLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                OverflowBar(
                  alignment: MainAxisAlignment.center,
                  overflowAlignment: OverflowBarAlignment.center,
                  spacing: 12,
                  overflowSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.arrow_back),
                      label: Text(l10n.goBack),
                    ),
                    FilledButton.icon(
                      onPressed: _retryLoadLesson,
                      icon: const Icon(Icons.refresh),
                      label: Text(l10n.retry),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (_lesson == null) {
      return Scaffold(
        appBar: AppBar(title: N77Head(widget.args.topicTitle)),
        body: SingleChildScrollView(padding: ResponsiveUtils.screenPadding(context), child: const CardListSkeleton()),
      );
    }
    final lesson = _lesson!;
    // Ordered slide deck for the full-screen viewer (#950): only slide
    // blocks participate, in lesson order.
    final city = N77Style.maybeOf(context);
    final slideBlocks = lesson.blocks
        .where((b) => b.type == LessonBlockType.slide)
        .toList();
    final needsReview = lesson.generatedBy == GeneratedBy.ai &&
        lesson.validationStatus == ValidationStatus.pending;

    if (lesson.blocks.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: N77Head(lesson.title)),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.hourglass_top, size: AppIconSize.hero, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 16),
              Text(l10n.generating, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(
                l10n.inProgress,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: _loadLesson,
                icon: const Icon(Icons.refresh),
                label: Text(l10n.retry),
              ),
            ],
          ),
        ),
      );
    }

    return PopScope(
      canPop: _elapsed == Duration.zero,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final l10n = AppLocalizations.of(context)!;
        final navigator = Navigator.of(context);
        final shouldPop = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.activeLessonTimer),
            content: Text(l10n.leaveAnyway),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l10n.leaveAnyway),
              ),
            ],
          ),
        );
        if (shouldPop == true && mounted) {
          navigator.pop();
        }
      },
      child: Scaffold(
      appBar: AppBar(
        title: N77Head(
          lesson.title,
          fact: widget.args.topicTitle == lesson.title
              ? null
              : widget.args.topicTitle,
        ),
        actions: [
          if (city != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: Text(
                formatTimer(_elapsed, l10n: l10n),
                style: N77Type.style(size: 17, color: city.textSoft),
              ),
            )
          else ...[IconButton(
            tooltip: l10n.lessonByCall,
            icon: const Icon(Icons.call_outlined),
            onPressed: () => _openTutorMode(byCall: true),
          ),
          Semantics(
            button: true,
            label: l10n.aiTutor,
            child: IconButton(
              icon: const Icon(Icons.smart_toy_outlined),
              tooltip: l10n.aiTutor,
              onPressed: _openTutorMode,
            ),
          ),
          ],
        ],
      ),
      body: FocusTraversalGroup(
        child: Column(
          children: [
            if (needsReview) _buildReviewBanner(context, l10n),
            Expanded(
              child: ListView.builder(
                padding: ResponsiveUtils.centeredPadding(
                  context,
                  ResponsiveUtils.listPadding(context),
                  ResponsiveUtils.flowMaxWidth,
                ),
                itemCount:
                    lesson.blocks.length +
                    ((_recap != null || _recapError) ? 1 : 0) +
                    (city != null ? 1 : 0),
                itemBuilder: (context, i) {
                  final hasRecapRow = _recap != null || _recapError;
                  // Whoever has read it all asks, and does not have to look
                  // for how at the foot of the page.
                  if (city != null &&
                      i == lesson.blocks.length + (hasRecapRow ? 1 : 0)) {
                    return _buildAsking(l10n);
                  }
                  if (i < lesson.blocks.length) {
                    final block = lesson.blocks[i];
                    final slideIndex = block.type == LessonBlockType.slide
                        ? slideBlocks.indexWhere((b) => b.id == block.id)
                        : -1;
                    // No outer Semantics label here: wrapping the card in
                    // Semantics(label: block.content) announced the raw
                    // content, including a quiz's hidden declared answer.
                    // The card's own (already sanitized) semantics are the
                    // single source of truth.
                    return _reading(city, LessonBlockCard(
                      key: ValueKey(block.id),
                      block: block,
                      answerState: _answerStates.putIfAbsent(
                        block.id,
                        LessonBlockAnswerState.new,
                      ),
                      allBlocks: slideBlocks.isEmpty ? null : slideBlocks,
                      blockIndex: slideIndex >= 0 ? slideIndex : null,
                      onStartTutor: _openTutorMode,
                      onAnswered: _onBlockAnswered,
                    ));
                  }
                  if (_recapError) {
                    return _LessonRecapUnavailableCard(
                      onRetry: () => _loadRecap(lesson.id),
                    );
                  }
                  return _LessonRecapCard(
                    recap: _recap!,
                    onPractice: _practiceFromRecap,
                  );
                },
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: city != null ? null : BottomAppBar(
        height: _bottomBarHeight(context),
        // The vertical inset comes from the bar height below, so the button
        // keeps its full height instead of being squeezed between two
        // paddings (issue #3436).
        padding: EdgeInsets.symmetric(
          horizontal: ResponsiveUtils.screenPadding(context).left,
        ),
        child: FocusTraversalGroup(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  formatTimer(_elapsed, l10n: l10n),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Semantics(
                button: true,
                label: l10n.aiTutor,
                child: FilledButton.icon(
                  onPressed: _openTutorMode,
                  icon: const Icon(Icons.smart_toy, size: AppIconSize.inline),
                  label: Text(l10n.aiTutor),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }
}

class _LessonRecapCard extends StatelessWidget {
  final LessonRecapModel recap;
  final VoidCallback? onPractice;

  const _LessonRecapCard({required this.recap, this.onPractice});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final localeName = l10n.localeName;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.summarize_outlined,
                    color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.lessonRecapTitle,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _RecapMetric(
                  label: l10n.recapAccuracy,
                  value: formatPercent(recap.accuracyPercent, localeName),
                ),
                _RecapMetric(
                  label: l10n.recapParticipation,
                  value: formatDecimal(
                    recap.participationMessages.toDouble(),
                    localeName,
                    maxFractionDigits: 0,
                  ),
                ),
                _RecapMetric(
                  label: l10n.recapConfidence,
                  value: formatDecimal(
                    recap.confidenceRating / 5.0,
                    localeName,
                    minFractionDigits: 1,
                    maxFractionDigits: 1,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (recap.summary.isNotEmpty) ...[
              Text(l10n.recapSummary,
                  style: theme.textTheme.labelLarge),
              const SizedBox(height: 4),
              Text(recap.summary, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 12),
            ],
            if (recap.topicsCovered.isNotEmpty) ...[
              _RecapList(label: l10n.recapTopicsCovered, items: recap.topicsCovered),
              const SizedBox(height: 12),
            ],
            if (recap.struggles.isNotEmpty) ...[
              _RecapList(label: l10n.recapStruggles, items: recap.struggles),
              const SizedBox(height: 12),
            ],
            if (recap.homework.isNotEmpty) ...[
              _RecapList(label: l10n.recapHomework, items: recap.homework),
            ],
            if (onPractice != null) ...[
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonalIcon(
                  style: AppTheme.tonalButtonStyle(context),
                  onPressed: onPractice,
                  icon: const Icon(Icons.quiz_outlined, size: AppIconSize.inline),
                  label: Text(l10n.recapPracticeCta),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Explicit state for a failed recap read: unlike "no recap exists" this is
/// retryable, so the student can tell a transient failure from an empty recap.
class _LessonRecapUnavailableCard extends StatelessWidget {
  final VoidCallback? onRetry;

  const _LessonRecapUnavailableCard({this.onRetry});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              Icons.summarize_outlined,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l10n.recapUnavailable,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            if (onRetry != null)
              TextButton(onPressed: onRetry, child: Text(l10n.retry)),
          ],
        ),
      ),
    );
  }
}

class _RecapMetric extends StatelessWidget {
  final String label;
  final String value;

  const _RecapMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: AppRadius.circularSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              )),
          const SizedBox(height: 2),
          Text(value, style: theme.textTheme.titleSmall),
        ],
      ),
    );
  }
}

class _RecapList extends StatelessWidget {
  final String label;
  final List<String> items;

  const _RecapList({required this.label, required this.items});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.labelLarge),
        const SizedBox(height: 4),
        ...items.map((item) => Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('• ',
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: theme.colorScheme.primary)),
                  Expanded(
                    child: Text(item, style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
            )),
      ],
    );
  }
}
