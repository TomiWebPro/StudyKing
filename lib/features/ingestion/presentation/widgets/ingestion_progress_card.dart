import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Progress card shown while an ingestion pipeline run is in flight.
///
/// The stage line is exposed as a live region so screen readers announce
/// stage changes during multi-minute ingestion runs (#3861). The elapsed
/// seconds line stays outside that live region on purpose: it changes on
/// every rebuild and must never be re-announced.
class IngestionProgressCard extends StatelessWidget {
  const IngestionProgressCard({
    super.key,
    required this.stageIndex,
    required this.totalStages,
    required this.stageDescription,
    required this.elapsedSeconds,
    required this.isCancelling,
    required this.onCancel,
  });

  /// Zero-based index of the running stage.
  final int stageIndex;

  /// Number of stages in the run.
  final int totalStages;

  /// Human readable description of the running stage.
  final String stageDescription;

  /// Seconds elapsed since the run started.
  final int elapsedSeconds;

  /// True between a cancel request and the moment the run actually ends.
  final bool isCancelling;

  /// Null while cancelling (the run is still winding down).
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final stageLabel =
        '${l10n.progressStageLabel(stageIndex + 1, totalStages)} — $stageDescription';
    final secondaryStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(
              value: totalStages > 0 ? (stageIndex + 1) / totalStages : null,
            ),
            const SizedBox(height: 8),
            Semantics(
              container: true,
              liveRegion: true,
              excludeSemantics: true,
              label: stageLabel,
              child: Text(stageLabel, style: secondaryStyle),
            ),
            const SizedBox(height: 4),
            Text(l10n.processingElapsed(elapsedSeconds), style: secondaryStyle),
            const SizedBox(height: 12),
            Row(
              children: [
                // Decorative spinner: the stage description next to it
                // already carries the state, and its "Loading" live region
                // would otherwise merge with the elapsed-seconds text into
                // the progress-bar node and re-announce on every rebuild.
                ExcludeSemantics(
                  child: ResponsiveUtils.loaderInTouchTarget(size: 16),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    stageDescription,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.close, size: 18),
                  label: Text(isCancelling ? l10n.cancelling : l10n.cancel),
                  onPressed: isCancelling ? null : onCancel,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
