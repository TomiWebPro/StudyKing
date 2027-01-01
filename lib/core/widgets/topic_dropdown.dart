import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class TopicDropdown extends StatelessWidget {
  const TopicDropdown({
    super.key,
    required this.topics,
    required this.subjectId,
    required this.topicId,
    required this.onChanged,
  });

  final List<Topic> topics;
  final String subjectId;
  final String topicId;
  final ValueChanged<String> onChanged;

  static String validId(List<Topic> topics, String subjectId, String id) {
    return topics.any(
          (t) => t.id == id && (subjectId.isEmpty || t.subjectId == subjectId),
        )
        ? id
        : '';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final labels = {
      '': l10n.none,
      for (final topic in topics)
        if (topic.id.isNotEmpty &&
            (subjectId.isEmpty || topic.subjectId == subjectId))
          topic.id: topic.title,
    };
    final dropdown = safeDropdown<String>(
      items: [
        for (final entry in labels.entries)
          DropdownMenuItem(
            value: entry.key,
            child: Text(
              entry.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      current: topicId,
      fallback: '',
    );
    return DropdownButtonFormField<String>(
      initialValue: dropdown.value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: l10n.topics,
        border: const OutlineInputBorder(),
      ),
      items: dropdown.items,
      onChanged: (id) => onChanged(id ?? ''),
    );
  }
}
