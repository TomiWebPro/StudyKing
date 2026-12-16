import 'package:flutter/material.dart';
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

final _logger = const Logger('SubjectLessonsTab');

class SubjectLessonsTab extends ConsumerWidget {
  final String subjectId;
  final LessonRepository? lessonRepository;

  const SubjectLessonsTab({
    super.key,
    required this.subjectId,
    this.lessonRepository,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final lessonRepo =
        (lessonRepository ?? ref.read(lessonRepositoryProvider))!;

    Future<List<Lesson>> loadLessons() async {
      try {
        final lessonsResult = await lessonRepo.getAll();
        final lessons = lessonsResult.data ?? [];
        return lessons.where((l) => l.subjectId == subjectId).toList();
      } catch (e) {
        _logger.w('Failed to load subject lessons', e);
        return [];
      }
    }

    // The lesson title is not the topic title: LessonDetailScreen forwards
    // this to the tutor (greeting and persisted TutorSession.topicTitle), so
    // resolve the real topic the lesson belongs to (#2598).
    Future<void> openLesson(Lesson lesson) async {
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
      if (!context.mounted) return;
      Navigator.pushNamed(
        context,
        AppRoutes.lessonDetail,
        arguments: LessonDetailArgs(
          lessonId: lesson.id,
          topicId: lesson.topicId,
          topicTitle: topicTitle,
          subjectId: subjectId,
        ),
      );
    }

    return FutureBuilder<List<Lesson>>(
      future: loadLessons(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingIndicator();
        }

        final subjectLessons = snapshot.data ?? [];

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
                onTap: () => openLesson(lesson),
              ),
            );
          },
        );
      },
    );
  }
}
