// ignore_for_file: discarded_futures, unawaited_futures
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/r99/r99_press.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/core/widgets/loading_screen.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart'
    show contentPipelineProvider, sourceArtifactServiceProvider;
import 'package:studyking/features/ingestion/services/source_artifact_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show questionRepositoryProvider, sourceRepositoryProvider;
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/core/utils/label_helpers.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class ContentLibraryScreen extends ConsumerStatefulWidget {
  final String? preselectedSubjectId;

  const ContentLibraryScreen({
    super.key,
    this.preselectedSubjectId,
  });

  @override
  ConsumerState<ContentLibraryScreen> createState() => _ContentLibraryScreenState();
}

class _ContentLibraryScreenState extends ConsumerState<ContentLibraryScreen> {
  static final Logger _logger = const Logger('ContentLibraryScreen');
  late final SourceRepository _sourceRepo;
  late final QuestionRepository _questionRepo;
  late final SourceArtifactService _artifactService;
  List<Source> _sources = [];
  List<Subject> _subjects = [];
  bool _isLoading = true;
  bool _loadFailed = false;

  /// Questions deleted together with a source, keyed by source id, so the
  /// Undo snackbar can recreate them instead of restoring a source that
  /// still references a destroyed question bank.
  final Map<String, List<Question>> _deletedQuestionsBySourceId = {};

  /// Generated learning materials deleted with a source, keyed by source id,
  /// so Undo can restore them together with the source (#1201).
  final Map<String, GeneratedArtifacts> _deletedArtifactsBySourceId = {};

  String _subjectFilter = '';
  Set<String> _typeFilters = {};
  Set<String> _statusFilters = {};
  SortField _sortField = SortField.uploadDate;
  bool _sortAscending = false;

  @override
  void initState() {
    super.initState();
    _sourceRepo = ref.read(sourceRepositoryProvider);
    _questionRepo = ref.read(questionRepositoryProvider);
    _artifactService = ref.read(sourceArtifactServiceProvider);
    // Seed the visible subject filter from the route argument so the chip
    // shows the subject actually filtered on and clearing it restores every
    // source instead of intersecting two hidden constraints (#1957).
    _subjectFilter = widget.preselectedSubjectId ?? '';
    _load();
  }

  @override
  void dispose() {
    super.dispose();
  }

  /// Awaits the pushed route and reloads on return so deletes, uploads and
  /// reprocessing done in the pushed screen are reflected instead of the
  /// stale rows loaded once in [initState] (#2339). A failed reload keeps
  /// [_load]'s existing behaviour: it logs and surfaces the error-retry
  /// state rather than masquerading as an empty library.
  Future<void> _openSourceDetail(String sourceId) async {
    await Navigator.pushNamed(
      context,
      AppRoutes.sourceDetail,
      arguments: sourceId,
    );
    if (!mounted) return;
    await _load();
  }

  Future<void> _openUpload() async {
    await Navigator.pushNamed(context, AppRoutes.upload);
    if (!mounted) return;
    await _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _loadFailed = false;
    });
    try {
      final subjectsRepo = ref.read(subjectRepositoryProvider);
      final failedInits = [
        ('sources', await _sourceRepo.init()),
        ('questions', await _questionRepo.init()),
        ('subjects', await subjectsRepo.init()),
      ].where((entry) => entry.$2.isFailure).toList();
      if (failedInits.isNotEmpty) {
        for (final entry in failedInits) {
          _logger.w('Failed to open ${entry.$1} box: ${entry.$2.error}');
        }
        if (mounted) {
          setState(() {
            _loadFailed = true;
            _isLoading = false;
          });
        }
        return;
      }
      final subjectsResult = await subjectsRepo.getAll();
      final sourcesResult = await _sourceRepo.getAll();
      // Repository.getAll reports Hive failures as Result.failure instead of
      // throwing, so the catch below never runs for a failed read. Branch on
      // the Result so a failed sources load shows ErrorRetryWidget instead
      // of the empty state.
      if (sourcesResult.isFailure) {
        _logger.w('Failed to load sources: ${sourcesResult.error}');
        if (mounted) {
          setState(() {
            _loadFailed = true;
            _isLoading = false;
          });
        }
        return;
      }
      // Subjects are best-effort: the list stays usable (without subject
      // names/filter entries) when only the subjects load fails.
      if (subjectsResult.isFailure) {
        _logger.w('Failed to load subjects: ${subjectsResult.error}');
      }
      if (mounted) {
        setState(() {
          _sources = sourcesResult.data ?? [];
          _subjects = subjectsResult.data ?? [];
          _isLoading = false;
        });
      }
    } catch (e) {
      _logger.w('Failed to load sources', e);
      if (mounted) {
        setState(() {
          _loadFailed = true;
          _isLoading = false;
        });
      }
    }
  }

  String? _subjectName(String subjectId) {
    if (subjectId.isEmpty) return null;
    return _subjects.where((s) => s.id == subjectId).firstOrNull?.name;
  }

  IconData _typeIcon(SourceType type) {
    switch (type) {
      case SourceType.pdf:
        return Icons.picture_as_pdf;
      case SourceType.syllabus:
        return Icons.menu_book;
      case SourceType.textbook:
        return Icons.book;
      case SourceType.video:
        return Icons.video_library;
      case SourceType.lectureNotes:
        return Icons.note;
      case SourceType.externalResource:
        return Icons.article;
      case SourceType.image:
        return Icons.image;
      case SourceType.webPage:
        return Icons.language;
      case SourceType.audio:
        return Icons.headphones;
      case SourceType.document:
        return Icons.description;
    }
  }

  Color _statusColor(ProcessingStatus status, BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    switch (status) {
      case ProcessingStatus.completed:
        return cs.primary;
      case ProcessingStatus.failed:
        return cs.error;
      case ProcessingStatus.pending:
      case ProcessingStatus.extracting:
      case ProcessingStatus.classifying:
      case ProcessingStatus.summarizing:
      case ProcessingStatus.generatingQuestions:
      case ProcessingStatus.generatingFlashcards:
      case ProcessingStatus.validating:
        return cs.tertiary;
    }
  }

  List<Source> get _filteredSources {
    var result = _sources.where((s) {
      // The route's preselected subject is seeded into [_subjectFilter] on
      // init, so one visible constraint drives the filtering (#1957).
      if (_subjectFilter.isNotEmpty && s.subjectId != _subjectFilter) return false;
      if (_typeFilters.isNotEmpty && !_typeFilters.contains(s.type.name)) return false;
      if (_statusFilters.isNotEmpty && !_statusFilters.contains(s.statusEnum.name)) return false;
      return true;
    }).toList();

    result.sort((a, b) {
      int cmp;
      switch (_sortField) {
        case SortField.title:
          cmp = a.title.compareTo(b.title);
        case SortField.uploadDate:
          // Ids are only approximately chronological (src_<millis>_<n>)
          // and arbitrary for imported sources, so sort on the real
          // timestamp with the id as a deterministic tiebreaker (#1395).
          // A missing createdAt sorts as the oldest possible upload.
          final aCreated =
              a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final bCreated =
              b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          cmp = aCreated.compareTo(bCreated);
          if (cmp == 0) cmp = a.id.compareTo(b.id);
        case SortField.status:
          cmp = a.processingStatus.compareTo(b.processingStatus);
        case SortField.type:
          cmp = a.type.index.compareTo(b.type.index);
      }
      return _sortAscending ? cmp : -cmp;
    });

    return result;
  }

  /// Single confirmation + delete for a swipe.
  ///
  /// Used as the tile's `confirmDismiss`: shows the only delete dialog,
  /// deletes any opted-in questions, then deletes the source. Returns
  /// `true` only when the source delete succeeded, so the Dismissible
  /// animates out and `onDismissed` can synchronously remove the row.
  /// Cancelling or a failed delete returns `false`: the row snaps back,
  /// stays in `_sources`, and no dismissed-Dismissible assertion can fire.
  Future<bool> _confirmAndDeleteSource(Source source) async {
    final l10n = AppLocalizations.of(context)!;
    final deleteQuestions = source.generatedQuestionIds.isNotEmpty;
    bool alsoDeleteQuestions = false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInnerState) => AlertDialog(
          title: Text(l10n.deleteSourceTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.deleteSourceBody),
              if (source.generatedLessonIds.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(l10n.deleteSourceLessonsNotice),
              ],
              if (deleteQuestions) ...[
                const SizedBox(height: 12),
                CheckboxListTile(
                  title: Text(l10n.alsoDeleteQuestions),
                  value: alsoDeleteQuestions,
                  onChanged: (v) => setInnerState(() => alsoDeleteQuestions = v ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.cancel),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: R99Press.on(ctx, ElevatedButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
                foregroundColor: Theme.of(ctx).colorScheme.onError,
              )),
              child: Text(l10n.delete),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return false;

    try {
      // Snapshot the questions before deleting anything so Undo can
      // recreate them. A failed snapshot leaves that question untouched
      // (skipped below) rather than deleting it unrecoverably.
      final questionsToDelete = <Question>[];
      if (alsoDeleteQuestions) {
        for (final qId in source.generatedQuestionIds) {
          try {
            final getResult = await _questionRepo.get(qId);
            if (getResult.isFailure) {
              _logger.w('Failed to load question $qId before delete',
                  getResult.error);
              continue;
            }
            final question = getResult.data;
            if (question != null) questionsToDelete.add(question);
          } catch (e) {
            _logger.w('Failed to load question $qId before delete', e);
          }
        }
      }

      // Cancel the in-flight pipeline run that owns this source (the shared
      // singleton also backs bulk ingestion) so it cannot re-save this source
      // by id after the delete and resurrect the deleted record (#2602).
      // Scoped to this source's run: an unrelated run processing another
      // source must keep going (#484). Mirrors the SourceDetailScreen flow.
      try {
        ref.read(contentPipelineProvider).cancelForSource(source.id);
      } catch (e) {
        _logger.w(
            'Failed to cancel pipeline before deleting source ${source.id}', e);
      }

      // Snapshot the generated learning materials too so Undo can restore
      // them (#1201). A failed snapshot must not block the source delete.
      final artifactsResult = await _artifactService.snapshotForSource(
        source.id,
        lessonIds: source.generatedLessonIds,
      );
      final artifacts = artifactsResult.isSuccess
        ? artifactsResult.data!
        : const GeneratedArtifacts();
      if (artifactsResult.isFailure) {
        _logger.w('Failed to snapshot generated artifacts for ${source.id}',
            artifactsResult.error);
      }

      // Delete the source FIRST: if this fails the row stays and its
      // questions must not already be destroyed.
      final result = await _sourceRepo.delete(source.id);
      if (result.isFailure) {
        _logger.w('Failed to delete source ${source.id}: ${result.error}');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.somethingWentWrong),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
        return false;
      }

      if (alsoDeleteQuestions) {
        var failedQuestionDeletes = 0;
        final deletedQuestions = <Question>[];
        for (final question in questionsToDelete) {
          try {
            final deleteResult = await _questionRepo.delete(question.id);
            if (deleteResult.isFailure) {
              failedQuestionDeletes++;
              _logger.w('Failed to delete question ${question.id}',
                  deleteResult.error);
            } else {
              deletedQuestions.add(question);
            }
          } catch (e) {
            failedQuestionDeletes++;
            _logger.w('Failed to delete question ${question.id}', e);
          }
        }
        // Only questions actually destroyed are stashed for Undo.
        if (deletedQuestions.isNotEmpty) {
          _deletedQuestionsBySourceId[source.id] = deletedQuestions;
        }
        if (failedQuestionDeletes > 0 && mounted) {
          // Repository.delete reports write failures as Result.failure (it
          // does not throw), so the checked result — not an exception —
          // is the realistic failure path.
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.somethingWentWrong),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
      }
      // #1201: generated flashcards/study guides/concept maps must not
      // outlive the source they were generated from.
      final artifactsDeleted =
          await _artifactService.deleteForSource(
        source.id,
        lessonIds: source.generatedLessonIds,
      );
      if (artifactsDeleted.isFailure) {
        _logger.w('Failed to delete generated artifacts for ${source.id}',
            artifactsDeleted.error);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.somethingWentWrong),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
      } else if (!artifacts.isEmpty && mounted) {
        _deletedArtifactsBySourceId[source.id] = artifacts;
      }
      return true;
    } catch (e) {
      _logger.w('Failed to delete source ${source.id}', e);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.somethingWentWrong),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
      return false;
    }
  }

  /// Removes the row after a successful swipe dismissal (the repository
  /// delete already succeeded in [_confirmAndDeleteSource]) and offers Undo.
  void _handleSourceDismissed(Source source) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _sources.removeWhere((s) => s.id == source.id);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.sourceDeleted),
        action: SnackBarAction(
          label: l10n.undo,
          onPressed: () async {
            // The pipeline (or another writer) may have re-created this
            // source after the delete; never overwrite the live record with
            // the deletion snapshot (#2602).
            final existingResult = await _sourceRepo.get(source.id);
            if (existingResult.isFailure) {
              _logger.w('Failed to check source ${source.id} before undo',
                  existingResult.error);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(l10n.somethingWentWrong)),
                );
              }
              return;
            }
            if (existingResult.data != null) {
              _logger.w(
                  'Undo skipped: source ${source.id} was re-created after delete');
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(l10n.undoSkippedSourceExists)),
                );
              }
              return;
            }

            final deletedQuestions =
                _deletedQuestionsBySourceId[source.id] ?? const <Question>[];
            // Recreate the questions first so a restored source never
            // references a destroyed bank. Only ids actually restored
            // stay referenced if some recreates fail.
            final restoredIds = <String>{};
            var restoreFailed = false;
            for (final question in deletedQuestions) {
              try {
                final recreateQuestion =
                    await _questionRepo.create(question);
                if (recreateQuestion.isFailure) {
                  restoreFailed = true;
                  _logger.w('Failed to restore deleted question '
                      '${question.id}', recreateQuestion.error);
                } else {
                  restoredIds.add(question.id);
                }
              } catch (e) {
                restoreFailed = true;
                _logger.w('Failed to restore deleted question '
                    '${question.id}', e);
              }
            }
            final deletedIds = deletedQuestions.map((q) => q.id).toSet();
            final keptIds = <String>{
              ...restoredIds,
              // Ids never deleted (snapshot read or delete failed) still
              // reference live questions and must stay linked (#2237).
              ...source.generatedQuestionIds.where((id) => !deletedIds.contains(id)),
            };
            final sourceToRestore = restoreFailed
                ? source.copyWith(
                    generatedQuestionIds: source.generatedQuestionIds
                        .where(keptIds.contains)
                        .toList(),
                  )
                : source;
            final recreateResult = await _sourceRepo.create(sourceToRestore);
            if (recreateResult.isFailure) {
              _logger.w('Failed to restore deleted source ${source.id}', recreateResult.error);
              // Best effort: do not leave restored questions orphaned
              // behind a source that could not be restored.
              for (final question in deletedQuestions) {
                if (!restoredIds.contains(question.id)) continue;
                try {
                  final cleanup = await _questionRepo.delete(question.id);
                  if (cleanup.isFailure) {
                    _logger.w('Failed to clean up question ${question.id} '
                        'after source restore failure', cleanup.error);
                  }
                } catch (e) {
                  _logger.w('Failed to clean up question ${question.id} '
                      'after source restore failure', e);
                }
              }
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(l10n.somethingWentWrong)),
                );
              }
              return;
            }
            _deletedQuestionsBySourceId.remove(source.id);
            // #1201: restore the learning materials deleted with the source.
            final deletedArtifacts =
                _deletedArtifactsBySourceId.remove(source.id);
            if (deletedArtifacts != null && !deletedArtifacts.isEmpty) {
              final restoredArtifacts =
                  await _artifactService.restore(deletedArtifacts);
              if (restoredArtifacts.isFailure) {
                _logger.w(
                    'Failed to restore generated artifacts for ${source.id}',
                    restoredArtifacts.error);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.somethingWentWrong)),
                  );
                }
              }
            }
            if (mounted) {
              setState(() {
                _sources.add(sourceToRestore);
              });
            }
          },
        ),
      ),
    );
  }

  /// Empty-state body inside the [RefreshIndicator], so the pull gesture
  /// works even when nothing (or nothing matching) is listed (#2236).
  /// Distinguishes a truly empty library (upload CTA) from a filter that
  /// matches nothing (clear-filters action) (#1959).
  Widget _buildEmptyState(AppLocalizations l10n, ThemeData theme) {
    final filteredEmpty = _sources.isNotEmpty;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  filteredEmpty ? Icons.search_off : Icons.folder_open,
                  size: 64,
                  color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                ),
                const SizedBox(height: 16),
                Text(
                  filteredEmpty ? l10n.noSourcesMatchFilters : l10n.noSourcesAvailable,
                  style: theme.textTheme.bodyLarge,
                ),
                const SizedBox(height: 8),
                if (filteredEmpty)
                  TextButton.icon(
                    icon: const Icon(Icons.filter_alt_off),
                    label: Text(l10n.clearFilters),
                    onPressed: _clearFilters,
                  )
                else
                  ElevatedButton.icon(
                    icon: const Icon(Icons.cloud_upload),
                    label: Text(l10n.uploadMaterials),
                    onPressed: () => _openUpload(),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _clearFilters() {
    setState(() {
      _subjectFilter = '';
      _typeFilters = {};
      _statusFilters = {};
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final filteredSources = _filteredSources;

    return Scaffold(
      appBar: AppBar(
        title: N77Head(
          l10n.contentLibrary,
          fact: _isLoading || _loadFailed
              ? null
              : l10n.sourcesCount(filteredSources.length),
        ),
        actions: [
          IconButton(
            icon: Icon(_sortAscending ? Icons.arrow_upward : Icons.arrow_downward),
            tooltip: l10n.sortOrder,
            onPressed: () => setState(() => _sortAscending = !_sortAscending),
          ),
          PopupMenuButton<SortField>(
            icon: const Icon(Icons.sort),
            tooltip: l10n.sortBy,
            onSelected: (field) => setState(() => _sortField = field),
            itemBuilder: (_) => [
              PopupMenuItem(value: SortField.uploadDate, child: Text(l10n.date)),
              PopupMenuItem(value: SortField.title, child: Text(l10n.title)),
              PopupMenuItem(value: SortField.status, child: Text(l10n.status)),
              PopupMenuItem(value: SortField.type, child: Text(l10n.type)),
            ],
          ),
        ],
      ),
      body: _isLoading
          ? const LoadingScreen()
          : _loadFailed
              ? ErrorRetryWidget(message: l10n.somethingWentWrong, onRetry: _load)
              : Column(
                  children: [
                    _buildFilterBar(l10n),
                    const Divider(height: 1),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: _load,
                        child: filteredSources.isEmpty
                            ? _buildEmptyState(l10n, theme)
                            : ListView.builder(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: ResponsiveUtils.listPadding(context),
                                itemCount: filteredSources.length,
                                itemBuilder: (context, index) {
                                  final source = filteredSources[index];
                                  final subjectName = _subjectName(source.subjectId);
                                  return _SourceListTile(
                                    source: source,
                                    subjectName: subjectName,
                                    typeIcon: _typeIcon(source.type),
                                    statusColor: _statusColor(source.statusEnum, context),
                                    statusLabel: processingStatusLabel(source.statusEnum, l10n),
                                    onTap: () => _openSourceDetail(source.id),
                                    onReprocess: () => _openSourceDetail(source.id),
                                    onConfirmDismiss: () => _confirmAndDeleteSource(source),
                                    onDismissed: () => _handleSourceDismissed(source),
                                  );
                                },
                              ),
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _buildFilterBar(AppLocalizations l10n) {
    final city = N77Style.maybeOf(context) != null;
    final margin = city ? ResponsiveUtils.screenPadding(context).left : 16.0;
    return Container(
      padding: EdgeInsetsDirectional.only(start: margin, top: 8, end: margin, bottom: 8),
      // Under the title, as everything on such a page.
      alignment: city ? AlignmentDirectional.centerStart : null,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const AlwaysScrollableScrollPhysics(),
        child: Row(
          children: [
            _filterChip(
              label: _subjectFilter.isEmpty ? l10n.allSubjects : _subjectName(_subjectFilter) ?? _subjectFilter,
              selected: _subjectFilter.isNotEmpty,
              onSelected: () => _showSubjectFilter(l10n),
              onClear: _subjectFilter.isNotEmpty ? () => setState(() => _subjectFilter = '') : null,
            ),
            const SizedBox(width: 8),
            _filterChip(
              label: _typeFilters.isEmpty
                  ? l10n.allTypes
                  : '${_typeFilters.length} ${l10n.selected}',
              selected: _typeFilters.isNotEmpty,
              onSelected: () => _showTypeFilter(l10n),
              onClear: _typeFilters.isNotEmpty ? () => setState(() => _typeFilters = {}) : null,
            ),
            const SizedBox(width: 8),
            _filterChip(
              label: _statusFilters.isEmpty
                  ? l10n.allStatuses
                  : '${_statusFilters.length} ${l10n.selected}',
              selected: _statusFilters.isNotEmpty,
              onSelected: () => _showStatusFilter(l10n),
              onClear: _statusFilters.isNotEmpty ? () => setState(() => _statusFilters = {}) : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip({
    required String label,
    required bool selected,
    required VoidCallback onSelected,
    VoidCallback? onClear,
  }) {
    final l10n = AppLocalizations.of(context)!;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InputChip(
        label: Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: AppWeight.title,
          ),
        ),
        selected: selected,
        onPressed: onSelected,
        deleteIcon: onClear != null
            ? Semantics(
                label: '${l10n.delete} $label',
                child: const Icon(Icons.close, size: 16),
              )
            : null,
        onDeleted: onClear,
      ),
    );
  }

  void _showSubjectFilter(AppLocalizations l10n) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(l10n.allSubjects),
              selected: _subjectFilter.isEmpty,
              trailing: _subjectFilter.isEmpty ? const Icon(Icons.check) : null,
              onTap: () {
                Navigator.pop(ctx);
                setState(() => _subjectFilter = '');
              },
            ),
            Flexible(
              child: ListView(
                children: [
                  ..._subjects.map((s) => ListTile(
                        title: Text(s.name),
                        selected: _subjectFilter == s.id,
                        trailing: _subjectFilter == s.id ? const Icon(Icons.check) : null,
                        onTap: () {
                          Navigator.pop(ctx);
                          setState(() => _subjectFilter = s.id);
                        },
                      )),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showTypeFilter(AppLocalizations l10n) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInnerState) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.9,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(l10n.allTypes),
                selected: _typeFilters.isEmpty,
                trailing: _typeFilters.isEmpty ? const Icon(Icons.check) : null,
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _typeFilters = {});
                },
              ),
              Flexible(
                child: ListView(
                  children: [
                    ...SourceType.values.map((t) => CheckboxListTile(
                          title: Text(sourceTypeLabel(t, l10n)),
                          value: _typeFilters.contains(t.name),
                          onChanged: (val) {
                            setInnerState(() {
                              if (val == true) {
                                setState(() => _typeFilters = {..._typeFilters, t.name});
                              } else {
                                setState(() => _typeFilters = {..._typeFilters}..remove(t.name));
                              }
                            });
                          },
                          controlAffinity: ListTileControlAffinity.platform,
                        )),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showStatusFilter(AppLocalizations l10n) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInnerState) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.9,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(l10n.allStatuses),
                selected: _statusFilters.isEmpty,
                trailing: _statusFilters.isEmpty ? const Icon(Icons.check) : null,
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _statusFilters = {});
                },
              ),
              Flexible(
                child: ListView(
                  children: [
                    // Every ProcessingStatus a Source can persist is
                    // filterable, including transient ones such as
                    // extracting/validating, so a source stuck mid-pipeline
                    // after a crash can still be found (#1961).
                    ...ProcessingStatus.values.map((s) => CheckboxListTile(
                          key: ValueKey('status-filter-${s.name}'),
                          title: Text(processingStatusLabel(s, l10n)),
                          value: _statusFilters.contains(s.name),
                          onChanged: (val) {
                            setInnerState(() {
                              if (val == true) {
                                setState(() => _statusFilters = {..._statusFilters, s.name});
                              } else {
                                setState(() => _statusFilters = {..._statusFilters}..remove(s.name));
                              }
                            });
                          },
                          controlAffinity: ListTileControlAffinity.platform,
                        )),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum SortField { title, uploadDate, status, type }

class _SourceListTile extends StatelessWidget {
  final Source source;
  final String? subjectName;
  final IconData typeIcon;
  final Color statusColor;
  final String statusLabel;
  final VoidCallback onTap;

  /// Opens the detail screen from the reprocess action; the owner awaits
  /// the push and reloads on return, same as [onTap] (#2339).
  final VoidCallback onReprocess;

  /// Shows the single delete confirmation, performs the repository delete,
  /// and returns true only on success (see `_confirmAndDeleteSource`).
  final Future<bool> Function() onConfirmDismiss;

  /// Removes the row once dismissal is confirmed successful.
  final VoidCallback onDismissed;

  const _SourceListTile({
    required this.source,
    this.subjectName,
    required this.typeIcon,
    required this.statusColor,
    required this.statusLabel,
    required this.onTap,
    required this.onReprocess,
    required this.onConfirmDismiss,
    required this.onDismissed,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Dismissible(
      key: ValueKey(source.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: 24),
        color: theme.colorScheme.error,
        child: Icon(Icons.delete, color: theme.colorScheme.onError),
      ),
      confirmDismiss: (_) => onConfirmDismiss(),
      onDismissed: (_) => onDismissed(),
      child: Semantics(
        button: true,
        label: '${source.title}${subjectName != null ? ", $subjectName" : ""}, $statusLabel',
        child: Card(
          margin: const EdgeInsets.symmetric(horizontal: 0, vertical: 4),
          child: ListTile(
            leading: switch (N77Style.maybeOf(context)) {
              final city? => N77Tile(style: city, icon: typeIcon),
              null => CircleAvatar(
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Icon(typeIcon, color: theme.colorScheme.primary, size: 20),
              ),
            },
            title: Text(source.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (subjectName != null)
                  Text(subjectName!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary)),
                const SizedBox(height: 2),
                // #4202: at large text sizes the label wraps.
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.15),
                        borderRadius: AppRadius.circularXs,
                      ),
                      child: Text(
                        statusLabel,
                        style: theme.textTheme.labelSmall?.copyWith(color: statusColor, fontWeight: AppWeight.medium),
                      ),
                    ),
                    if (source.statusEnum == ProcessingStatus.failed)
                      Icon(Icons.error_outline, size: 14, color: theme.colorScheme.error),
                  ],
                ),
                if (source.createdAt != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    formatDateFromContext(context, source.createdAt!),
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ],
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (source.statusEnum == ProcessingStatus.failed)
                  IconButton(
                    icon: Icon(Icons.refresh, size: 20, color: theme.colorScheme.error),
                    tooltip: l10n.reprocess,
                    onPressed: onReprocess,
                  ),
                // Same confirm-and-delete flow as the swipe, exposed as a
                // focusable button so keyboard and screen-reader users can
                // delete a source without performing a gesture (#3904).
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 20),
                  tooltip: l10n.deleteSourceTitle,
                  onPressed: () async {
                    final deleted = await onConfirmDismiss();
                    if (deleted) onDismissed();
                  },
                ),
                const SizedBox(width: 4),
                DirectionalChevron(),
              ],
            ),
            onTap: onTap,
          ),
        ),
      ),
    );
  }
}
