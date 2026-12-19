import 'package:flutter/material.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class LessonDurationControl extends StatelessWidget {
  const LessonDurationControl({
    super.key,
    required this.minutes,
    required this.onChanged,
  });

  final int minutes;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final value = l10n.minutesValue(minutes);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(child: Text(l10n.scheduleDurationLabel(value))),
        const SizedBox(height: 4),
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.remove_circle_outline),
              tooltip: l10n.decreaseDuration,
              onPressed: minutes > 5 ? () => onChanged(minutes - 5) : null,
            ),
            Expanded(
              child: MergeSemantics(
                child: Semantics(
                  label: l10n.duration,
                  child: Slider(
                    value: minutes.toDouble(),
                    min: 5,
                    max: 180,
                    divisions: 35,
                    semanticFormatterCallback: (v) =>
                        l10n.minutesValue(v.round()),
                    onChanged: (v) => onChanged(v.round()),
                  ),
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.add_circle_outline),
              tooltip: l10n.increaseDuration,
              onPressed: minutes < 180 ? () => onChanged(minutes + 5) : null,
            ),
          ],
        ),
      ],
    );
  }
}
