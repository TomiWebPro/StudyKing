import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/l10n/generated/app_localizations.dart';

class LessonDurationControl extends StatelessWidget {
  const LessonDurationControl({
    super.key,
    required this.minutes,
    required this.onChanged,
  });

  final int minutes;
  final ValueChanged<int> onChanged;

  /// Single source for the duration bounds, shared with the mentor screen's
  /// `snapDuration` clamp so the slider and the proposal can never drift.
  static const int minMinutes = 5;
  static const int maxMinutes = 480;
  static const int stepMinutes = 5;
  static const int divisions = (maxMinutes - minMinutes) ~/ stepMinutes;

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
              onPressed: minutes > minMinutes
                  ? () => onChanged(minutes - stepMinutes)
                  : null,
            ),
            Expanded(
              child: MergeSemantics(
                child: Semantics(
                  label: l10n.duration,
                  child: Slider(
                    value: minutes.toDouble(),
                    min: minMinutes.toDouble(),
                    max: maxMinutes.toDouble(),
                    divisions: divisions,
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
              onPressed: minutes < maxMinutes
                  ? () => onChanged(minutes + stepMinutes)
                  : null,
            ),
          ],
        ),
      ],
    );
  }
}
