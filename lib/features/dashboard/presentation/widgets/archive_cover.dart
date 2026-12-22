import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/theme/r99_shapes.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/widgets/r99/r99_marks.dart';
import 'package:studyking/core/widgets/r99/r99_scene.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Opening plate of the dashboard in the 1999 interface.
///
/// Everything on it is real: today's date, the time on the tower, the reviews
/// that are due and the student's own totals. Figures that do not exist yet
/// are left out instead of being shown as zero.
class ArchiveCover extends StatelessWidget {
  const ArchiveCover({
    super.key,
    required this.style,
    required this.stats,
    required this.dueReviews,
    required this.onPractice,
    required this.onFocus,
    this.clock = DateTime.now,
  });

  final R99Style style;
  final OverallStats? stats;
  final int dueReviews;
  final VoidCallback onPractice;
  final VoidCallback onFocus;
  final DateTime Function() clock;

  /// Wide enough to set the text beside the tower.
  static const double _wideFrom = 680;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= _wideFrom;
      final shape = R99CutBorder(
        side: BorderSide(color: style.lineStrong),
        cut: 22,
        ticks: true,
      );
      return DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: ShapeDecoration(shape: shape),
        child: ClipPath(
          clipper: ShapeBorderClipper(
            shape: shape,
            textDirection: Directionality.of(context),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: R99Scene(style: style, clock: clock),
              ),
              Positioned.fill(child: _scrim(wide)),
              if (!wide)
                Positioned(
                  top: 28,
                  left: 14,
                  child: R99Spine(
                    text: _spine(context),
                    color: style.text.withValues(alpha: 0.75),
                  ),
                ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: wide ? 420 : 0,
                  minWidth: double.infinity,
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    wide ? 40 : 22,
                    wide ? 32 : 300,
                    wide ? 40 : 22,
                    wide ? 32 : 24,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.bottomStart,
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: wide
                            ? constraints.maxWidth * 0.5
                            : double.infinity,
                      ),
                      child: _text(context, wide),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  String _spine(BuildContext context) =>
      '${AppLocalizations.of(context)!.appTitle} · ${romanYear(clock().year)}';

  Widget _scrim(bool wide) {
    final ground = style.isDark ? style.backgroundDeep : style.background;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: wide
                ? AlignmentDirectional.centerStart
                : Alignment.bottomCenter,
            end: wide ? AlignmentDirectional.centerEnd : Alignment.topCenter,
            colors: [
              ground.withValues(alpha: 0.94),
              ground.withValues(alpha: wide ? 0.78 : 0.9),
              ground.withValues(alpha: 0),
            ],
            stops: wide ? const [0, 0.32, 0.64] : const [0, 0.42, 0.72],
          ),
        ),
      ),
    );
  }

  Widget _text(BuildContext context, bool wide) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final now = clock();
    final figures = _figures(l10n);
    final title = wide
        ? theme.textTheme.displayMedium
        : theme.textTheme.displaySmall;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Enter(order: 0, child: _date(context, l10n, now)),
        const SizedBox(height: 14),
        _Enter(order: 1, child: Text(l10n.archiveCoverTitle, style: title)),
        if (dueReviews > 0) ...[
          const SizedBox(height: 8),
          _Enter(
            order: 2,
            child: Text(
              l10n.reviewsDueCount(dueReviews),
              style: theme.textTheme.bodyLarge?.copyWith(
                color: style.accentText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        const SizedBox(height: 22),
        _Enter(
          order: 3,
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              FilledButton(
                onPressed: onPractice,
                child: Text(l10n.startPractice),
              ),
              OutlinedButton(onPressed: onFocus, child: Text(l10n.focusTab)),
            ],
          ),
        ),
        if (figures.isNotEmpty) ...[
          const SizedBox(height: 26),
          _Enter(
            order: 4,
            child: _Figures(style: style, figures: figures),
          ),
        ],
      ],
    );
  }

  Widget _date(BuildContext context, AppLocalizations l10n, DateTime now) {
    final kicker = R99Type.kicker(style.text, size: 12);
    final weekday = DateFormat.EEEE(l10n.localeName).format(now);
    final month = DateFormat.yMMMM(l10n.localeName).format(now);
    return Semantics(
      label: DateFormat.yMMMMEEEEd(l10n.localeName).format(now),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 14,
        children: [
          Text(
            '${now.day}',
            // Already display size: growing it further would push the month out.
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 1.2),
            style: R99Type.style(
              size: 76,
              color: style.text,
              height: 0.9,
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.2
                ..color = style.text.withValues(alpha: 0.85),
            ),
          ),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(weekday.toUpperCase(), style: kicker),
                const SizedBox(height: 2),
                Text(
                  month.toUpperCase(),
                  style: kicker.copyWith(color: style.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<(String, String)> _figures(AppLocalizations l10n) {
    final stats = this.stats;
    if (stats == null || stats.isEmpty) return const [];
    final locale = l10n.localeName;
    return [
      if (stats.totalAttempts > 0)
        (formatPercentWhole(stats.accuracy.toDouble(), locale), l10n.accuracy),
      if (stats.totalStudyTimeHours > 0)
        (
          '${formatDecimal(stats.totalStudyTimeHours.toDouble(), locale, minFractionDigits: 0, maxFractionDigits: 1)}${l10n.hoursUnit}',
          l10n.studyTime,
        ),
      if (stats.topicsStudied > 0)
        (formatCompactNumber(stats.topicsStudied, locale), l10n.topics),
    ];
  }
}

class _Figures extends StatelessWidget {
  const _Figures({required this.style, required this.figures});

  final R99Style style;
  final List<(String, String)> figures;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: style.lineStrong)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Wrap(
          spacing: 32,
          runSpacing: 12,
          children: [
            for (final (value, label) in figures)
              MergeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      value,
                      style: text.headlineSmall?.copyWith(
                        fontFeatures: R99Type.tabular,
                        height: 1.1,
                      ),
                    ),
                    Text(
                      label,
                      style: text.bodySmall?.copyWith(color: style.textMuted),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Fades a line in and lifts it into place, a beat after the line above it.
class _Enter extends StatelessWidget {
  const _Enter({required this.order, required this.child});

  final int order;
  final Widget child;

  static const int _stagger = 80;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final total = R99Motion.enter.inMilliseconds + _stagger * order;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(_stagger * order / total, 1, curve: R99Motion.enterCurve),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, R99Motion.shift * (1 - t)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
