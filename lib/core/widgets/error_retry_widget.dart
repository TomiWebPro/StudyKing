import 'package:flutter/material.dart';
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
    final l10n = AppLocalizations.of(context)!;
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
              Semantics(
                headingLevel: 1,
                child: Text(
                  title ?? l10n.somethingWentWrong,
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
              ),
              if (message != null &&
                  message != (title ?? l10n.somethingWentWrong)) ...[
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
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    if (secondaryAction != null) secondaryAction!,
                    FilledButton.icon(
                      onPressed: retrying ? null : onRetry,
                      icon: retrying
                          ? const SizedBox.square(
                              dimension: 20,
                              child: LoadingIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh),
                      label: Text(retryLabel ?? l10n.retry),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
