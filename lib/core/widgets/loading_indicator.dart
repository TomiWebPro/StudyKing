import 'package:flutter/material.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/r99/r99_marks.dart';
import 'package:studyking/core/widgets/shimmer_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class LoadingIndicator extends StatelessWidget {
  final String? message;
  final double strokeWidth;
  final Color? color;
  final String? semanticsLabel;

  /// Explicit square size for the spinner. When null the legacy sizing
  /// applies (12dp for hairline strokes, breakpoint size otherwise).
  final double? size;

  /// Whether this spinner announces itself as a live-region "Loading" node.
  ///
  /// On by default. Set to false when the surrounding loading state already
  /// announces once (e.g. a dashboard skeleton): the label stays readable by
  /// screen reader exploration, but it is not queued as a second
  /// announcement.
  final bool announce;

  const LoadingIndicator({
    super.key,
    this.message,
    this.strokeWidth = 4,
    this.color,
    this.semanticsLabel,
    this.size,
    this.announce = true,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final archive = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);
    return Semantics(
      liveRegion: announce,
      excludeSemantics: true,
      label: semanticsLabel ?? message ?? l10n?.loading ?? 'Loading',
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox.square(
                dimension:
                    size ??
                    (strokeWidth <= 2
                        ? 12
                        : ResponsiveUtils.loadingSize(context)),
                child: archive != null
                    ? Center(
                        child: R99Pulse(
                          color: color ?? archive.accentText,
                          size: strokeWidth <= 2 ? 14 : 30,
                        ),
                      )
                    : city != null
                    ? Center(
                        child: N77Pulse(
                          color: color ?? city.signalText,
                          size: strokeWidth <= 2 ? 16 : 40,
                        ),
                      )
                    : CircularProgressIndicator(
                        strokeWidth: strokeWidth,
                        color: color,
                      ),
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 16),
              // The ring only grows to the icon cap; keep the label at the
              // label cap so it cannot overtake the ring at large text.
              ResponsiveUtils.withTextScaleRole(
                TextScaleRole.label,
                Text(message!, style: Theme.of(context).textTheme.bodyMedium),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A list placeholder for screens that load a sequence of cards.
class CardListSkeleton extends StatelessWidget {
  const CardListSkeleton({
    super.key,
    this.heights = const [88, 88, 88, 88, 88, 88],
    this.spacing = 12,
  });
  final List<double> heights;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      excludeSemantics: true,
      label: AppLocalizations.of(context)?.loading ?? 'Loading',
      child: Column(
        spacing: spacing,
        children: [
          for (final height in heights)
            ShimmerWidget(width: double.infinity, height: height),
        ],
      ),
    );
  }
}
