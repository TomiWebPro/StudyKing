import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/shimmer_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class LoadingIndicator extends StatelessWidget {
  final String? message;
  final double strokeWidth;
  final Color? color;
  final String? semanticsLabel;

  const LoadingIndicator({
    super.key,
    this.message,
    this.strokeWidth = 4,
    this.color,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Semantics(
      liveRegion: true,
      label: semanticsLabel ?? message ?? l10n?.loading ?? 'Loading',
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox.square(
                dimension: strokeWidth <= 2 ? 12 : 36,
                child: CircularProgressIndicator(
                  strokeWidth: strokeWidth,
                  color: color,
                ),
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 16),
              Text(message!, style: Theme.of(context).textTheme.bodyMedium),
            ],
          ],
        ),
      ),
    );
  }
}

/// A list placeholder for screens that load a sequence of cards.
class CardListSkeleton extends StatelessWidget {
  const CardListSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      excludeSemantics: true,
      label: AppLocalizations.of(context)?.loading ?? 'Loading',
      child: Column(
        spacing: 12,
        children: [
          for (var i = 0; i < 6; i++)
            ShimmerWidget(
              width: double.infinity,
              height: 88,
              color: colors.surfaceContainerHighest,
            ),
        ],
      ),
    );
  }
}
