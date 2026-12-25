import 'package:flutter/material.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/lessons/providers/lesson_providers.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/widgets.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class SubjectLessonsTab extends ConsumerStatefulWidget {
  final String subjectId;
  final LessonRepository? lessonRepository;

  const SubjectLessonsTab({
    super.key,
    required this.subjectId,
    this.lessonRepository,
  });

  @override
  ConsumerState<SubjectLessonsTab> createState() => _SubjectLessonsTabState();
}

class _SubjectLessonsTabState extends ConsumerState<SubjectLessonsTab> {
  static final Logger _logger = const Logger('SubjectLessonsTab');

  /// The lessons read is cached per (subjectId, repository): a plain parent
  /// rebuild (locale/theme change, tab switch, ...) must not start another
  /// Hive read and flash the FutureBuilder back to loading (#1787).
  ///
  /// The read result is kept as a [Result] so a failed read can be rendered
  /// as an error state instead of the "No lessons yet" empty state (#3819).
  late Future<Result<List<Lesson>>> _lessonsFuture;

  @override
  void initState() {
    super.initState();
    _lessonsFuture = _loadLessons();
  }

  @override
  void didUpdateWidget(covariant SubjectLessonsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.subjectId != widget.subjectId ||
        oldWidget.lessonRepository != widget.lessonRepository) {
      _lessonsFuture = _loadLessons();
    }
  }

  /// Opens the lesson detail for [lesson] with the real topic title (#2598):
  /// the lesson title is not the topic title, and LessonDetailScreen forwards
  /// it to the tutor (greeting and persisted TutorSession.topicTitle).
  Future<void> _openLesson(Lesson lesson) async {
    var topicTitle = lesson.title;
    try {
      final topicResult =
          await ref.read(topicRepositoryProvider).get(lesson.topicId);
      if (topicResult.isFailure) {
        _logger.w(
          'Failed to resolve topic ${lesson.topicId} for lesson ${lesson.id}',
          topicResult.error,
        );
      } else if (topicResult.data != null) {
        topicTitle = topicResult.data!.title;
      }
    } catch (e) {
      _logger.w(
        'Failed to resolve topic ${lesson.topicId} for lesson ${lesson.id}',
        e,
      );
    }
    if (!mounted) return;
    await Navigator.pushNamed(
      context,
      AppRoutes.lessonDetail,
      arguments: LessonDetailArgs(
        lessonId: lesson.id,
        topicId: lesson.topicId,
        topicTitle: topicTitle,
        subjectId: widget.subjectId,
      ),
    );
    // Lessons created or approved from the detail/tutor flow must appear on
    // return without rebuilding the whole tab (#3819).
    if (mounted) {
      _reloadLessons();
    }
  }

  Future<Result<List<Lesson>>> _loadLessons() async {
    try {
      final LessonRepository lessonRepo =
          widget.lessonRepository ?? ref.read(lessonRepositoryProvider);
      // Read only this subject's lessons instead of pulling the whole box
      // and filtering client-side.
      final lessonsResult = await lessonRepo.getBySubject(widget.subjectId);
      if (lessonsResult.isFailure) {
        _logger.w('Failed to load subject lessons: ${lessonsResult.error}');
      }
      return lessonsResult;
    } catch (e) {
      _logger.w('Failed to load subject lessons', e);
      return Result.failure(e.toString());
    }
  }

  void _reloadLessons() {
    setState(() {
      _lessonsFuture = _loadLessons();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return FutureBuilder<Result<List<Lesson>>>(
      future: _lessonsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingIndicator();
        }

        final lessonsResult = snapshot.data;
        if (lessonsResult == null || lessonsResult.isFailure) {
          return ErrorRetryWidget(
            message: l10n.somethingWentWrong,
            retryLabel: l10n.retry,
            onRetry: _reloadLessons,
          );
        }

        final subjectLessons = lessonsResult.data ?? [];

        if (subjectLessons.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.book_outlined,
                  size: 64,
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.noLessonsYet,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.startLearningByCreatingTopics,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          itemCount: subjectLessons.length,
          itemBuilder: (context, index) {
            final lesson = subjectLessons[index];
            return Card(
              margin: EdgeInsets.only(
                bottom: ResponsiveUtils.verticalSpacing(context) * 0.75,
              ),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: Theme.of(
                    context,
                  ).primaryColor.withValues(alpha: 0.1),
                  child: Icon(
                    Icons.book,
                    color: Theme.of(context).primaryColor,
                  ),
                ),
                title: Text(
                  lesson.title,
                  style: const TextStyle(fontWeight: AppWeight.title),
                ),
                subtitle: Text(
                  l10n.blocksCount(lesson.blocks.length),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                trailing: DirectionalChevron(),
                onTap: () => _openLesson(lesson),
              ),
            );
          },
        );
      },
    );
  }
}
