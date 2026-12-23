import 'package:studyking/core/constants/app_radius.dart';
import 'package:flutter/material.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/widgets/stat_tile.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'gradient_container.dart';

class MetricCard extends StatelessWidget {
  final IconData icon;
  final String value;
  final String? unit;
  final String label;
  final Color accent;
  final Color? valueColor;
  final double minLabelHeight;
  final EdgeInsetsGeometry? padding;
  final double? valueScale;
  final bool startAligned;

  /// Pass a smaller radius when the tile sits inside another card (#290).
  final double borderRadius;

  const MetricCard({
    super.key,
    required this.icon,
    required this.value,
    this.unit,
    required this.label,
    required this.accent,
    this.valueColor,
    this.minLabelHeight = 0,
    this.padding,
    this.valueScale,
    this.startAligned = true,
    this.borderRadius = AppRadius.md,
  });

  @override
  Widget build(BuildContext context) {
    final unitText = unit;
    final archive = R99Style.maybeOf(context);
    return Semantics(
      container: true,
      label: unitText == null ? '$label $value' : '$label $value$unitText',
      excludeSemantics: true,
      child: archive != null
          ? R99Figure(
              style: archive,
              value: value,
              unit: unitText,
              label: label,
              color: valueColor,
              scale: valueScale ?? 1,
              minLabelHeight: minLabelHeight,
            )
          : GradientContainer(
              accent: accent,
              borderRadius: borderRadius,
              padding: padding ?? ResponsiveUtils.cardPadding(context),
              child: StatTile(
                icon: icon,
                label: label,
                minLabelHeight: minLabelHeight,
                value: value,
                unit: unitText,
                accent: accent,
                valueColor: valueColor ?? accent,
                valueScale: valueScale,
                startAligned: startAligned,
              ),
            ),
    );
  }
}
