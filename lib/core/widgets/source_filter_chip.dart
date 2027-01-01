import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

/// A removable filter chip for one selected source id.
///
/// Material only expands a chip's hit target to the 48dp minimum when
/// [MaterialTapTargetSize.padded] is in effect and the ambient
/// [VisualDensity] does not shrink it again ([VisualDensity.compact]
/// subtracts 8dp per axis). The three source-filter rows that existed
/// before this widget all opted out of both, leaving a ~28-36dp delete
/// target; centralizing the accessibility contract here keeps them from
/// drifting apart again (#3663).
class SourceFilterChip extends StatelessWidget {
  const SourceFilterChip({
    super.key,
    required this.label,
    required this.onDeleted,
    this.labelStyle,
    this.deleteIconSize,
  });

  /// Text shown inside the chip.
  final String label;

  /// Called when the delete affordance is activated.
  final VoidCallback onDeleted;

  /// Optional label style; the chip theme's label style applies when null.
  final TextStyle? labelStyle;

  /// Optional delete icon size; defaults to the Material chip icon size.
  final double? deleteIconSize;

  /// The chip's outer hit band, excluding any [VisualDensity] adjustment.
  static const double minHitBandHeight = 48;

  @override
  Widget build(BuildContext context) {
    return Chip(
      label: Text(label, style: labelStyle),
      deleteIcon: Icon(Icons.close, size: deleteIconSize),
      onDeleted: onDeleted,
      // Padded keeps the 48dp minimum hit band around the visual chip;
      // standard density stops desktop's compact density from shaving it
      // back down to 40dp. The visual chip body is unchanged.
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
    );
  }
}
