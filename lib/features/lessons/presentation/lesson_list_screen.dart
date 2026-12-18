// ignore_for_file: discarded_futures, unawaited_futures
import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import '../../../core/data/models/session_model.dart';
import '../../../core/routes/app_router.dart';
import '../../../l10n/generated/app_localizations.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdProvider, studentIdValueProvider;
import '../../../core/utils/logger.dart';
import '../../../core/utils/responsive.dart';
import '../../../core/widgets/widgets.dart';
import '../../lessons/providers/lesson_providers.dart';
import '../../sessions/providers/session_providers.dart';
import 'widgets/lesson_list_item.dart';

class LessonListScreen extends ConsumerStatefulWidget {
  final LessonListArgs args;

  const LessonListScreen({super.key, required this.args});

  @override
  ConsumerState<LessonListScreen> createState() => _LessonListScreenState();
}

class _LessonListScreenState extends ConsumerState<LessonListScreen> {
  static final _logger = const Logger('LessonListScreen');
  List<Lesson> _lessons = [];
  final Map<String, LessonStatusDisplay> _statusCache = {};
  bool _isLoading = true;
  bool _loadFailed = false;
  bool _isRetrying = false;
  bool _statusLoadFailed = false;

  @override
  void initState() {
    super.initState();
    _loadLessons();
    _loadTutorSessionStatuses();
  }

  Future<void> _loadLessons() async {
    final retrying = _loadFailed;
    if (retrying) {
      setState(() => _isRetrying = true);
    }
    try {
      final repo = ref.read(lessonRepositoryProvider);
      final allResult = await repo.getAll();
      if (!mounted) return;
      if (allResult.isFailure) {
        _logger.w('Failed to load lessons', allResult.error);
        setState(() {
          _loadFailed = true;
          _isLoading = false;
        });
        return;
      }
      final all = allResult.data ?? [];
      if (!mounted) return;
      setState(() {
        _lessons = all.where((l) => l.topicId == widget.args.topicId).toList();
        _loadFailed = false;
        _isLoading = false;
      });
    } catch (e) {
      _logger.w('Failed to load lessons', e);
      if (!mounted) return;
      setState(() {
        _loadFailed = true;
        _isLoading = false;
      });
    } finally {
      if (retrying && mounted) {
        setState(() => _isRetrying = false);
      }
    }
  }

  Future<void> _loadTutorSessionStatuses() async {
    try {
      final repo = ref.read(sessionRepositoryProvider);
      // studentIdValueProvider is '' until the async load resolves on a
      // fresh launch; await the future so the first action is attributed
      // to the real student id, never '' (#765).
      var studentId = ref.read(studentIdValueProvider);
      if (studentId.isEmpty) {
        studentId = await ref.read(studentIdProvider.future);
      }
      final result = await repo.getByStudent(studentId);
      if (result.isFailure) {
        _logger.w('Failed to load tutor session statuses', result.error);
        if (!mounted) return;
        setState(() {
          _statusLoadFailed = true;
        });
        return;
      }
      final sessions = result.data ?? [];
      if (!mounted) return;
      setState(() {
        _statusLoadFailed = false;
        _statusCache.clear();
        for (final session in sessions) {
          final LessonStatusDisplay? status;
          if (session.completed) {
            status = LessonStatusDisplay.completed;
          } else if (session.type == SessionType.tutoring &&
              !session.completed &&
              session.endTime == null) {
            status = LessonStatusDisplay.inProgress;
          } else {
            continue;
          }
          // Key by the lesson ids the session actually covered. `topicId` is a
          // topic id and never matches a lesson's own id, so a topic-keyed cache
          // is always empty at read time.
          for (final lessonId in session.lessonIds) {
            _statusCache[lessonId] = status;
          }
        }
      });
    } catch (e) {
      _logger.w('Failed to load tutor session statuses', e);
      if (!mounted) return;
      setState(() {
        _statusLoadFailed = true;
      });
    }
  }

  static const int _defaultDurationMinutes =
      Timeouts.defaultLessonDurationMinutes;

  /// Re-runs both one-shot loads so approvals/completions, tutor-session
  /// statuses and newly generated lessons made in a pushed screen show on
  /// return instead of the stale [initState] snapshot (#2346). Failures keep
  /// the existing surfacing: lessons failures show the error-retry screen
  /// and status failures show the inline retry banner, never a silent
  /// empty/no-status list.
  Future<void> _reloadAfterReturn() async {
    await _loadLessons();
    if (!mounted) return;
    await _loadTutorSessionStatuses();
  }

  Future<void> _openTutorMode() async {
    if (!mounted) return;
    await Navigator.pushNamed(
      context,
      AppRoutes.tutor,
      arguments: TutorArgs(
        topicId: widget.args.topicId,
        topicTitle: widget.args.topicTitle,
        subjectId: widget.args.subjectId ?? '',
        durationMinutes: _defaultDurationMinutes,
      ),
    );
    if (!mounted) return;
    await _reloadAfterReturn();
  }

  Future<void> _openLessonDetail(Lesson lesson) async {
    await Navigator.pushNamed(
      context,
      AppRoutes.lessonDetail,
      arguments: LessonDetailArgs(
        lessonId: lesson.id,
        topicId: widget.args.topicId,
        topicTitle: widget.args.topicTitle,
        subjectId: widget.args.subjectId ?? '',
      ),
    );
    if (!mounted) return;
    await _reloadAfterReturn();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (_isLoading) {
      return Scaffold(
        appBar: ScreenAppBar(
          toolbarHeight: ScreenAppBar.heightFor(context),
          title: Text(widget.args.topicTitle),
        ),
        body: const LessonListLoading(),
      );
    }
    if (_loadFailed) {
      return Scaffold(
        appBar: ScreenAppBar(
          toolbarHeight: ScreenAppBar.heightFor(context),
          title: Text(widget.args.topicTitle),
        ),
        body: ErrorRetryWidget(
          title: l10n.lessonsLoadFailed,
          retrying: _isRetrying,
          onRetry: _loadLessons,
        ),
      );
    }
    if (_lessons.isEmpty) {
      return Scaffold(
        appBar: ScreenAppBar(
          toolbarHeight: ScreenAppBar.heightFor(context),
          title: Text(widget.args.topicTitle),
        ),
        body: EmptyStateWidget(
          icon: Icons.school_outlined,
          title: l10n.noLessonsYet,
          actionLabel: l10n.startAiTutoring,
          onAction: () => _openTutorMode(),
        ),
      );
    }
    return Scaffold(
      appBar: ScreenAppBar(
        toolbarHeight: ScreenAppBar.heightFor(context),
        title: Text(widget.args.topicTitle),
        commands: [
          AppBarAction(
            Icons.smart_toy_outlined,
            l10n.startAiTutoring,
            () => _openTutorMode(),
            primary: true,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_statusLoadFailed)
            Padding(
              padding: ResponsiveUtils.centeredPadding(
                context,
                ResponsiveUtils.listPadding(context),
                ResponsiveUtils.flowMaxWidth,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(l10n.lessonStatusesLoadFailed)),
                  TextButton(
                    onPressed: _loadTutorSessionStatuses,
                    child: Text(l10n.retry),
                  ),
                ],
              ),
            ),
          Expanded(
            child: ListView.builder(
              padding: ResponsiveUtils.centeredPadding(
                context,
                ResponsiveUtils.listPadding(context),
                ResponsiveUtils.flowMaxWidth,
              ),
              itemCount: _lessons.length,
              itemBuilder: (context, index) {
                final l = _lessons[index];
                final status = _statusCache[l.id];
                return Semantics(
                  label: l.title,
                  child: LessonListItem(
                    lesson: l,
                    topicTitle: widget.args.topicTitle,
                    subjectId: widget.args.subjectId,
                    topicId: widget.args.topicId,
                    status: status,
                    onTap: () => _openLessonDetail(l),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class LessonListLoading extends StatelessWidget {
  const LessonListLoading({super.key});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: ResponsiveUtils.centeredPadding(
      context,
      ResponsiveUtils.listPadding(context),
      ResponsiveUtils.flowMaxWidth,
    ),
    child: CardListSkeleton(
      heights: List.filled(6, LessonListItem.rowHeight),
      spacing: ResponsiveUtils.verticalSpacing(context),
    ),
  );
}
