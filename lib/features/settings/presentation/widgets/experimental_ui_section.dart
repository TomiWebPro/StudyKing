import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/app_ui_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_dial.dart';
import 'package:studyking/core/widgets/r99/r99_scene.dart';
import 'package:studyking/core/widgets/r99/r99_stage.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Experimental mode switch and, while it is on, the interface style choice.
class ExperimentalUiSection extends StatelessWidget {
  const ExperimentalUiSection({
    super.key,
    required this.enabled,
    required this.selected,
    required this.highContrast,
    required this.onEnabledChanged,
    required this.onStyleSelected,
  });

  final bool enabled;
  final AppUiStyle selected;

  /// High contrast keeps the standard interface: an accessibility setting
  /// must not lose to a decorative one.
  final bool highContrast;
  final ValueChanged<bool> onEnabledChanged;
  final ValueChanged<AppUiStyle> onStyleSelected;

  bool get _showing1999 =>
      enabled && selected == AppUiStyle.archive1999 && !highContrast;

  /// Runs [change], behind the rewind if it is what brings the 1999
  /// interface on screen.
  void _apply(
    BuildContext context,
    VoidCallback change, {
    required bool enters1999,
  }) {
    final stage = R99Stage.maybeOf(context);
    if (enters1999 && !highContrast && !_showing1999 && stage != null) {
      stage.rewind(onCovered: change);
    } else {
      change();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.science_outlined),
          title: Text(l10n.experimentalMode),
          subtitle: Text(l10n.experimentalModeDescription),
          value: enabled,
          onChanged: (value) => _apply(
            context,
            () => onEnabledChanged(value),
            enters1999: value && selected == AppUiStyle.archive1999,
          ),
        ),
        if (enabled)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _choices(context, l10n),
                if (highContrast) ...[
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: AppIconSize.inline,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      Expanded(
                        child: Text(
                          l10n.interfaceStyleHighContrastNote,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ],
                if (_showing1999 && !MediaQuery.disableAnimationsOf(context))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextButton.icon(
                      onPressed: () => R99Stage.maybeOf(context)?.rewind(),
                      icon: const Icon(Icons.replay),
                      label: Text(l10n.interfaceStyleReplay),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _choices(BuildContext context, AppLocalizations l10n) {
    final standard = _StyleCard(
      name: l10n.interfaceStyleStandard,
      description: l10n.interfaceStyleStandardDescription,
      selected: selected == AppUiStyle.standard,
      preview: const _StandardPreviewPainter(),
      onTap: () => onStyleSelected(AppUiStyle.standard),
    );
    final archive = _StyleCard(
      name: l10n.interfaceStyle1999,
      description: l10n.interfaceStyle1999Description,
      selected: selected == AppUiStyle.archive1999,
      preview: _ArchivePreviewPainter(
        style: R99Style.forBrightness(Theme.of(context).brightness),
      ),
      onTap: () => _apply(
        context,
        () => onStyleSelected(AppUiStyle.archive1999),
        enters1999: true,
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        if (constraints.maxWidth / scale < 300) {
          return Column(spacing: 12, children: [standard, archive]);
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Expanded(child: standard),
              Expanded(child: archive),
            ],
          ),
        );
      },
    );
  }
}

class _StyleCard extends StatelessWidget {
  const _StyleCard({
    required this.name,
    required this.description,
    required this.selected,
    required this.preview,
    required this.onTap,
  });

  final String name;
  final String description;
  final bool selected;
  final CustomPainter preview;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // The radio state, the tap and the text are one node for a screen reader.
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        button: true,
        child: Card(
          semanticContainer: false,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: selected ? null : onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 112,
                  child: ExcludeSemantics(
                    child: RepaintBoundary(
                      child: CustomPaint(painter: preview),
                    ),
                  ),
                ),
                Container(
                  height: 2,
                  color: selected ? colors.primary : colors.outlineVariant,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Icon(
                        selected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        size: AppIconSize.inline,
                        color: selected
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name, style: theme.textTheme.titleSmall),
                            const SizedBox(height: 2),
                            Text(description, style: theme.textTheme.bodySmall),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The standard interface in miniature. Its colours are the light theme's,
/// whatever style is active, so both cards always show what they stand for.
class _StandardPreviewPainter extends CustomPainter {
  const _StandardPreviewPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFF7F9F6),
    );
    final card = Paint()..color = const Color(0xFFFFFFFF);
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0xFFC6D7D1);
    void box(Rect rect, Paint paint, double radius) => canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      paint,
    );

    const pad = 14.0;
    final width = size.width - pad * 2;
    box(
      Rect.fromLTWH(pad, 14, width * 0.42, 9),
      Paint()..color = const Color(0xFF192D2C),
      4,
    );
    for (final (i, tint) in const [
      Color(0xFF00665D),
      Color(0xFF28567F),
      Color(0xFF89412C),
    ].indexed) {
      final tile = Rect.fromLTWH(
        pad + (width + 6) / 3 * i,
        33,
        (width - 12) / 3,
        28,
      );
      box(tile, Paint()..color = tint.withValues(alpha: 0.14), 6);
      box(
        Rect.fromLTWH(tile.left + 7, tile.top + 10, tile.width * 0.45, 7),
        Paint()..color = tint,
        3,
      );
    }
    final list = Rect.fromLTWH(pad, 69, width, size.height - 69 - 12);
    box(list, card, 8);
    box(list, edge, 8);
    box(
      Rect.fromLTWH(list.left + 10, list.top + 11, list.width * 0.5, 6),
      Paint()..color = const Color(0xFF425654),
      3,
    );
    box(
      Rect.fromLTWH(list.right - 36, list.top + 7, 26, 14),
      Paint()..color = const Color(0xFF00665D),
      5,
    );
  }

  @override
  bool shouldRepaint(_StandardPreviewPainter oldDelegate) => false;
}

/// The 1999 interface in miniature: the cover itself, scaled down.
class _ArchivePreviewPainter extends CustomPainter {
  const _ArchivePreviewPainter({required this.style});

  final R99Style style;

  @override
  void paint(Canvas canvas, Size size) {
    R99CityPainter(style: style).paint(canvas, size);
    final geometry = R99SceneGeometry(size);
    paintTowerDial(
      canvas,
      geometry.dialCenter,
      geometry.dialRadius,
      // The style's own hour: one minute to midnight.
      time: const DialTime.hours(11 + 59 / 60),
      style: style,
    );
    final ground = style.isDark ? style.backgroundDeep : style.background;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          colors: [ground.withValues(alpha: 0.85), ground.withValues(alpha: 0)],
          stops: const [0, 0.62],
        ).createShader(Offset.zero & size),
    );
    final year = TextPainter(
      text: TextSpan(
        text: '1999',
        style: R99Type.style(
          size: 34,
          color: style.text,
          weight: FontWeight.w600,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    year.paint(canvas, Offset(14, size.height - year.height - 20));
    canvas.drawRect(
      Rect.fromLTWH(14, size.height - 15, 30, 2),
      Paint()..color = style.accent,
    );
    year.dispose();
  }

  @override
  bool shouldRepaint(_ArchivePreviewPainter oldDelegate) =>
      oldDelegate.style != style;
}
