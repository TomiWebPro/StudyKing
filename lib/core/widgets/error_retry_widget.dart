import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class ErrorRetryWidget extends StatelessWidget {
  final String? title;
  final String? message;
  final Widget? secondaryAction;
  final bool retrying;
  final String? retryLabel;
  final VoidCallback? onRetry;

  const ErrorRetryWidget({
    super.key,
    this.title,
    this.message,
    this.retryLabel,
    this.onRetry,
    this.secondaryAction,
    this.retrying = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final heading = title ?? l10n?.somethingWentWrong ?? 'Something went wrong';
    final retryIconSize = ResponsiveUtils.iconSize(context, 18);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: ResponsiveUtils.emptyStateIconSize(context),
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: 16),
              // Takes the place of an announced "Loading": say so (#4165).
              Semantics(
                headingLevel: 1,
                liveRegion: true,
                child: Text(
                  heading,
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
              ),
              if (message != null && message != heading) ...[
                const SizedBox(height: 8),
                Text(
                  message!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
              if (onRetry != null) ...[
                const SizedBox(height: 24),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final retry = FilledButton.icon(
                      onPressed: retrying ? null : onRetry,
                      icon: retrying
                          ? SizedBox.square(
                              dimension: retryIconSize,
                              child: LoadingIndicator(
                                strokeWidth: 2,
                                size: retryIconSize,
                              ),
                            )
                          : Icon(Icons.refresh, size: retryIconSize),
                      label: Text(
                        retrying
                            ? l10n?.retrying ?? 'Retrying...'
                            : retryLabel ?? l10n?.retry ?? 'Retry',
                        textAlign: TextAlign.center,
                      ),
                    );
                    if (secondaryAction == null || constraints.maxWidth < 400) {
                      return SizedBox(
                        width: N77Style.maybeOf(context) == null
                            ? 320
                            : N77Key.width,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 8,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [retry, ?secondaryAction],
                        ),
                      );
                    }
                    return IntrinsicHeight(
                      child: Row(
                        spacing: 12,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: retry),
                          Expanded(child: secondaryAction!),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
