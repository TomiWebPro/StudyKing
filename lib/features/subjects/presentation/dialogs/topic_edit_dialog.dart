import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class TopicEditDialog extends StatefulWidget {
  final String title;
  final Topic? topic;

  /// Owning subject used for newly created topics. Edit mode keeps the
  /// existing topic's subjectId. When null, new topics default to ''.
  final String? subjectId;

  final List<Topic> existingTopics;
  final List<TopicDependency> existingDependencies;

  const TopicEditDialog({
    super.key,
    required this.title,
    this.topic,
    this.subjectId,
    required this.existingTopics,
    required this.existingDependencies,
  });

  @override
  State<TopicEditDialog> createState() => _TopicEditDialogState();
}

class _TopicEditDialogState extends State<TopicEditDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late TextEditingController _titleController;
  late TextEditingController _descriptionController;
  late TextEditingController _syllabusController;
  late String _parentId;
  late int _sortOrder;

  bool get _isEditing => widget.topic != null;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.topic?.title ?? '');
    _descriptionController = TextEditingController(
      text: widget.topic?.description ?? '',
    );
    _syllabusController = TextEditingController(
      text: widget.topic?.syllabusText ?? '',
    );
    _parentId = widget.topic?.parentId ?? '';
    // #2249: a dangling parentId (the parent topic was deleted) must never
    // be passed as the dropdown's value - no item would match it. Fall
    // back to the root so the dialog renders and saving drops the stale
    // parent.
    if (_parentId.isNotEmpty &&
        !widget.existingTopics.any(
          (t) => t.id == _parentId && t.id != widget.topic?.id,
        )) {
      _parentId = '';
    }
    // Guard against pre-existing cyclic data (#841): never keep a current
    // parent that is the edited topic itself or one of its descendants —
    // saving it would store a parent/child cycle.
    if (_parentId.isNotEmpty && _forbiddenParentIds().contains(_parentId)) {
      _parentId = '';
    }
    _sortOrder = widget.topic?.sortOrder ?? widget.existingTopics.length;
  }

  /// Ids that must never be offered as the edited topic's parent: the topic
  /// itself plus every descendant reachable from it (#841). Offering a
  /// descendant would let `edited.parentId = descendant` while
  /// `descendant.parentId = edited`, creating a cycle whose parent-chain
  /// walks never terminate and whose nodes vanish from root listings.
  ///
  /// Descendants are found by BFS over both hierarchy links (`parentId`
  /// and `childTopicIds`); the visited set also terminates the walk if the
  /// stored data already contains a cycle.
  Set<String> _forbiddenParentIds() {
    final editedId = widget.topic?.id;
    if (editedId == null) return const {};
    final childrenByParent = <String, Set<String>>{};
    void link(String? parentId, String childId) {
      if (parentId == null || parentId.isEmpty) return;
      childrenByParent.putIfAbsent(parentId, () => <String>{}).add(childId);
    }

    for (final t in widget.existingTopics) {
      link(t.parentId, t.id);
      for (final childId in t.childTopicIds) {
        link(t.id, childId);
      }
    }
    // The edited topic itself may not be present in [existingTopics].
    for (final childId in widget.topic!.childTopicIds) {
      link(editedId, childId);
    }

    final forbidden = <String>{editedId};
    final stack = <String>[...?childrenByParent[editedId]];
    while (stack.isNotEmpty) {
      final id = stack.removeLast();
      if (!forbidden.add(id)) continue;
      stack.addAll(childrenByParent[id] ?? const <String>{});
    }
    return forbidden;
  }

  /// Topics eligible as a parent choice: everything except the edited
  /// topic and its descendants (#841).
  List<Topic> _eligibleParentTopics() {
    final forbidden = _forbiddenParentIds();
    return [
      for (final t in widget.existingTopics)
        if (!forbidden.contains(t.id)) t,
    ];
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _syllabusController.dispose();
    super.dispose();
  }

  Topic _buildTopic() {
    return Topic(
      id: _isEditing ? widget.topic!.id : IdGenerator.generate('topic'),
      subjectId: _isEditing
          ? widget.topic!.subjectId
          : (widget.subjectId ?? ''),
      title: _titleController.text.trim(),
      description: _descriptionController.text.trim(),
      syllabusText: _syllabusController.text.trim(),
      parentId: _parentId.isNotEmpty ? _parentId : null,
      sortOrder: _sortOrder,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final eligibleParentTopics = _eligibleParentTopics();
    final parentDropdown = safeDropdown<String>(
      items: [
        DropdownMenuItem(value: '', child: Text(l10n.rootTopic)),
        ...eligibleParentTopics.map(
          (t) => DropdownMenuItem(value: t.id, child: Text(t.title)),
        ),
      ],
      current: _parentId.isEmpty ? null : _parentId,
    );

    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: _titleController,
                decoration: InputDecoration(
                  labelText: l10n.topicTitleLabel,
                  hintText: l10n.topicTitleHint,
                  border: const OutlineInputBorder(),
                ),
                textCapitalization: TextCapitalization.sentences,
                autofocus: true,
                validator: (value) =>
                    (value ?? '').trim().isEmpty ? l10n.requiredField : null,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _descriptionController,
                decoration: InputDecoration(
                  labelText: l10n.topicDescriptionLabel,
                  hintText: l10n.topicDescriptionHint,
                  border: const OutlineInputBorder(),
                ),
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _syllabusController,
                decoration: InputDecoration(
                  labelText: l10n.syllabusTextLabel,
                  hintText: l10n.syllabusTextHint,
                  border: const OutlineInputBorder(),
                ),
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
              ),
              if (eligibleParentTopics.any((t) => t.parentId == null)) ...[
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: parentDropdown.value,
                  decoration: InputDecoration(
                    labelText: l10n.parentTopic,
                    border: const OutlineInputBorder(),
                  ),
                  items: parentDropdown.items,
                  onChanged: (v) => setState(() => _parentId = v ?? ''),
                ),
              ],
              if (_isEditing) ...[
                const SizedBox(height: 16),
                Text(
                  l10n.sortOrderValue(_sortOrder),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        ElevatedButton(
          onPressed: () {
            if (!(_formKey.currentState?.validate() ?? false)) return;
            Navigator.pop(context, _buildTopic());
          },
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
