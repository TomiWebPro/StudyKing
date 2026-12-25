import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/utils/color_utils.dart';

const double _labelGap = 6;

TextStyle? _labelStyle(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.labelMedium?.copyWith(
    color: theme.colorScheme.onSurfaceVariant,
  );
}

class ChartLegendEntry extends StatelessWidget {
  const ChartLegendEntry({
    super.key,
    required this.label,
    required this.color,
    this.outlined = false,
  }) : _compact = false;

  const ChartLegendEntry.compact({
    super.key,
    required this.label,
    required this.color,
  }) : _compact = true,
       outlined = false;

  final String label;
  final Color color;
  final bool outlined;
  final bool _compact;

  @override
  Widget build(BuildContext context) {
    final size = _compact ? 8.0 : 10.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: _labelGap,
      children: [
        SizedBox.square(
          dimension: size,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: outlined ? null : color,
              border: outlined ? Border.all(color: color) : null,
              borderRadius: BorderRadius.circular(AppRadius.mark),
            ),
          ),
        ),
        Flexible(child: Text(label, style: _labelStyle(context))),
      ],
    );
  }
}

class ChartLegendRamp extends StatelessWidget {
  static const double _swatchGap = 2;

  const ChartLegendRamp({
    super.key,
    required this.lowLabel,
    required this.highLabel,
    required this.colors,
    required this.cellSize,
  });

  final String lowLabel;
  final String highLabel;
  final List<Color> colors;
  final double cellSize;

  @override
  Widget build(BuildContext context) {
    final labelStyle = _labelStyle(context);
    return Wrap(
      spacing: _labelGap,
      runSpacing: _labelGap,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(lowLabel, style: labelStyle),
        Wrap(
          spacing: _swatchGap,
          runSpacing: _swatchGap,
          children: [
            for (final (level, color) in colors.indexed)
              ChartRampSwatch(color: color, size: cellSize, level: level),
          ],
        ),
        Text(highLabel, style: labelStyle),
      ],
    );
  }
}

/// Shared by the heatmap grid and its legend so their marks match.
class ChartRampSwatch extends StatelessWidget {
  const ChartRampSwatch({
    super.key,
    required this.color,
    required this.size,
    required this.level,
    this.selected = false,
  });

  final Color color;
  final double size;
  final int level;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ink = ColorUtils.contrastingTextColor(color);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.bottomCenter,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppRadius.mark),
        // The outline distinguishes an empty day from its background.
        border: selected
            ? Border.all(color: ink, width: 2)
            : level == 0
            ? Border.all(color: ink.withValues(alpha: .28))
            : null,
      ),
      child: level == 0
          ? null
          : Container(
              width: size * 0.35,
              height: size * level / 5,
              margin: const EdgeInsets.only(bottom: 1),
              color: ink,
            ),
    );
  }
}
