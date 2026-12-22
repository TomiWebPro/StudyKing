import 'package:flutter/material.dart';
import 'package:studyking/core/theme/r99_shapes.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_marks.dart';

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
  });

  final R99Style style;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// Label and tooltip per destination.
  final List<(String, String)> items;
  final int year;

  static double widthIn(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(132).clamp(132.0, 196.0) +
      MediaQuery.paddingOf(context).left;

  @override
  Widget build(BuildContext context) {
    final l10n = MaterialLocalizations.of(context);
    final width = widthIn(context);
    return SafeArea(
      right: false,
      child: SizedBox(
        width: width,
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
                    child: Column(
                      children: [
                        for (final (index, (label, tooltip)) in items.indexed)
                          _RailItem(
                            style: style,
                            index: index,
                            label: label,
                            tooltip: tooltip,
                            tabLabel: l10n.tabLabel(
                              tabIndex: index + 1,
                              tabCount: items.length,
                            ),
                            selected: index == selectedIndex,
                            onTap: () => onSelected(index),
                          ),
                      ],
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
    required this.tooltip,
    required this.tabLabel,
    required this.selected,
    required this.onTap,
  });

  final R99Style style;
  final int index;
  final String label;
  final String tooltip;
  final String tabLabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    final selected = widget.selected;
    final still = MediaQuery.disableAnimationsOf(context);
    final color = selected
        ? style.accentText
        : _hovered
        ? style.text
        : style.textMuted;
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        button: true,
        child: Tooltip(
          message: widget.tooltip,
          excludeFromSemantics: true,
          child: InkWell(
            onTap: widget.onTap,
            onHover: (value) => setState(() => _hovered = value),
            hoverColor: Colors.transparent,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 58),
              child: Row(
                children: [
                  SizedBox(
                    width: 52,
                    height: 40,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: selected ? 1 : 0),
                      duration: still ? Duration.zero : R99Motion.hover,
                      curve: Curves.easeOutCubic,
                      builder: (context, open, _) => CustomPaint(
                        painter: _DiamondPainter(color: color, open: open),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          semanticsLabel: '${widget.label}\n${widget.tabLabel}',
                          style: R99Type.body(
                            size: 15,
                            color: color,
                            weight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            spacing: 0.2,
                            height: 1.25,
                          ),
                        ),
                        ExcludeSemantics(
                          child: Text(
                            '0${widget.index + 1}/',
                            textScaler: TextScaler.noScaling,
                            style: R99Type.voice(
                              selected ? style.accentText : style.textFaint,
                              size: 12,
                            ),
                          ),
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
      ),
    );
  }
}

class _DiamondPainter extends CustomPainter {
  const _DiamondPainter({required this.color, required this.open});

  final Color color;
  final double open;

  @override
  void paint(Canvas canvas, Size size) => paintCurrentMark(
    canvas,
    Offset(size.width / 2 + 2, size.height / 2 - 6),
    color,
    open: open,
  );

  @override
  bool shouldRepaint(_DiamondPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.open != open;
}
