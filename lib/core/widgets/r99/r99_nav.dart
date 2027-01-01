import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/r99_shapes.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/widgets/r99/r99_conductor.dart';
import 'package:studyking/core/widgets/r99/r99_marks.dart';
import 'package:studyking/core/widgets/r99/r99_spring.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Side navigation of the 1999 interface: a column of diamonds. The current
/// one opens into a second, outlined diamond; there is no filled pill.
class R99Rail extends StatelessWidget {
  const R99Rail({
    super.key,
    required this.style,
    required this.selectedIndex,
    required this.onSelected,
    required this.items,
    required this.year,
    this.running,
  });

  final R99Style style;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// The names of the destinations. They are always there, so nothing has to
  /// pop up over the next one to repeat them.
  final List<String> items;
  final int year;

  /// The destination where a clock runs, and what is left on it.
  final (int, ValueListenable<Duration?>)? running;

  static double widthIn(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(132).clamp(132.0, 196.0) +
      MediaQuery.paddingOf(context).left;

  @override
  Widget build(BuildContext context) {
    final l10n = MaterialLocalizations.of(context);
    final width = widthIn(context);
    // The width holds the inset, so the page beside it starts where the room
    // reckons (#4160).
    return SizedBox(
      width: width,
      child: SafeArea(
        right: false,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      22,
                      20,
                      8,
                      28,
                    ),
                    child: R99Wordmark(style: style),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: IntrinsicHeight(
                      child: Stack(
                        children: [
                          R99Touch(
                            child: Column(
                              children: [
                                for (final (index, label) in items.indexed)
                                  // All of one height, so that the mark can go
                                  // from one to the next.
                                  Expanded(
                                    child: _RailItem(
                                      style: style,
                                      index: index,
                                      label: label,
                                      tabLabel: l10n.tabLabel(
                                        tabIndex: index + 1,
                                        tabCount: items.length,
                                      ),
                                      selected: index == selectedIndex,
                                      remaining: running?.$1 == index
                                          ? running?.$2
                                          : null,
                                      onTap: () => onSelected(index),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Positioned.fill(
                            child: _Traveller(
                              style: style,
                              index: selectedIndex,
                              count: items.length,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      22,
                      28,
                      0,
                      22,
                    ),
                    child: ExcludeSemantics(
                      child: Text(
                        romanYear(year),
                        textScaler: TextScaler.noScaling,
                        style: R99Type.micro(style.sand, size: 10),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RailItem extends StatefulWidget {
  const _RailItem({
    required this.style,
    required this.index,
    required this.label,
    required this.tabLabel,
    required this.selected,
    required this.remaining,
    required this.onTap,
  });

  final R99Style style;
  final int index;
  final String label;
  final String tabLabel;
  final bool selected;
  final ValueListenable<Duration?>? remaining;
  final VoidCallback onTap;

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool _hovered = false, _pressed = false;

  /// The number of the page, or the time that is left there.
  Widget _note(Duration? left) => Text(
    left == null
        ? '0${widget.index + 1}/'
        : formatTimer(left, l10n: AppLocalizations.of(context)),
    textScaler: TextScaler.noScaling,
    style: R99Type.voice(
      widget.selected || left != null
          ? widget.style.accentText
          : widget.style.finePrint,
      size: left == null ? 13 : 14,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    final selected = widget.selected;
    final color = selected || _pressed
        ? style.accentText
        : _hovered
        ? style.text
        : style.textMuted;
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          onTap: widget.onTap,
          onHover: (value) => setState(() => _hovered = value),
          onHighlightChanged: (value) => setState(() => _pressed = value),
          hoverColor: Colors.transparent,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 58),
            child: Row(
              children: [
                SizedBox(
                  width: 52,
                  height: 40,
                  child: CustomPaint(painter: _DiamondPainter(color)),
                ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedDefaultTextStyle(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 120),
                        style: R99Type.body(
                          size: 15,
                          color: color,
                          weight: selected ? FontWeight.w700 : FontWeight.w500,
                          spacing: 0.2,
                          height: 1.25,
                        ),
                        child: Text(
                          widget.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          semanticsLabel: '${widget.label}\n${widget.tabLabel}',
                        ),
                      ),
                      ExcludeSemantics(
                        child: switch (widget.remaining) {
                          final remaining? => ValueListenableBuilder(
                            valueListenable: remaining,
                            builder: (context, left, _) => _note(left),
                          ),
                          null => _note(null),
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DiamondPainter extends CustomPainter {
  const _DiamondPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => paintCurrentMark(
    canvas,
    Offset(size.width / 2 + 2, size.height / 2 - 6),
    color,
    open: 0,
  );

  @override
  bool shouldRepaint(_DiamondPainter oldDelegate) => oldDelegate.color != color;
}

/// The outline around the diamond of the current item. It goes along the
/// column when another one is chosen, and turns over once on the way.
class _Traveller extends StatelessWidget {
  const _Traveller({
    required this.style,
    required this.index,
    required this.count,
  });

  final R99Style style;
  final int index, count;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: index.toDouble()),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 520),
      curve: const R99SpringCurve(R99Swing(0.36, 0.62), 0.52),
      builder: (context, at, _) =>
          CustomPaint(painter: _TravellerPainter(style.accentText, at, count)),
    ),
  );
}

class _TravellerPainter extends CustomPainter {
  const _TravellerPainter(this.color, this.at, this.count);

  final Color color;
  final double at;
  final int count;

  @override
  void paint(Canvas canvas, Size size) {
    final row = size.height / count;
    canvas
      ..save()
      ..translate(28, row * (at + 0.5) - 6)
      // A quarter turn brings a diamond onto itself.
      ..rotate((at - at.floorToDouble()) * math.pi / 2 + 0.16)
      ..drawPath(
        r99Diamond(Offset.zero, 8.6),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = color,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_TravellerPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.at != at ||
      oldDelegate.count != count;
}
