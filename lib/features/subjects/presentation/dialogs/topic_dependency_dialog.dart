import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/features/subjects/services/topic_dependency_graph.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class TopicDependencyDialog extends StatefulWidget {
  final Topic topic;
  final List<Topic> allTopics;
  final TopicDependency? dependency;

  /// Persisted rows for the topics in [allTopics]; used to hide
  /// prerequisites that would close a dependency cycle.
  final List<TopicDependency> allDependencies;

  const TopicDependencyDialog({
    super.key,
    required this.topic,
    required this.allTopics,
    this.dependency,
    this.allDependencies = const [],
  });

  @override
  State<TopicDependencyDialog> createState() => _TopicDependencyDialogState();
}

class _TopicDependencyDialogState extends State<TopicDependencyDialog> {
  late List<String> _selectedPrerequisites;
  late Set<String> _cycleClosingIds;
  late double _masteryThreshold;
  late bool _isRequired;
  late double _syllabusWeight;

  @override
  void initState() {
    super.initState();
    final graph = TopicDependencyGraph(widget.allDependencies);
    _cycleClosingIds = graph.cycleClosingPrerequisites(
      widget.topic.id,
      widget.allTopics
          .map((t) => t.id)
          .where((id) => id != widget.topic.id),
    );
    // A cycle may already be stored from before this guard existed; drop
    // it from the selection so saving the dialog cleans it up.
    _selectedPrerequisites =
        List.from(widget.dependency?.prerequisites ?? [])
          ..removeWhere(_cycleClosingIds.contains);
    _masteryThreshold = widget.dependency?.masteryThreshold ?? 0.8;
    _isRequired = widget.dependency?.isRequired ?? true;
    _syllabusWeight = widget.dependency?.syllabusWeight ?? 1.0;
  }

  List<Topic> get _availablePrerequisites => widget.allTopics
      .where((t) =>
          t.id != widget.topic.id && !_cycleClosingIds.contains(t.id))
      .toList();

  TopicDependency _buildDependency() {
    return TopicDependency(
      topicId: widget.topic.id,
      prerequisites: _selectedPrerequisites,
      downstreamTopics: widget.dependency?.downstreamTopics ?? [],
      dependencyWeights: widget.dependency?.dependencyWeights ?? const {},
      estimatedQuestions: widget.dependency?.estimatedQuestions ?? 10,
      estimatedMinutes: widget.dependency?.estimatedMinutes ?? 30,
      masteryThreshold: _masteryThreshold,
      isRequired: _isRequired,
      syllabusWeight: _syllabusWeight,
      sortOrder: widget.dependency?.sortOrder ?? widget.topic.sortOrder,
      parentTopicId: widget.topic.parentId,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final localeName = l10n.localeName;
    final theme = Theme.of(context);

    return AlertDialog(
      title: Text(l10n.dependenciesTitle(widget.topic.title)),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.prerequisites,
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: AppWeight.emphasis)),
              const SizedBox(height: 8),
              if (_availablePrerequisites.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(l10n.noTopicsForPrerequisites,
                    style: theme.textTheme.bodySmall),
                )
              else
                ..._availablePrerequisites.map((t) => CheckboxListTile(
                  dense: true,
                  title: Text(t.title, style: theme.textTheme.bodyMedium),
                  subtitle: Text(t.description.isNotEmpty ? t.description : l10n.noDescription,
                    style: theme.textTheme.bodySmall),
                  value: _selectedPrerequisites.contains(t.id),
                  onChanged: (checked) {
                    setState(() {
                      if (checked == true) {
                        _selectedPrerequisites.add(t.id);
                      } else {
                        _selectedPrerequisites.remove(t.id);
                      }
                    });
                  },
                )),
              if (_cycleClosingIds.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline,
                          size: 16,
                          color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          l10n.prerequisiteCycleHidden(_cycleClosingIds.length),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const Divider(),
              Text(
                l10n.masteryThreshold(
                  formatDecimal(
                    _masteryThreshold * 100,
                    l10n.localeName,
                    minFractionDigits: 0,
                    maxFractionDigits: 0,
                  ),
                ),
                style: theme.textTheme.bodyMedium,
              ),
              MergeSemantics(
                child: Semantics(
                  label: l10n.masteryThreshold(
                    formatDecimal(_masteryThreshold * 100, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
                  ),
                  slider: true,
                  value: formatPercent(_masteryThreshold * 100, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
                  child: Slider(
                    value: _masteryThreshold,
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    label: formatPercent(_masteryThreshold * 100, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
                    onChanged: (v) => setState(() => _masteryThreshold = v),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                dense: true,
                title: Text(l10n.requiredTopic),
                subtitle: Text(_isRequired
                  ? l10n.requiredTopicOn
                  : l10n.requiredTopicOff,
                  style: theme.textTheme.bodySmall),
                value: _isRequired,
                onChanged: (v) => setState(() => _isRequired = v),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(l10n.syllabusWeight(
                      formatDecimal(_syllabusWeight, localeName, minFractionDigits: 1, maxFractionDigits: 1)),
                      style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
              MergeSemantics(
                child: Semantics(
                  label: l10n.syllabusWeight(
                    formatDecimal(_syllabusWeight, localeName, minFractionDigits: 1, maxFractionDigits: 1),
                  ),
                  slider: true,
                  value: formatDecimal(_syllabusWeight, localeName, minFractionDigits: 1, maxFractionDigits: 1),
                  child: Slider(
                    value: _syllabusWeight,
                    min: 0.1,
                    max: 3.0,
                    divisions: 29,
                    label: formatDecimal(_syllabusWeight, localeName, minFractionDigits: 1, maxFractionDigits: 1),
                    onChanged: (v) => setState(() => _syllabusWeight = v),
                  ),
                ),
              ),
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
          onPressed: () => Navigator.pop(context, _buildDependency()),
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
