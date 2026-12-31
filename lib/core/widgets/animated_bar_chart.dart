import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/theme/r99_shapes.dart';
import 'package:studyking/core/theme/n77_shapes.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class AnimatedBarChart extends StatefulWidget {
  final Map<String, int> data;
  final Color? accentColor;
  final double minBarHeight;
  final double maxBarHeight;
  final double? barWidth;
  final double borderRadius;
  final String? yAxisLabel;
  final bool showValueTooltips;
  final bool reduceMotion;
  final double maxBarWidth;
  final Set<String> gapWeeks;
  final String Function(String day, int count)? semanticsLabelBuilder;

  const AnimatedBarChart({
    super.key,
    required this.data,
    this.accentColor,
    this.minBarHeight = 40,
    this.maxBarHeight = 120,
    this.barWidth,
    this.borderRadius = 6,
    this.yAxisLabel,
    this.showValueTooltips = true,
    this.reduceMotion = false,
    this.maxBarWidth = 48,
    this.gapWeeks = const {},
    this.semanticsLabelBuilder,
  });

  static const double minBarWidth = 24;
  static const double _barGap = 8;
  static const double _zeroHeight = 3;
  static const double _minPositiveHeight = 6;

  @override
  State<AnimatedBarChart> createState() => _AnimatedBarChartState();
}

class _AnimatedBarChartState extends State<AnimatedBarChart> {
  Map<String, double> _previousHeights = {};

  double _computeBarWidth(double availableWidth) {
    if (widget.barWidth != null) return widget.barWidth!;
    final count = widget.data.length;
    if (count == 0) return AnimatedBarChart.minBarWidth;
    final computed = (availableWidth - 8 * (count - 1)) / count;
    return computed.clamp(AnimatedBarChart.minBarWidth, widget.maxBarWidth);
  }

  Widget _buildBar(BuildContext context, double height, String day, int count, ThemeData theme, double barWidth, Color accentColor) {
    final isGap = widget.gapWeeks.contains(day);
    final archive = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);
    final rest = archive?.textFaint ?? city?.lineStrong;
    if (rest != null && !isGap) {
      // A stroke for a day with work, a dash on the line for one without.
      return SizedBox(
        height: height,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: AnimatedContainer(
            duration: widget.reduceMotion ? Duration.zero : Timeouts.barChartAnimation,
            curve: Curves.easeOutCubic,
            width: city == null ? 14 : 22,
            height: count > 0 ? height : 2,
            color: count > 0 ? accentColor : rest,
          ),
        ),
      );
    }
    if (isGap) {
      return _GapMark(
        key: ValueKey('gap_$day'),
        width: barWidth,
        radius: widget.borderRadius,
      );
    }
    Widget bar(double value) => Container(
      key: ValueKey('fill_$day'),
      width: barWidth,
      height: value,
      decoration: BoxDecoration(
        color: count > 0 ? accentColor : theme.colorScheme.outline,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.resolve(widget.borderRadius)),
        ),
      ),
    );
    if (widget.reduceMotion) return bar(height);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(
        begin: _previousHeights[day] ?? 0,
        end: height,
      ),
      duration: Timeouts.barChartAnimation,
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => bar(value),
    );
  }

  @override
  void didUpdateWidget(AnimatedBarChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) {
      final styled =
          R99Style.maybeOf(context) != null || N77Style.maybeOf(context) != null;
      final maxCount = oldWidget.data.values.fold(1, math.max);
      _previousHeights = {
        for (final e in oldWidget.data.entries)
          e.key: _computeHeight(e.value, maxCount, styled),
      };
    }
  }

  /// The basic bars start at zero, so their heights compare as their values
  /// do; a small count keeps a sliver that still reads as activity.
  double _computeHeight(int count, int maxCount, bool styled) {
    if (styled) {
      return widget.minBarHeight +
          (count / maxCount * (widget.maxBarHeight - widget.minBarHeight));
    }
    if (count <= 0) return AnimatedBarChart._zeroHeight;
    return math.max(AnimatedBarChart._minPositiveHeight, count / maxCount * widget.maxBarHeight);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final accentColor = widget.accentColor ?? theme.colorScheme.primary;
    final rawMax = widget.data.values.isNotEmpty
        ? widget.data.values.reduce((a, b) => a > b ? a : b)
        : 0;
    final maxCount = rawMax > 0 ? rawMax : 1;
    final archive = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);

    return Container(
      padding: ResponsiveUtils.cardPadding(context),
      decoration: archive != null
          ? ShapeDecoration(shape: R99RuleBorder(color: archive.lineStrong))
          : city != null
          ? ShapeDecoration(
              color: city.panel,
              shape: N77CutBorder(
                side: BorderSide(color: city.line),
                cuts: const N77Cuts.end(12),
              ),
            )
          : BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: AppRadius.circularSm,
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.yAxisLabel != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                widget.yAxisLabel!,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          LayoutBuilder(
            builder: (context, constraints) {
              final styled = archive != null || city != null;
              var barWidth = _computeBarWidth(constraints.maxWidth);
              var slotWidth = barWidth;
              final count = widget.data.length;
              if (!styled && widget.barWidth == null && count > 0) {
                // Each category gets its own column, apart from its
                // neighbours, without spreading a short series over a
                // whole desktop card.
                slotWidth = math.max(
                  1,
                  math.min(
                    (constraints.maxWidth - AnimatedBarChart._barGap * (count - 1)) / count,
                    widget.maxBarWidth * 2,
                  ),
                );
                barWidth = math.min(slotWidth, widget.maxBarWidth);
              }
              final totalBarWidth = widget.data.length * barWidth + 8 * (widget.data.length - 1);
              final surplus = (constraints.maxWidth - totalBarWidth).clamp(0.0, double.infinity);
              return Row(
                mainAxisAlignment: !styled || (archive == null && surplus > 0) ? MainAxisAlignment.center : MainAxisAlignment.spaceAround,
                spacing: styled ? 0 : AnimatedBarChart._barGap,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: widget.data.keys.map((day) {
                  final count = widget.data[day] ?? 0;
                  final height = _computeHeight(count, maxCount, styled);

                  final isGapWeek = widget.gapWeeks.contains(day);
                  final gapLabel = l10n?.noActivity ?? 'No activity';
                  // Grouped digits for the current locale (e.g. 1.234 in es)
                  // instead of invariant raw ints in labels and semantics.
                  final countLabel = formatDecimal(
                    count.toDouble(),
                    l10n?.localeName ?? 'en',
                    minFractionDigits: 0,
                    maxFractionDigits: 0,
                  );
                  return Semantics(
                    label: widget.semanticsLabelBuilder != null
                        ? widget.semanticsLabelBuilder!(day, count)
                        : isGapWeek
                              ? gapLabel
                              : '$day: $countLabel ${l10n?.sessionsLabel ?? 'sessions'}',
                    value: isGapWeek ? gapLabel : countLabel,
                    child: SizedBox(
                      width: slotWidth,
                      child: Column(
                        key: ValueKey('bar_$day'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.showValueTooltips && count > 0)
                            Tooltip(
                              message: countLabel,
                              child: Text(
                                countLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: styled ? accentColor : theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                          const SizedBox(height: 4),
                          _buildBar(context, height, day, count, theme, barWidth, accentColor),
                          const SizedBox(height: 6),
                          // Shrinks rather than cuts a day name that is
                          // wider than its column at large text sizes.
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              day,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                              textAlign: TextAlign.center,
                              maxLines: 1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// A week the student was away: an open, dashed column with a dash in it, so
/// that it reads as neither a zero nor a value, with or without color.
class _GapMark extends StatelessWidget {
  const _GapMark({super.key, required this.width, required this.radius});

  final double width;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return CustomPaint(
      size: Size(width, MediaQuery.textScalerOf(context).scale(24)),
      painter: _GapPainter(color, AppRadius.resolve(radius)),
    );
  }
}

class _GapPainter extends CustomPainter {
  const _GapPainter(this.color, this.radius);

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(.75),
          Radius.circular(radius),
        ),
      );
    for (final metric in outline.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += 7) {
        canvas.drawPath(metric.extractPath(at, at + 4), paint);
      }
    }
    final center = size.center(Offset.zero);
    canvas.drawLine(
      center - Offset(size.width * .2, 0),
      center + Offset(size.width * .2, 0),
      paint..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(_GapPainter old) =>
      color != old.color || radius != old.radius;
}
