// ignore_for_file: discarded_futures, unawaited_futures
import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/r99/r99_press.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:flutter/semantics.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/features/subjects/services/topic_dependency_graph.dart';
import 'package:studyking/features/subjects/services/topic_ordering.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart'
    show sourceArtifactServiceProvider;
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show topicDependencyRepositoryProvider;
import 'package:studyking/core/widgets/widgets.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/features/subjects/presentation/dialogs/topic_edit_dialog.dart';
import 'package:studyking/features/subjects/presentation/dialogs/topic_dependency_dialog.dart';

class SubjectTopicsTab extends ConsumerStatefulWidget {
  final String subjectId;

  const SubjectTopicsTab({super.key, required this.subjectId});

  @override
  ConsumerState<SubjectTopicsTab> createState() => _SubjectTopicsTabState();
}

class _SubjectTopicsTabState extends ConsumerState<SubjectTopicsTab> {
  static final Logger _logger = const Logger('SubjectTopicsTab');
  List<Topic> _topics = [];
  List<TopicDependency> _dependencies = [];
  bool _isLoading = true;
  // True when the dependency read failed, so the (empty) in-memory list is
  // never mistaken for "no stored rows" (#1775).
  bool _dependenciesLoadFailed = false;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _loadTopics();
  }

  Future<void> _loadTopics() async {
    // Called again after the multi-await save flows (_addTopic,
    // _editTopic, _editDependencies, _deleteTopic); leaving the tab while
    // one of those is in flight must not setState on the disposed state.
    if (!mounted) return;
    setState(() => _isLoading = true);
    try {
      final topicRepo = ref.read(topicRepositoryProvider);
      await topicRepo.init();
      final topicsResult = await topicRepo.getBySubject(widget.subjectId);
      if (topicsResult.isFailure) {
        _logger.w('Failed to load topics: ${topicsResult.error}');
        // #2031: keep the topics already on screen and surface the
        // failure with a retry instead of replacing them with an empty
        // list (indistinguishable from a subject with no topics).
        if (mounted) {
          setState(() {
            _isLoading = false;
            _loadFailed = true;
          });
        }
        return;
      }
      final rawTopics = topicsResult.data ?? [];
      // Grouped order (#2472): parents followed by their own subtree, with
      // sibling groups sorted by their persisted sortOrder. A flat sort by
      // sortOrder alone interleaved groups (A, A1, B, A2).
      final topics = TopicOrdering.group(rawTopics);

      List<TopicDependency> deps = [];
      var depsLoadFailed = false;
      final depRepo = ref.read(topicDependencyRepositoryProvider);
      final initResult = await depRepo.init();
      if (initResult.isFailure) {
        _logger.w(
            'Failed to initialise dependency repository: ${initResult.error}');
        depsLoadFailed = true;
      } else {
        final depsResult = await depRepo.getAllDependencies();
        if (depsResult.isSuccess) {
          deps = depsResult.data!
              .where((d) => topics.any((t) => t.id == d.topicId))
              .toList();
        } else {
          _logger.w(
              'Failed to load topic dependencies: ${depsResult.error}');
          depsLoadFailed = true;
        }
      }

      if (mounted) {
        setState(() {
          _topics = topics;
          _dependencies = deps;
          _dependenciesLoadFailed = depsLoadFailed;
          _isLoading = false;
          _loadFailed = false;
        });
      }
    } catch (e) {
      _logger.w('Failed to load topics: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadFailed = true;
        });
      }
    }
  }

  Future<void> _addTopic() async {
    final l10n = AppLocalizations.of(context)!;
    final dialogResult = await showDialog<Topic>(
      context: context,
      builder: (ctx) => TopicEditDialog(
        title: l10n.addTopicTitle,
        subjectId: widget.subjectId,
        existingTopics: _topics,
        existingDependencies: _dependencies,
      ),
    );
    if (dialogResult == null || !mounted) return;
    // Defensive: the dialog already stamps the subject id, but copying
    // here guarantees a subject-scoped topic can never be persisted
    // with an empty subjectId and vanish from getBySubject().
    final result = dialogResult.copyWith(subjectId: widget.subjectId);

    try {
      // The tab is subject-scoped: the persisted topic must carry the
      // owning subjectId or getBySubject will never list it after reload.
      final topicToCreate = result.subjectId.isEmpty
          ? result.copyWith(subjectId: widget.subjectId)
          : result;
      final topicRepo = ref.read(topicRepositoryProvider);
      final createResult = await topicRepo.saveWithHierarchy(topicToCreate);
      if (createResult.isFailure) {
        _logger.w('Topic creation failed: ${createResult.error}');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.topicCreateFailed(l10n.somethingWentWrong)),
            ),
          );
        }
        return;
      }

      final subjectRepoResult = await ref.read(subjectsRepositoryProvider.future);
      final linkResult = await subjectRepoResult.addTopicToSubject(
          widget.subjectId, topicToCreate.id);
      if (linkResult.isFailure) {
        _logger.w(
            'Failed to link topic ${topicToCreate.id} to subject: ${linkResult.error}');
        await _loadTopics();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.topicCreateFailed(l10n.somethingWentWrong)),
            ),
          );
        }
        return;
      }

      // topicTitlesProvider is session-cached: invalidate it so every
      // surface reading topic id -> title (Dashboard, Focus) sees the
      // new topic without an app restart.
      ref.invalidate(topicTitlesProvider);
      await _loadTopics();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.topicCreated(topicToCreate.title))),
        );
      }
    } catch (e) {
      if (mounted) {
        _logger.w('Create topic failed', e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.topicCreateFailed(l10n.somethingWentWrong))),
        );
      }
    }
  }

  Future<void> _editTopic(Topic topic) async {
    final l10n = AppLocalizations.of(context)!;
    final dialogResult = await showDialog<Topic>(
      context: context,
      builder: (ctx) => TopicEditDialog(
        title: l10n.editTopicTitle,
        topic: topic,
        subjectId: widget.subjectId,
        existingTopics: _topics,
        existingDependencies: _dependencies,
      ),
    );
    if (dialogResult == null || !mounted) return;
    final result = dialogResult.copyWith(subjectId: widget.subjectId);

    try {
      final topicRepo = ref.read(topicRepositoryProvider);
      final createResult = await topicRepo.saveWithHierarchy(result);
      if (createResult.isFailure) {
        _logger.w('Topic update failed: ${createResult.error}');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.topicUpdateFailed(l10n.somethingWentWrong)),
            ),
          );
        }
        return;
      }
      // A rename must not leave the old title cached for the session.
      ref.invalidate(topicTitlesProvider);
      await _loadTopics();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.topicUpdated(result.title))),
        );
      }
    } catch (e) {
      if (mounted) {
        _logger.w('Update topic failed', e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.topicUpdateFailed(l10n.somethingWentWrong))),
        );
      }
    }
  }

  Future<void> _editDependencies(Topic topic) async {
    final l10n = AppLocalizations.of(context)!;
    final dep = _dependencies.where((d) => d.topicId == topic.id).firstOrNull;
    final result = await showDialog<TopicDependency>(
      context: context,
      builder: (ctx) => TopicDependencyDialog(
        topic: topic,
        allTopics: _topics,
        dependency: dep,
        allDependencies: _dependencies,
      ),
    );
    if (result == null || !mounted) return;

    try {
      final depRepo = ref.read(topicDependencyRepositoryProvider);
      // Re-read the stored rows at save time (#1775). If the read fails we
      // must abort: the dialog result was built from the cached (possibly
      // empty) list, so persisting it would overwrite the stored row with
      // defaults. On success, merge the dialog's editable fields into the
      // stored row so untouched fields (weights, estimates, downstream)
      // are preserved even if the cache was stale.
      final freshResult = await depRepo.getAllDependencies();
      if (freshResult.isFailure) {
        _logger.w(
            'Refusing to save dependencies over an unreadable row: ${freshResult.error}');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.dependenciesUpdateFailed(l10n.somethingWentWrong))),
          );
        }
        return;
      }
      final freshDeps = freshResult.data ?? [];
      final storedDep =
          freshDeps.where((d) => d.topicId == topic.id).firstOrNull;
      // The dialog only edits prerequisites / mastery threshold / required /
      // syllabus weight; every other field in [result] is a pass-through
      // from the (possibly stale) cached row, so keep those from the
      // freshly read stored row.
      final merged = storedDep == null
          ? result
          : storedDep.copyWith(
              prerequisites: result.prerequisites,
              syllabusWeight: result.syllabusWeight,
              masteryThreshold: result.masteryThreshold,
              isRequired: result.isRequired,
            );
      // Re-validate against the persisted graph: the dialog already hides
      // cycle-closing candidates, but a stale dialog (or a concurrent
      // write) must not be able to persist a cycle.
      final graph = TopicDependencyGraph(freshDeps);
      if (graph
          .cycleClosingPrerequisites(topic.id, merged.prerequisites)
          .isNotEmpty) {
        _logger.w('Refused dependency update for ${topic.id}: cycle');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.dependencyCycleBlocked)),
          );
        }
        return;
      }
      final updateResult = await depRepo.updateTopicDependency(merged);
      if (updateResult.isFailure) {
        _logger.w('Dependency update failed: ${updateResult.error}');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.dependenciesUpdateFailed(l10n.somethingWentWrong))),
          );
        }
        return;
      }
      final downstreamResult =
          await _updateDownstreamDeps(topic.id, merged.prerequisites, freshDeps);
      if (downstreamResult.isFailure) {
        _logger.w(
            'Downstream dependency update failed: ${downstreamResult.error}');
        // Reload so the list shows the persisted graph, but do not
        // claim full success when a downstream write failed.
        await _loadTopics();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.dependenciesUpdateFailed(l10n.somethingWentWrong))),
          );
        }
        return;
      }
      await _loadTopics();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.dependenciesUpdated)),
        );
      }
    } catch (e) {
      if (mounted) {
        _logger.w('Update dependencies failed', e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.dependenciesUpdateFailed(l10n.somethingWentWrong))),
        );
      }
    }
  }

  /// Rewrites downstream edges from [existingDeps], a list the caller has
  /// just read successfully (#1775). Callers must not pass a fallback
  /// `[]` from a failed read: that would rebuild other topics' rows from
  /// defaults and wipe their prerequisites/weights.
  Future<Result<void>> _updateDownstreamDeps(
    String topicId,
    List<String> newPrereqs,
    List<TopicDependency> existingDeps,
  ) async {
    final depRepo = ref.read(topicDependencyRepositoryProvider);
    String? firstFailure;

    for (final otherId in _topics.map((t) => t.id)) {
      if (otherId == topicId) continue;
      final existingDep = existingDeps.where((d) => d.topicId == otherId).firstOrNull;
      // Start from the existing row, or a fresh in-memory default when
      // none exists yet, then run the add/remove logic on it. Persist
      // only when the downstream edge actually changed, so unrelated
      // topics never gain an empty dependency row.
      final dep = existingDep ?? TopicDependency(topicId: otherId);

      List<String> updatedDownstream = dep.downstreamTopics;
      if (newPrereqs.contains(otherId)) {
        if (!updatedDownstream.contains(topicId)) {
          updatedDownstream = [...updatedDownstream, topicId];
        }
      } else {
        updatedDownstream = updatedDownstream.where((id) => id != topicId).toList();
      }
      if (updatedDownstream.length != dep.downstreamTopics.length ||
          !updatedDownstream.every((id) => dep.downstreamTopics.contains(id))) {
        final updateResult = await depRepo.updateTopicDependency(
          dep.copyWith(downstreamTopics: updatedDownstream),
        );
        if (updateResult.isFailure) {
          firstFailure ??= updateResult.error;
          _logger.w(
              'Failed to update downstream topics for $otherId: ${updateResult.error}');
        }
      }
    }
    return firstFailure == null
        ? Result.success(null)
        : Result.failure(firstFailure);
  }

  Future<void> _deleteTopic(Topic topic) async {
    final l10n = AppLocalizations.of(context)!;

    final dep = _dependencies.where((d) => d.topicId == topic.id).firstOrNull;
    final downstreamCount = dep?.downstreamTopics.length ?? 0;

    String warning = l10n.deleteTopicConfirm(topic.title);
    if (downstreamCount > 0) {
      warning += '\n\n${l10n.downstreamTopicWarning(downstreamCount)}';
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.deleteTopicTitle),
        content: Text(warning),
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
    );
    if (confirmed != true || !mounted) return;

    try {
      final topicRepo = ref.read(topicRepositoryProvider);
      final deleteResult = await topicRepo.deleteWithHierarchy(topic);
      if (deleteResult.isFailure) {
        _logger.w('Topic delete failed: ${deleteResult.error}');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.topicDeleteFailed(l10n.somethingWentWrong)),
            ),
          );
        }
        return;
      }

      // The topic is gone even if the dependency cleanup below fails and
      // early-returns, so drop its cached title first.
      ref.invalidate(topicTitlesProvider);

      // #1201: the learning materials generated for this topic must not
      // outlive it. The topic record is already gone, so a cascade failure
      // is logged and surfaced but does not abort the rest of the cleanup.
      final artifactsDeleted = await ref
          .read(sourceArtifactServiceProvider)
          .deleteForTopic(topic.id);
      if (artifactsDeleted.isFailure) {
        _logger.w(
            'Failed to delete generated artifacts for topic ${topic.id}: ${artifactsDeleted.error}');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.topicDeleteFailed(l10n.somethingWentWrong)),
            ),
          );
        }
      }

      final depRepo = ref.read(topicDependencyRepositoryProvider);

      // Remove the deleted topic's own dependency record; previously
      // it was orphaned forever because the repository had no delete.
      final depDeleteResult = await depRepo.delete(topic.id);
      if (depDeleteResult.isFailure) {
        _logger.w(
            'Failed to delete dependency for topic ${topic.id}: ${depDeleteResult.error}');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.topicDeleteFailed(l10n.somethingWentWrong)),
            ),
          );
        }
        return;
      }

      final depsResult = await depRepo.getAllDependencies();
      if (depsResult.isFailure) {
        // Skip downstream cleanup rather than treating the failure as
        // "no rows" (#1775); the topic itself is already deleted.
        _logger.w(
            'Failed to load dependencies for delete cleanup: ${depsResult.error}');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.topicDeleteFailed(l10n.somethingWentWrong)),
            ),
          );
        }
        return;
      }
      final existingDeps = depsResult.data ?? [];

      var cleanupFailed = false;

      for (final other in _topics) {
        if (other.id == topic.id) continue;
        final existingDep =
            existingDeps.where((d) => d.topicId == other.id).firstOrNull;
        if (existingDep != null) {
          final scrubbedPrereqs =
              existingDep.prerequisites.where((id) => id != topic.id).toList();
          final scrubbedDownstream = existingDep.downstreamTopics
              .where((id) => id != topic.id)
              .toList();
          final parentIsDeleted = existingDep.parentTopicId == topic.id;
          final depChanged = scrubbedPrereqs.length !=
                  existingDep.prerequisites.length ||
              scrubbedDownstream.length != existingDep.downstreamTopics.length ||
              parentIsDeleted;
          if (depChanged) {
            final updated = existingDep.copyWith(
              prerequisites: scrubbedPrereqs,
              downstreamTopics: scrubbedDownstream,
              parentTopicId:
                  parentIsDeleted ? topic.parentId : existingDep.parentTopicId,
              clearParentTopicId: parentIsDeleted && topic.parentId == null,
            );
            final depUpdateResult =
                await depRepo.updateTopicDependency(updated);
            if (depUpdateResult.isFailure) {
              cleanupFailed = true;
              _logger.w(
                  'Failed to scrub dependency for ${other.id} during topic delete: ${depUpdateResult.error}');
            }
          }
        }

      }

      if (cleanupFailed) {
        await _loadTopics();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.topicDeleteFailed(l10n.somethingWentWrong)),
            ),
          );
        }
        return;
      }

      final subjectRepoResult = await ref.read(subjectsRepositoryProvider.future);
      final unlinkResult = await subjectRepoResult.removeTopicFromSubject(
          widget.subjectId, topic.id);
      if (unlinkResult.isFailure) {
        _logger.w(
            'Failed to remove topic ${topic.id} from subject: ${unlinkResult.error}');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.topicDeleteFailed(l10n.somethingWentWrong)),
            ),
          );
        }
        return;
      }

      await _loadTopics();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.topicDeleted)),
        );
      }
    } catch (e) {
      if (mounted) {
        _logger.w('Delete topic failed', e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.topicDeleteFailed(l10n.somethingWentWrong))),
        );
      }
    }
  }

  /// Serializes reorder saves: a later drag waits for the in-flight save
  /// instead of racing it over the same mutable list (#2356).
  Future<void> _orderSaveQueue = Future<void>.value();

  void _onReorderItem(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _topics.length) return;
    final previousTopics = List<Topic>.of(_topics);
    setState(() {
      // `onReorderItem` already adjusts [newIndex] for the removed item
      // (unlike the obsolete `onReorder`), so insert directly.
      final target = newIndex.clamp(0, _topics.length - 1);
      final topic = _topics.removeAt(oldIndex);
      _topics.insert(target, topic);
      // Re-derive the grouped order: the drop position only decides the
      // order among siblings; groups must never interleave (#2472).
      _topics = TopicOrdering.group(_topics, honourPersistedOrder: false);
    });
    _orderSaveQueue =
        _orderSaveQueue.then((_) => _saveTopicOrder(previousTopics));
  }

  /// Persists the current display order as one `sortOrder` per sibling group
  /// (#2472). Saves are serialized through [_orderSaveQueue] (#2356):
  /// overlapping drags never write concurrently, and the queued save
  /// snapshots [_topics] when it runs so the latest order wins. Aborts on
  /// the first write failure, rolls back the writes already made, and
  /// restores [previousTopics] on screen so a failure never leaves a
  /// half-applied order on disk or in the UI (#2472).
  Future<void> _saveTopicOrder(List<Topic> previousTopics) async {
    // Snapshot the order this save is responsible for: a later drag (or a
    // topic add/delete) may mutate [_topics] while the writes below are
    // awaited, so indexes into the live list cannot be trusted (#2356).
    final ordered = List<Topic>.of(_topics);
    final topicRepo = ref.read(topicRepositoryProvider);
    final previousById = {for (final t in previousTopics) t.id: t};
    final orders = TopicOrdering.sortOrdersFor(ordered);
    final written = <Topic>[];
    var failed = false;
    try {
      for (final topic in ordered) {
        final order = orders[topic.id];
        if (order == null || order == topic.sortOrder) continue;
        final updated = topic.copyWith(sortOrder: order);
        final result = await topicRepo.create(updated);
        if (result.isFailure) {
          failed = true;
          _logger.w(
              'Failed to persist topic order for ${updated.id}: ${result.error}');
          break;
        }
        written.add(topic);
        // Apply by id: the topic may have moved while the write awaited.
        final index = _topics.indexWhere((t) => t.id == updated.id);
        if (index != -1) {
          _topics[index] = updated;
        }
      }
    } catch (e) {
      failed = true;
      _logger.w('Failed to save topic order: $e');
    }
    if (!failed) return;
    for (final topic in written) {
      final previous = previousById[topic.id];
      if (previous == null) continue;
      final rollback = await topicRepo.create(previous);
      if (rollback.isFailure) {
        _logger.w(
            'Failed to roll back topic order for ${previous.id}: ${rollback.error}');
      }
    }
    if (!mounted) return;
    // Restore the pre-drag order only when no newer drag has superseded
    // this save in the meantime; a queued later save owns the UI then.
    final superseded = _topics.length != ordered.length ||
        _topics.map((t) => t.id).join(',') !=
            ordered.map((t) => t.id).join(',');
    if (!superseded) {
      setState(() => _topics = previousTopics);
    }
    final l10n = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.topicUpdateFailed(l10n.somethingWentWrong)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    if (_isLoading && _topics.isEmpty) {
      return const LoadingIndicator();
    }

    if (_loadFailed && _topics.isEmpty) {
      return ErrorRetryWidget(
        message: l10n.somethingWentWrong,
        retryLabel: l10n.retry,
        onRetry: _loadTopics,
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10n.topicCountTemplate(_topics.length),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add_circle_outline),
                tooltip: l10n.addTopicTooltip,
                onPressed: _addTopic,
              ),
            ],
          ),
        ),
        if (_loadFailed || _dependenciesLoadFailed)
          MaterialBanner(
            content: Text(_dependenciesLoadFailed
                ? l10n.dependenciesUpdateFailed(l10n.somethingWentWrong)
                : l10n.somethingWentWrong),
            leading: Icon(Icons.error_outline, color: theme.colorScheme.error),
            actions: [
              TextButton(
                onPressed: _isLoading ? null : _loadTopics,
                child: Text(l10n.retry),
              ),
            ],
          ),
        if (_topics.isEmpty)
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.topic, size: 48,
                    color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4)),
                  const SizedBox(height: 12),
                  Text(l10n.noTopicsAvailable,
                    style: theme.textTheme.bodyLarge),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.add),
                    label: Text(l10n.addTopic),
                    onPressed: _addTopic,
                  ),
                ],
              ),
            ),
          )
        else
          Expanded(
            child: ReorderableListView.builder(
              itemCount: _topics.length,
              onReorderItem: _onReorderItem,
              buildDefaultDragHandles: false,
              proxyDecorator: (child, index, animation) => Material(
                elevation: 2,
                borderRadius: AppRadius.circularSm,
                child: child,
              ),
              itemBuilder: (context, index) {
                final topic = _topics[index];
                final dep = _dependencies.where((d) => d.topicId == topic.id).firstOrNull;
                final prereqCount = dep?.prerequisites.length ?? 0;
                final downstreamCount = dep?.downstreamTopics.length ?? 0;

                final subtitleParts = <String>[];
                if (prereqCount > 0) subtitleParts.add(l10n.prerequisitesCount(prereqCount));
                if (downstreamCount > 0) subtitleParts.add(l10n.downstreamCount(downstreamCount));
                if (topic.parentId != null) subtitleParts.add(l10n.hasParent);

                final indentation = dep != null && dep.prerequisites.isNotEmpty
                    ? dep.prerequisites.length
                    : 0;

                return Card(
                  key: ValueKey(topic.id),
                  margin: EdgeInsetsDirectional.only(bottom: 4, start: indentation * 16.0),
                  child: ListTile(
                    leading: ReorderableDragStartListener(
                      index: index,
                      child: Semantics(
                        label: l10n.reorderTopic,
                        button: true,
                        // Screen-reader alternative to the pointer drag:
                        // the same handler the drag uses (#3494).
                        customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
                          if (index > 0)
                            CustomSemanticsAction(label: l10n.moveTopicUp):
                                () => _onReorderItem(index, index - 1),
                          if (index < _topics.length - 1)
                            CustomSemanticsAction(label: l10n.moveTopicDown):
                                () => _onReorderItem(index, index + 1),
                        },
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (dep != null && dep.prerequisites.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(end: 4),
                                  child: Icon(Icons.subdirectory_arrow_right,
                                    size: 16, color: theme.colorScheme.primary.withValues(alpha: 0.6)),
                                ),
                              const Icon(Icons.drag_handle),
                            ],
                          ),
                        ),
                      ),
                    ),
                    title: Row(
                      children: [
                        if (dep != null && dep.prerequisites.isNotEmpty)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 6),
                            child: Icon(Icons.lock_outline, size: 14,
                              color: theme.colorScheme.onSurfaceVariant),
                          ),
                        Flexible(
                          child: Text(topic.title,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: AppWeight.medium,
                            )),
                        ),
                      ],
                    ),
                    subtitle: subtitleParts.isNotEmpty
                        ? Text(subtitleParts.join(' · '), style: theme.textTheme.bodySmall)
                        : null,
                    trailing: PopupMenuButton<String>(
                      onSelected: (value) {
                        switch (value) {
                          case 'move_up':
                            // Reuses the drag handler so ordering and the
                            // serialized save queue stay identical (#3494).
                            _onReorderItem(index, index - 1);
                            break;
                          case 'move_down':
                            _onReorderItem(index, index + 1);
                            break;
                          case 'edit':
                            _editTopic(topic);
                            break;
                          case 'dependencies':
                            _editDependencies(topic);
                            break;
                          case 'delete':
                            _deleteTopic(topic);
                            break;
                        }
                      },
                      itemBuilder: (ctx) => [
                        PopupMenuItem(value: 'move_up',
                          enabled: index > 0,
                          child: ListTile(
                            leading: Icon(Icons.arrow_upward, size: 18),
                            title: Text(l10n.moveTopicUp),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(value: 'move_down',
                          enabled: index < _topics.length - 1,
                          child: ListTile(
                            leading: Icon(Icons.arrow_downward, size: 18),
                            title: Text(l10n.moveTopicDown),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(value: 'edit',
                          child: ListTile(
                            leading: Icon(Icons.edit, size: 18),
                            title: Text(l10n.editTopicTitle),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(value: 'dependencies',
                          child: ListTile(
                            leading: Icon(Icons.account_tree, size: 18),
                            title: Text(l10n.dependenciesNav),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(value: 'delete',
                          child: ListTile(
                            leading: Icon(Icons.delete, size: 18,
                              color: theme.colorScheme.error),
                            title: Text(l10n.delete,
                              style: TextStyle(color: theme.colorScheme.error)),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
