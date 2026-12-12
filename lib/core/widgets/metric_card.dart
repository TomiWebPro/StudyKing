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

  const MetricCard({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
    required this.accent,
    this.valueColor,
    this.minLabelHeight = 0,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label $value',
      excludeSemantics: true,
      child: GradientContainer(
        accent: accent,
        padding: ResponsiveUtils.cardPadding(context),
        child: StatTile(
          icon: icon,
          label: label,
          minLabelHeight: minLabelHeight,
          value: value,
          accent: accent,
          valueColor: valueColor,
          startAligned: true,
        ),
      ),
    );
  }
}
