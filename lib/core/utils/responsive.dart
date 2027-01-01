import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';

/// How far text may scale, by the role it plays. This is the single owner of
/// the per-role caps: call sites ask for a role instead of re-deriving a
/// clamp from [MediaQuery.textScalerOf] inline.
enum TextScaleRole {
  /// Glyphs and glyph-sized decorations that must keep pace with the text
  /// around them (icons, progress rings).
  icon(1.5),

  /// Compact chrome labels in fixed-height slots (bottom navigation).
  label(1.35),

  /// Reading text: the documented app-wide 1.0-2.0 range.
  body(2.0);

  const TextScaleRole(this.maxScaleFactor);

  /// Largest multiple of the unscaled size this role may render at.
  final double maxScaleFactor;
}

enum ScreenBreakpoint {
  xs,
  sm,
  md,
  lg;

  bool get isXs => this == ScreenBreakpoint.xs;
  bool get isSm => this == ScreenBreakpoint.sm;
  bool get isMd => this == ScreenBreakpoint.md;
  bool get isLg => this == ScreenBreakpoint.lg;
  bool get isMobile =>
      this == ScreenBreakpoint.xs || this == ScreenBreakpoint.sm;
  bool get isTablet =>
      this == ScreenBreakpoint.md || this == ScreenBreakpoint.lg;
}

class ResponsiveUtils {
  static const double xsMax = 600;
  static const double smMax = 840;
  static const double mdMax = 1200;

  /// Windows less high than this are phones on their side.
  static const double shortMax = 480;

  static ScreenBreakpoint breakpointOf(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < xsMax) return ScreenBreakpoint.xs;
    if (width < smMax) return ScreenBreakpoint.sm;
    if (width < mdMax) return ScreenBreakpoint.md;
    return ScreenBreakpoint.lg;
  }

  /// Whether a short, wide window has more room beside the page than below it,
  /// so that navigation belongs at the side (#4331).
  static bool isShortLandscape(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width >= xsMax && size.height < shortMax;
  }

  /// Full-region loading indicator. Inline progress stays small. The ring
  /// keeps pace with text like an icon so a scaled label never overtakes it.
  static double loadingSize(BuildContext context) => scaleFor(
    context,
    TextScaleRole.icon,
    breakpointOf(context).isTablet ? 48 : 36,
  );

  // Widths describe the usable content between screen gutters. ScreenAppBar
  // and centeredPadding take these values directly. Use the form width for
  // Planner, Tutor and Mentor, the flow width for lists such as Lessons, and
  // the dashboard width for multi-column analytics.
  static const double formMaxWidth = 840;
  static const double flowMaxWidth = 1024;
  static const double dashboardMaxWidth = 1120;

  /// Tutor and Mentor paint edge-to-edge backgrounds and pad their own rows.
  /// Include both gutters in that outer box to align rows with the app bar.
  static double paddedFormWidth(BuildContext context) =>
      formMaxWidth + screenPadding(context).horizontal;

  static EdgeInsets centeredPadding(
    BuildContext context,
    EdgeInsets padding,
    double maxContentWidth,
  ) {
    final extra = math.max(
      0.0,
      (MediaQuery.sizeOf(context).width -
              padding.horizontal -
              maxContentWidth) /
          2,
    );
    return padding + EdgeInsets.symmetric(horizontal: extra);
  }

  /// Scales [base] for [role]: never below its 1.0x size, never above the
  /// role's cap.
  static double scaleFor(
    BuildContext context,
    TextScaleRole role,
    double base,
  ) => MediaQuery.textScalerOf(
    context,
  ).scale(base).clamp(base, base * role.maxScaleFactor);

  /// Applies [role]'s cap to every text style below [child].
  static Widget withTextScaleRole(TextScaleRole role, Widget child) =>
      MediaQuery.withClampedTextScaling(
        maxScaleFactor: role.maxScaleFactor,
        child: child,
      );

  static double iconSize(BuildContext context, double base) =>
      scaleFor(context, TextScaleRole.icon, base);

  /// Equal-height cards within each row. The final row shares all the width,
  /// unless [keepColumnWidth] holds its cards to the width of the others.
  static Widget cardRows(
    List<Widget> cards, {
    required int columns,
    double gap = 12,
    bool keepColumnWidth = false,
  }) {
    return Column(
      spacing: gap,
      children: [
        for (var start = 0; start < cards.length; start += columns)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: gap,
              children: [
                for (final card in cards.skip(start).take(columns))
                  Expanded(child: card),
                if (keepColumnWidth)
                  for (var i = cards.length - start; i < columns; i++)
                    const Expanded(child: SizedBox.shrink()),
              ],
            ),
          ),
      ],
    );
  }

  static double columnInset(BuildContext context, double width) =>
      math.max(0, (MediaQuery.sizeOf(context).width - width) / 2);

  /// How far everything stays from the edge of a phone. In 2077 titles, text
  /// and keys share one line with what the toolbar of the system keeps to.
  static double _edge(BuildContext context) =>
      N77Style.maybeOf(context) == null ? 12 : 16;

  static EdgeInsets screenPadding(BuildContext context) {
    final bp = breakpointOf(context);
    switch (bp) {
      case ScreenBreakpoint.xs:
        return EdgeInsets.all(_edge(context));
      case ScreenBreakpoint.sm:
        return const EdgeInsets.all(16);
      case ScreenBreakpoint.md:
        return const EdgeInsets.all(24);
      case ScreenBreakpoint.lg:
        return const EdgeInsets.all(32);
    }
  }

  static EdgeInsets sheetPadding(
    BuildContext context, {
    double vertical = 16,
  }) => EdgeInsets.symmetric(
    horizontal: math.max(16, screenPadding(context).left),
    vertical: vertical,
  );

  static EdgeInsets listPadding(BuildContext context) {
    final bp = breakpointOf(context);
    switch (bp) {
      case ScreenBreakpoint.xs:
        return EdgeInsets.symmetric(horizontal: _edge(context), vertical: 8);
      case ScreenBreakpoint.sm:
        return const EdgeInsets.symmetric(horizontal: 16, vertical: 8);
      case ScreenBreakpoint.md:
        return const EdgeInsets.symmetric(horizontal: 24, vertical: 12);
      case ScreenBreakpoint.lg:
        return const EdgeInsets.symmetric(horizontal: 32, vertical: 16);
    }
  }

  static EdgeInsets cardPadding(BuildContext context) {
    final bp = breakpointOf(context);
    switch (bp) {
      case ScreenBreakpoint.xs:
        return const EdgeInsets.all(12);
      case ScreenBreakpoint.sm:
        return const EdgeInsets.all(16);
      case ScreenBreakpoint.md:
        return const EdgeInsets.all(20);
      case ScreenBreakpoint.lg:
        return const EdgeInsets.all(20);
    }
  }

  static int gridCrossAxisCount(BuildContext context) {
    final bp = breakpointOf(context);
    switch (bp) {
      case ScreenBreakpoint.xs:
        return 2;
      case ScreenBreakpoint.sm:
        return 2;
      case ScreenBreakpoint.md:
        return 4;
      case ScreenBreakpoint.lg:
        return 4;
    }
  }

  static double horizontalSpacing(BuildContext context) {
    final bp = breakpointOf(context);
    switch (bp) {
      case ScreenBreakpoint.xs:
        return 8;
      case ScreenBreakpoint.sm:
        return 12;
      case ScreenBreakpoint.md:
        return 16;
      case ScreenBreakpoint.lg:
        return 20;
    }
  }

  static double verticalSpacing(BuildContext context) {
    final bp = breakpointOf(context);
    switch (bp) {
      case ScreenBreakpoint.xs:
        return 8;
      case ScreenBreakpoint.sm:
        return 12;
      case ScreenBreakpoint.md:
        return 16;
      case ScreenBreakpoint.lg:
        return 20;
    }
  }

  static double emptyStateIconSize(BuildContext context) {
    final bp = breakpointOf(context);
    switch (bp) {
      case ScreenBreakpoint.xs:
        return 64;
      case ScreenBreakpoint.sm:
        return 80;
      case ScreenBreakpoint.md:
        return 96;
      case ScreenBreakpoint.lg:
        return 96;
    }
  }

  static const double minTouchTarget = 48.0;

  static Widget ensureMinTouchTarget({
    required Widget child,
    VoidCallback? onTap,
  }) {
    return Semantics(
      button: onTap != null,
      child: SizedBox(
        width: minTouchTarget,
        height: minTouchTarget,
        child: Center(child: child),
      ),
    );
  }

  static Widget loaderInTouchTarget({
    double size = 20,
    double strokeWidth = 2,
  }) {
    return SizedBox(
      width: minTouchTarget,
      height: minTouchTarget,
      child: Center(
        child: SizedBox(
          width: size,
          height: size,
          child: LoadingIndicator(strokeWidth: strokeWidth),
        ),
      ),
    );
  }
}

extension ResponsiveContext on BuildContext {
  ScreenBreakpoint get breakpoint => ResponsiveUtils.breakpointOf(this);
  EdgeInsets get screenPadding => ResponsiveUtils.screenPadding(this);
  EdgeInsets get listPadding => ResponsiveUtils.listPadding(this);
  EdgeInsets get cardPadding => ResponsiveUtils.cardPadding(this);
}
