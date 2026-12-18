import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/stat_tile.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'gradient_container.dart';

class MetricCard extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final Color accent;
  final Color? valueColor;
  final double minLabelHeight;
  final EdgeInsetsGeometry? padding;
  final double? valueScale;

  const MetricCard({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
    required this.accent,
    this.valueColor,
    this.minLabelHeight = 0,
    this.padding,
    this.valueScale,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '$label $value',
      excludeSemantics: true,
      child: GradientContainer(
        accent: accent,
        padding: padding ?? ResponsiveUtils.cardPadding(context),
        child: StatTile(
          icon: icon,
          label: label,
          minLabelHeight: minLabelHeight,
          value: value,
          accent: accent,
          valueColor: valueColor,
          valueScale: valueScale,
          startAligned: true,
        ),
      ),
    );
  }
}
