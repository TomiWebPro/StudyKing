import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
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
      final depRepo = ref.read(topicDependencyRepositoryProvider);
      await depRepo.init();
      final depsResult = await depRepo.getAllDependencies();
      if (depsResult.isSuccess) {
        deps = depsResult.data!
            .where((d) => topics.any((t) => t.id == d.topicId))
            .toList();
      }

      if (mounted) {
        setState(() {
          _topics = topics;
          _dependencies = deps;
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
      final updateResult = await depRepo.updateTopicDependency(result);
      if (updateResult.isFailure) {
        _logger.w('Dependency update failed: ${updateResult.error}');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.dependenciesUpdateFailed(l10n.somethingWentWrong))),
          );
        }
        return;
      }
      await _updateDownstreamDeps(topic.id, result.prerequisites);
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

  Future<void> _updateDownstreamDeps(String topicId, List<String> newPrereqs) async {
    final depRepo = ref.read(topicDependencyRepositoryProvider);
    final depsResult = await depRepo.getAllDependencies();
    final existingDeps = depsResult.data ?? [];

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
      void showDeleteFailed() {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.topicDeleteFailed(l10n.somethingWentWrong)),
          ),
        );
      }

      // Rewrite dependency rows first, propagating failures. The topic is
      // only unlinked/deleted after every dependent row was rewritten, and
      // each later step rolls the earlier ones back on failure so a failed
      // delete never leaves a dangling id in Subject.topicIds (or an
      // orphaned topic) behind.
      final depRepo = ref.read(topicDependencyRepositoryProvider);
      final depsResult = await depRepo.getAllDependencies();
      if (depsResult.isFailure) {
        _logger.w(
            'Failed to load dependencies before deleting topic: ${depsResult.error}');
        showDeleteFailed();
        return;
      }
      final existingDeps = depsResult.data ?? [];

      final originalDeps = <TopicDependency>[];
      final rewrittenDeps = <TopicDependency>[];
      for (final other in _topics) {
        if (other.id == topic.id) continue;
        final existingDep =
            existingDeps.where((d) => d.topicId == other.id).firstOrNull;
        if (existingDep == null) continue;
        if (!existingDep.prerequisites.contains(topic.id) &&
            !existingDep.downstreamTopics.contains(topic.id)) {
          continue;
        }
        originalDeps.add(existingDep);
        rewrittenDeps.add(existingDep.copyWith(
          prerequisites:
              existingDep.prerequisites.where((id) => id != topic.id).toList(),
          downstreamTopics: existingDep.downstreamTopics
              .where((id) => id != topic.id)
              .toList(),
        ));
      }

      Future<void> rollbackDependencies() async {
        for (final original in originalDeps) {
          try {
            final rollbackResult =
                await depRepo.updateTopicDependency(original);
            if (rollbackResult.isFailure) {
              _logger.w(
                  'Failed to roll back dependency row for ${original.topicId}: ${rollbackResult.error}');
            }
          } catch (e) {
            _logger.w(
                'Failed to roll back dependency row for ${original.topicId}: $e');
          }
        }
      }

      for (final updated in rewrittenDeps) {
        Result<void> updateResult;
        try {
          updateResult = await depRepo.updateTopicDependency(updated);
        } catch (e) {
          _logger.w(
              'Failed to update dependency row for ${updated.topicId}: $e');
          await rollbackDependencies();
          showDeleteFailed();
          return;
        }
        if (updateResult.isFailure) {
          _logger.w(
              'Failed to update dependency row for ${updated.topicId}: ${updateResult.error}');
          await rollbackDependencies();
          showDeleteFailed();
          return;
        }
      }

      // Unlink from the subject before deleting the topic: a failed unlink
      // must leave the topic (and its dependency rows, rolled back above)
      // intact instead of deleting the topic while its id stays dangling
      // in Subject.topicIds forever.
      final subjectRepoResult =
          await ref.read(subjectsRepositoryProvider.future);
      Result<void> unlinkResult;
      try {
        unlinkResult = await subjectRepoResult.removeTopicFromSubject(
            widget.subjectId, topic.id);
      } catch (e) {
        _logger.w(
            'Failed to remove topic ${topic.id} from subject: $e');
        await rollbackDependencies();
        showDeleteFailed();
        return;
      }
      if (unlinkResult.isFailure) {
        _logger.w(
            'Failed to remove topic ${topic.id} from subject: ${unlinkResult.error}');
        await rollbackDependencies();
        showDeleteFailed();
        return;
      }

      Future<void> rollbackAfterDeleteFailure() async {
        try {
          final relinkResult = await subjectRepoResult.addTopicToSubject(
              widget.subjectId, topic.id);
          if (relinkResult.isFailure) {
            _logger.w(
                'Failed to restore topic ${topic.id} to subject after delete failure: ${relinkResult.error}');
          }
        } catch (e) {
          _logger.w(
              'Failed to restore topic ${topic.id} to subject after delete failure: $e');
        }
        await rollbackDependencies();
      }

      final topicRepo = ref.read(topicRepositoryProvider);
      Result<void> deleteResult;
      try {
        deleteResult = await topicRepo.delete(topic.id);
      } catch (e) {
        _logger.w('Topic delete failed: $e');
        await rollbackAfterDeleteFailure();
        showDeleteFailed();
        return;
      }
      if (deleteResult.isFailure) {
        _logger.w('Topic delete failed: ${deleteResult.error}');
        await rollbackAfterDeleteFailure();
        showDeleteFailed();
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
