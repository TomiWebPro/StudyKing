import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

import 'package:studyking/core/utils/responsive.dart';

/// One metadata item rendered under a header title (a code chip or an
/// icon + label). [chromeWidth] is the horizontal chrome around the text
/// (padding + border), [chromeHeight] the vertical one; a leading icon adds
/// [leadingIconSize] + [gapAfterIcon] to the width.
class HeaderMetaItem {
  const HeaderMetaItem({
    required this.text,
    this.style,
    this.chromeWidth = 0,
    this.chromeHeight = 0,
    this.leadingIconSize = 0,
    this.gapAfterIcon = 0,
  });

  final String text;
  final TextStyle? style;
  final double chromeWidth;
  final double chromeHeight;
  final double leadingIconSize;
  final double gapAfterIcon;
}

/// Single authority for pinned-header extents: the app-bar toolbar band and
/// the tab strip that sits under it.
///
/// Screens with a plain single-line title use [ScreenAppBar.heightFor], which
/// delegates to [toolbar]. Screens with a custom header (leading avatar/back
/// button, trailing action, metadata lines) describe that content to
/// [customToolbar] instead of re-implementing the measurement with their own
/// `TextPainter` and magic arithmetic.
class ResponsiveHeaderExtent {
  const ResponsiveHeaderExtent._();

  /// Whether the title needs two lines at the current text scale on a phone.
  static bool largeMobile(BuildContext context) =>
      ResponsiveUtils.breakpointOf(context).isMobile &&
      MediaQuery.textScalerOf(context).scale(16) > 20;

  /// Default toolbar extent for a single-line title.
  static double toolbar(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    if (largeMobile(context)) {
      final title = Theme.of(context).textTheme.titleLarge!;
      return (scaler.scale(title.fontSize!) * (title.height ?? 1.4) * 2)
          .ceilToDouble()
          .clamp(kToolbarHeight, 120);
    }
    return scaler.scale(36).clamp(kToolbarHeight, 96);
  }

  /// Width left for the title once horizontal padding and the leading /
  /// trailing controls have taken their space.
  static double titleMaxWidth(
    BuildContext context, {
    double horizontalPadding = 0,
    double leadingWidth = 0,
    double trailingWidth = 0,
  }) {
    return math.max(
      80.0,
      MediaQuery.sizeOf(context).width -
          horizontalPadding -
          leadingWidth -
          trailingWidth,
    );
  }

  /// Toolbar extent for a custom header whose title can wrap up to
  /// [titleMaxLines] and whose row carries [leadingWidth] + [trailingWidth]
  /// of controls, with [metaItems] wrapping below the title.
  static double customToolbar(
    BuildContext context, {
    required String title,
    TextStyle? titleStyle,
    int titleMaxLines = 2,
    double leadingWidth = 0,
    double trailingWidth = 0,
    List<HeaderMetaItem> metaItems = const [],
    double metaSpacing = 8,
    double metaRunSpacing = 4,
    double metaGapAbove = 6,
    double minContentHeight = kMinInteractiveDimension,
    double verticalPadding = 24,
    double horizontalPadding = 0,
  }) {
    final availableWidth = titleMaxWidth(
      context,
      horizontalPadding: horizontalPadding,
      leadingWidth: leadingWidth,
      trailingWidth: trailingWidth,
    );
    final titlePainter = TextPainter(
      text: TextSpan(text: title, style: titleStyle),
      maxLines: titleMaxLines,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: availableWidth);

    var metaHeight = 0.0;
    if (metaItems.isNotEmpty) {
      metaHeight =
          metaGapAbove +
          metaWrapHeight(
            context,
            items: metaItems,
            availableWidth: availableWidth,
            spacing: metaSpacing,
            runSpacing: metaRunSpacing,
          );
    }

    final contentHeight = math.max(
      minContentHeight,
      titlePainter.height + metaHeight,
    );
    return (contentHeight + verticalPadding).ceilToDouble();
  }

  /// Height of the metadata [items] once wrapped into [availableWidth], with
  /// [spacing] between items of a row and [runSpacing] between rows.
  static double metaWrapHeight(
    BuildContext context, {
    required List<HeaderMetaItem> items,
    required double availableWidth,
    double spacing = 8,
    double runSpacing = 4,
  }) {
    final scaler = MediaQuery.textScalerOf(context);
    var rowWidth = 0.0;
    var rowHeight = 0.0;
    var total = 0.0;
    for (final item in items) {
      final painter = TextPainter(
        text: TextSpan(text: item.text, style: item.style),
        maxLines: 1,
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout();
      final itemWidth = math.min(
        availableWidth,
        painter.width +
            item.chromeWidth +
            (item.leadingIconSize > 0
                ? item.leadingIconSize + item.gapAfterIcon
                : 0),
      );
      final itemHeight =
          math.max(painter.height, item.leadingIconSize) + item.chromeHeight;
      if (rowWidth > 0 && rowWidth + spacing + itemWidth > availableWidth) {
        total += rowHeight + runSpacing;
        rowWidth = 0;
        rowHeight = 0;
      }
      rowWidth = rowWidth == 0 ? itemWidth : rowWidth + spacing + itemWidth;
      rowHeight = math.max(rowHeight, itemHeight);
    }
    return total + rowHeight;
  }

  /// Height of a single row of icon + label tabs at the current text scale.
  static double tabStrip(
    BuildContext context, {
    double minHeight = 44,
    double verticalPadding = 16,
  }) {
    final scaler = MediaQuery.textScalerOf(context);
    final labelStyle = Theme.of(context).textTheme.labelLarge;
    final labelLineHeight =
        scaler.scale(labelStyle?.fontSize ?? 14) * (labelStyle?.height ?? 1.4);
    return math
        .max(minHeight, labelLineHeight + verticalPadding)
        .ceilToDouble();
  }

  /// Extent of the whole pinned tab section: the strip plus its vertical
  /// padding and the divider below it.
  static double tabSection(
    BuildContext context, {
    double verticalPadding = 4,
    double dividerThickness = 1,
  }) {
    return tabStrip(context) + verticalPadding * 2 + dividerThickness;
  }
}
