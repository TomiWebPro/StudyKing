import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:intl/intl.dart' as intl;
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';

class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.unit,
    this.accent,
    this.startAligned = false,
    this.valueColor,
    this.minLabelHeight = 0,
    this.valueScale,
    this.iconBadge = false,
  });

  final IconData icon;
  final String label;
  final String value;

  /// Optional suffix painted next to [value] in a smaller, muted style, e.g.
  /// the `h` of an hours figure. Word-like units only: `%` and compact
  /// suffixes (`K`, `mil`) stay part of [value].
  final String? unit;
  final Color? accent;
  final bool startAligned;
  final Color? valueColor;
  final double minLabelHeight;

  /// Shared scale for the value text so sibling tiles keep one effective KPI
  /// size. Null keeps the per-value [FittedBox] behaviour.
  final double? valueScale;

  /// Sets the icon on a soft tint of its accent, so that the accent marks the
  /// figure without colouring the whole tile.
  final bool iconBadge;

  /// The tint around the icon of an [iconBadge].
  static const double badgeInset = 5;

  /// Keep the three figures aligned when they fit. In narrow layouts give
  /// each label a full row so scaled words never collide with their neighbors.
  static Widget group(List<StatTile> tiles) => LayoutBuilder(
    builder: (context, constraints) {
      final font = Theme.of(context).textTheme.bodySmall!.fontSize!;
      final labelSize = MediaQuery.textScalerOf(context).scale(font);
      if (constraints.maxWidth / tiles.length < labelSize * 7.5) {
        return Column(
          spacing: 8,
          children: [for (final tile in tiles) tile._inline(context)],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final tile in tiles) Expanded(child: tile)],
        ),
      );
    },
  );

  Widget _inline(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      spacing: 8,
      children: [
        _icon(context),
        Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * .34,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text.rich(
              _valueSpan(context),
              maxLines: 1,
              softWrap: false,
              textDirection: _valueDirection,
            ),
          ),
        ),
      ],
    );
  }

  /// A figure reads in the direction of its own writing: in a right-to-left
  /// layout "12,5 h" must not turn into "h 12,5".
  TextDirection get _valueDirection =>
      intl.Bidi.detectRtlDirectionality('$value${unit ?? ''}')
      ? TextDirection.rtl
      : TextDirection.ltr;

  /// [value] in the KPI style plus the optional [unit] span. One rich span
  /// keeps both on a single baseline inside the shared `FittedBox`.
  TextSpan _valueSpan(BuildContext context) {
    final theme = Theme.of(context);
    final unitText = unit;
    final valueStyle = AppTheme.kpiStyle(context, color: valueColor);
    final scale = valueScale;
    return TextSpan(
      text: value,
      style: scale == null
          ? valueStyle
          : valueStyle?.apply(fontSizeFactor: scale),
      children: [
        if (unitText != null)
          TextSpan(
            text: unitText,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }

  Widget _icon(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = accent ?? colors.primary;
    final glyph = Icon(
      icon,
      size: ResponsiveUtils.iconSize(context, AppIconSize.inline),
      color: color,
    );
    if (!iconBadge) return glyph;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppTheme.surfaceTint(colors, color),
        borderRadius: AppRadius.circularSm,
      ),
      child: Padding(padding: const EdgeInsets.all(badgeInset), child: glyph),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (R99Style.maybeOf(context) case final archive?) {
      return R99Figure(
        style: archive,
        value: value,
        unit: unit,
        label: label,
        color: valueColor,
        scale: valueScale ?? 1,
        minLabelHeight: minLabelHeight,
        ruled: false,
      );
    }
    if (N77Style.maybeOf(context) case final city?) {
      return N77Figure(
        style: city,
        value: value,
        unit: unit,
        label: label,
        color: valueColor,
        scale: valueScale,
        minLabelHeight: minLabelHeight,
        framed: false,
      );
    }
    final theme = Theme.of(context);
    final alignment = startAligned ? TextAlign.start : TextAlign.center;
    final figure = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text.rich(
        _valueSpan(context),
        maxLines: 1,
        softWrap: false,
        textAlign: alignment,
        textDirection: _valueDirection,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: startAligned
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      spacing: 4,
      children: [
        _icon(context),
        figure,
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: minLabelHeight),
          child: Text(
            label,
            textAlign: alignment,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
