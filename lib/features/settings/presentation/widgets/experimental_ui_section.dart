import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/app_ui_style.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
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

  /// The style that is on screen.
  AppUiStyle get _shown =>
      enabled && !highContrast ? selected : AppUiStyle.standard;

  /// Runs [change], behind the way into [next] if that is what it brings on
  /// screen.
  void _apply(BuildContext context, VoidCallback change, AppUiStyle next) {
    final stage = R99Stage.maybeOf(context);
    if (highContrast || next == _shown || stage == null) {
      change();
    } else {
      stage.enter(next, onCovered: change);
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
            value ? selected : AppUiStyle.standard,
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
                if (_shown != AppUiStyle.standard &&
                    !MediaQuery.disableAnimationsOf(context))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextButton.icon(
                      onPressed: () => R99Stage.maybeOf(context)?.enter(_shown),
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
      preview: const CustomPaint(painter: _StandardPreviewPainter()),
      onTap: () => onStyleSelected(AppUiStyle.standard),
    );
    final brightness = Theme.of(context).brightness;
    final archive = _StyleCard(
      name: l10n.interfaceStyle1999,
      description: l10n.interfaceStyle1999Description,
      selected: selected == AppUiStyle.archive1999,
      preview: _ArchivePreview(
        style: R99Style.forBrightness(brightness),
      ),
      onTap: () => _apply(
        context,
        () => onStyleSelected(AppUiStyle.archive1999),
        AppUiStyle.archive1999,
      ),
    );
    final city = _StyleCard(
      name: l10n.interfaceStyle2077,
      description: l10n.interfaceStyle2077Description,
      selected: selected == AppUiStyle.city2077,
      preview: _CityPreview(style: N77Style.forBrightness(brightness)),
      onTap: () => _apply(
        context,
        () => onStyleSelected(AppUiStyle.city2077),
        AppUiStyle.city2077,
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final width = constraints.maxWidth / scale;
        if (width < 300) {
          return Column(spacing: 12, children: [standard, archive, city]);
        }
        Widget row(List<Widget> cards) => IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [for (final card in cards) Expanded(child: card)],
          ),
        );
        if (width >= 540) return row([standard, archive, city]);
        return Column(
          spacing: 12,
          children: [
            row([standard, archive]),
            city,
          ],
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
  final Widget preview;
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
                    child: RepaintBoundary(child: preview),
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

/// The 1999 interface in miniature: its own room with the year on the wall.
class _ArchivePreview extends StatelessWidget {
  const _ArchivePreview({required this.style});

  final R99Style style;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: style.background,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          R99Plate.home.asset(style.brightness),
          fit: BoxFit.cover,
          alignment: const Alignment(0.3, -0.25),
          cacheWidth: 960,
          filterQuality: FilterQuality.medium,
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                style.background.withValues(alpha: 0.7),
                style.background.withValues(alpha: 0),
              ],
              stops: const [0, 0.55],
            ),
          ),
        ),
        Positioned(
          left: 14,
          bottom: 10,
          child: Text(
            '1999',
            textScaler: TextScaler.noScaling,
            style: R99Type.style(
              size: 34,
              color: style.text,
              weight: FontWeight.w600,
              height: 1,
            ),
          ),
        ),
      ],
    ),
  );
}

/// The 2077 interface in miniature: its own room with the year on the wall.
class _CityPreview extends StatelessWidget {
  const _CityPreview({required this.style});

  final N77Style style;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: style.ground,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          'assets/n77/preview_${style.isDark ? 'night' : 'day'}.jpg',
          fit: BoxFit.cover,
          alignment: const Alignment(0, -0.5),
          filterQuality: FilterQuality.medium,
        ),
        Positioned(
          left: 14,
          bottom: 10,
          child: Text(
            '2077',
            textScaler: TextScaler.noScaling,
            style: N77Type.style(size: 32, color: style.text, height: 1),
          ),
        ),
      ],
    ),
  );
}
