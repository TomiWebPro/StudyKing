import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/utils/responsive.dart';

/// The shared leading elements for document, entity and navigation rows.
abstract final class RowLeading {
  /// A row-leading glyph that follows the shared clamped text-scale rule.
  ///
  /// Scales with the user's text size up to 1.5x, exactly like StatTile and
  /// SectionHeader, so one text scale renders one icon scale. A dense row
  /// that must keep a fixed size passes one to [DirectionalChevron.size].
  static Widget icon(IconData glyph, {Color? color}) => Builder(
    builder: (context) => Icon(
      glyph,
      color: color,
      size: ResponsiveUtils.iconSize(context, AppIconSize.action),
    ),
  );

  static Widget avatar({
    required Widget child,
    Color? backgroundColor,
    bool compact = false,
  }) => CircleAvatar(
    radius: compact ? 16 : 20,
    backgroundColor: backgroundColor,
    child: IconTheme.merge(
      data: const IconThemeData(size: AppIconSize.inline),
      child: child,
    ),
  );

  /// The standard "opens a page" affordance for navigation rows.
  ///
  /// Paint it only when the row is interactive: a disabled row must not
  /// promise navigation it cannot perform.
  static Widget navChevron({
    required bool enabled,
    Color? color,
    double? size,
  }) => enabled
      ? DirectionalChevron(color: color, size: size)
      : const SizedBox.shrink();

  static Widget tile(BuildContext context, IconData glyph, Color color) {
    if (R99Style.maybeOf(context) case final archive?) {
      return SizedBox(width: 40, child: icon(glyph, color: archive.camel));
    }
    if (N77Style.maybeOf(context) case final city?) {
      final off = color == Theme.of(context).colorScheme.onSurfaceVariant;
      return N77Tile(
        style: city,
        icon: glyph,
        color: off ? city.textFaint : null,
      );
    }
    final size = MediaQuery.sizeOf(context).width >= 768 ? 56.0 : 48.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppTheme.surfaceTint(Theme.of(context).colorScheme, color),
        borderRadius: AppRadius.circularMd,
      ),
      alignment: Alignment.center,
      child: icon(glyph, color: color),
    );
  }
}

/// Resolve the glyph once. Material chevrons can also mirror themselves,
/// so paint the chosen direction in LTR to avoid a second flip.
///
/// The glyph follows the shared clamped text-scale rule by default (grows
/// with text up to 1.5x). Pass [size] for a dense row that must keep a fixed
/// glyph size: an explicit size is used verbatim and does not scale.
class DirectionalChevron extends StatelessWidget {
  const DirectionalChevron({super.key, this.color, this.size});
  final Color? color;
  final double? size;
  @override
  Widget build(BuildContext context) {
    if (R99Style.maybeOf(context) case final archive?) {
      return R99Chevrons(color: archive.camel);
    }
    return Icon(
      Directionality.of(context) == TextDirection.rtl
          ? Icons.chevron_left
          : Icons.chevron_right,
      textDirection: TextDirection.ltr,
      size: size ?? ResponsiveUtils.iconSize(context, AppIconSize.action),
      color: color,
    );
  }
}
