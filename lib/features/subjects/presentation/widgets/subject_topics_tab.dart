import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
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

  @override
  void initState() {
    super.initState();
    _loadTopics();
  }

  Future<void> _loadTopics() async {
    setState(() => _isLoading = true);
    try {
      final topicRepo = ref.read(topicRepositoryProvider);
      await topicRepo.init();
      final topicsResult = await topicRepo.getBySubject(widget.subjectId);
      if (topicsResult.isFailure) {
        _logger.w('Failed to load topics: ${topicsResult.error}');
      }
      final rawTopics = topicsResult.data ?? [];
      // Stable sort by sortOrder: List.sort is not stable, so decorate
      // with the original index as tie-breaker to preserve insertion
      // order for equal sortOrder values.
      final indexed = [
        for (var i = 0; i < rawTopics.length; i++) (i, rawTopics[i]),
      ];
      indexed.sort((a, b) {
        final byOrder = a.$2.sortOrder.compareTo(b.$2.sortOrder);
        return byOrder != 0 ? byOrder : a.$1.compareTo(b.$1);
      });
      final topics = [for (final entry in indexed) entry.$2];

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
        });
      }
    } catch (e) {
      _logger.w('Failed to load topics: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _addTopic() async {
    final l10n = AppLocalizations.of(context)!;
    final result = await showDialog<Topic>(
      context: context,
      builder: (ctx) => TopicEditDialog(
        title: l10n.addTopicTitle,
        existingTopics: _topics,
        existingDependencies: _dependencies,
      ),
    );
    if (result == null || !mounted) return;

    try {
      final topicRepo = ref.read(topicRepositoryProvider);
      final createResult = await topicRepo.create(result);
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
      await subjectRepoResult.addTopicToSubject(widget.subjectId, result.id);

      await _loadTopics();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.topicCreated(result.title))),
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
    final result = await showDialog<Topic>(
      context: context,
      builder: (ctx) => TopicEditDialog(
        title: l10n.editTopicTitle,
        topic: topic,
        existingTopics: _topics,
        existingDependencies: _dependencies,
      ),
    );
    if (result == null || !mounted) return;

    try {
      final topicRepo = ref.read(topicRepositoryProvider);
      final createResult = await topicRepo.create(result);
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
      await _updateDownstreamDeps(topic.id, merged.prerequisites, freshDeps);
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
  Future<void> _updateDownstreamDeps(
    String topicId,
    List<String> newPrereqs,
    List<TopicDependency> existingDeps,
  ) async {
    final depRepo = ref.read(topicDependencyRepositoryProvider);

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
          _logger.w(
              'Failed to update downstream topics for $otherId: ${updateResult.error}');
        }
      }
    }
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
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final topicRepo = ref.read(topicRepositoryProvider);
      final deleteResult = await topicRepo.delete(topic.id);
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

      final depRepo = ref.read(topicDependencyRepositoryProvider);
      final depsResult = await depRepo.getAllDependencies();
      if (depsResult.isFailure) {
        // Skip downstream cleanup rather than treating the failure as
        // "no rows" (#1775); the topic itself is already deleted.
        _logger.w(
            'Failed to load dependencies for delete cleanup: ${depsResult.error}');
      }
      final existingDeps = depsResult.data ?? [];

      for (final other in _topics) {
        if (other.id == topic.id) continue;
        final existingDep = existingDeps.where((d) => d.topicId == other.id).firstOrNull;
        if (existingDep == null) continue;
        final updated = existingDep.copyWith(
          prerequisites: existingDep.prerequisites.where((id) => id != topic.id).toList(),
          downstreamTopics: existingDep.downstreamTopics.where((id) => id != topic.id).toList(),
        );
        await depRepo.updateTopicDependency(updated);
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

  void _onReorderItem(int oldIndex, int newIndex) {
    setState(() {
      final topic = _topics.removeAt(oldIndex);
      _topics.insert(newIndex, topic);
    });
    _saveTopicOrder();
  }

  Future<void> _saveTopicOrder() async {
    var failed = false;
    try {
      final topicRepo = ref.read(topicRepositoryProvider);
      // Assign sortOrder per sibling group (parentId), not as a flat
      // global index, so siblings under different parents do not
      // interleave each other's ordering.
      final counters = <String?, int>{};
      for (var i = 0; i < _topics.length; i++) {
        final topic = _topics[i];
        final order = counters[topic.parentId] ?? 0;
        counters[topic.parentId] = order + 1;
        final updated = topic.copyWith(sortOrder: order);
        final result = await topicRepo.create(updated);
        if (result.isFailure) {
          failed = true;
          _logger.w(
              'Failed to persist topic order for ${updated.id}: ${result.error}');
        } else {
          _topics[i] = updated;
        }
      }
    } catch (e) {
      failed = true;
      _logger.w('Failed to save topic order: $e');
    }
    if (failed && mounted) {
      final l10n = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.topicUpdateFailed(l10n.somethingWentWrong)),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    if (_isLoading) {
      return const LoadingIndicator();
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
        if (_dependenciesLoadFailed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
            child: Row(
              children: [
                Icon(Icons.error_outline,
                    size: 16, color: theme.colorScheme.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.dependenciesUpdateFailed(l10n.somethingWentWrong),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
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
                borderRadius: BorderRadius.circular(8),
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
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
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
