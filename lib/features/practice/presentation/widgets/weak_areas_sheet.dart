import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/core/widgets/sheet_header.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/practice/presentation/widgets/subject_selection_sheet.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

final _weakTopicsProvider =
    FutureProvider.autoDispose<Result<List<MasteryState>>>((ref) async {
      final id = ref.watch(studentIdServiceProvider).getStudentId();
      if (id.isFailure || (id.data ?? '').isEmpty) {
        return Result.failure('Missing student id');
      }
      final service = ref.watch(masteryGraphServiceProvider);
      final ready = await service.init();
      if (ready.isFailure) {
        return Result.failure(ready.error ?? 'Initialization failed');
      }
      return service.getWeakTopics(id.data!);
    });

/// Whether nothing was answered yet, so that nothing can be said about weak
/// areas either.
final _nothingAnsweredProvider = FutureProvider.autoDispose<bool>((ref) async {
  final weak = await ref.watch(_weakTopicsProvider.future);
  final id = ref.watch(studentIdServiceProvider).getStudentId().data;
  if (id == null || (weak.data?.isNotEmpty ?? true)) return false;
  final service = ref.watch(masteryGraphServiceProvider);
  return (await service.getAllTopicMastery(id)).data?.isEmpty ?? false;
});

/// Presents only the subjects that actually contain weak topics, each annotated
/// with a weak-topic count, so the student is guided to where they need
/// review most. Falls back to the [AppLocalizations.noWeakAreasFound] empty
/// state when no weak topics exist.
class WeakAreasSheet extends ConsumerWidget {
  final List<Subject> subjects;
  final void Function(Subject) onSubjectSelected;

  const WeakAreasSheet({
    super.key,
    required this.subjects,
    required this.onSubjectSelected,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    Widget failure(Object? error) {
      _logger.w('Could not load weak topics', error);
      return ErrorRetryWidget(
        message: l10n.weakAreasLoadFailed,
        onRetry: () => ref.invalidate(_weakTopicsProvider),
      );
    }

    return ref
        .watch(_weakTopicsProvider)
        .when(
          skipLoadingOnRefresh: false,
          loading: () => const LoadingIndicator(),
          error: (error, _) => failure(error),
          data: (result) => result.isFailure
              ? failure(result.error)
              : _buildContent(
                  context,
                  l10n,
                  result.data ?? const [],
                  unknown:
                      ref.watch(_nothingAnsweredProvider).valueOrNull ?? false,
                ),
        );
  }

  static final Logger _logger = const Logger('WeakAreasSheet');

  Widget _buildContent(
    BuildContext context,
    AppLocalizations l10n,
    List<MasteryState> weakTopics, {
    required bool unknown,
  }) {
    final weakBySubject = <String, int>{};
    for (final topic in weakTopics) {
      var owners = subjects.where((s) => s.id == topic.subjectId);
      // Older records carry no usable subject id (#3802).
      if (owners.isEmpty) {
        owners = subjects.where((s) => s.topicIds.contains(topic.topicId));
      }
      for (final subject in owners) {
        weakBySubject[subject.id] = (weakBySubject[subject.id] ?? 0) + 1;
      }
    }

    final weakSubjects = subjects
        .where((subject) => weakBySubject.containsKey(subject.id))
        .toList();

    if (weakSubjects.isEmpty) {
      return _buildEmptyState(context, l10n, unknown: unknown);
    }

    return SubjectSelectionSheet(
      title: l10n.weakAreas,
      subjects: weakSubjects,
      onSubjectSelected: onSubjectSelected,
      subtitleBuilder: (subject) =>
          l10n.weakTopicsCount(weakBySubject[subject.id]!),
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    AppLocalizations l10n, {
    required bool unknown,
  }) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: ResponsiveUtils.sheetPadding(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SheetHeader(title: l10n.weakAreas),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  unknown ? Icons.info_outline : Icons.check_circle,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    unknown ? l10n.noAnswersForWeakAreas : l10n.noWeakAreasFound,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static Future<void> show(
    BuildContext context, {
    required List<Subject> subjects,
    required void Function(Subject) onSubjectSelected,
  }) {
    return showModalBottomSheet(
      context: context,
      shape: AppTheme.bottomSheetShape,
      builder: (_) => WeakAreasSheet(
        subjects: subjects,
        onSubjectSelected: onSubjectSelected,
      ),
    );
  }
}
