import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// A plain [Card] wrapper that handles async loading/error/data states.
///
/// Unlike the previous collapsible version, this widget has no title header,
/// no expand/collapse toggle, and no Hive-backed collapse preferences.
/// Each body widget is expected to provide its own heading if needed.
class DashboardCard extends StatelessWidget {
  final Widget body;

  /// Disable for bodies that already provide their own card inset.
  final bool padBody;
  final Widget? loadingSkeleton;
  final Widget? errorWidget;
  final AsyncValue? asyncValue;
  final VoidCallback? onRetry;

  const DashboardCard({
    super.key,
    required this.body,
    this.padBody = true,
    this.loadingSkeleton,
    this.errorWidget,
    this.asyncValue,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    Widget padded(Widget child) =>
        Padding(padding: ResponsiveUtils.cardPadding(context), child: child);

    final data = padBody ? padded(body) : body;
    Widget content;
    if (asyncValue != null) {
      content = asyncValue!.when(
        // Numbers that are read again must not blink.
        skipLoadingOnReload: true,
        loading: () => padded(
          loadingSkeleton ??
              const SizedBox(
                height: 100,
                child: Center(child: LoadingIndicator(strokeWidth: 2)),
              ),
        ),
        error: (e, _) =>
            errorWidget ??
            Center(
              child: Padding(
                padding: ResponsiveUtils.cardPadding(context),
                child: Column(
                  children: [
                    Icon(
                      Icons.error_outline,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(height: 8),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        AppLocalizations.of(context)!.somethingWentWrong,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (onRetry != null)
                      TextButton.icon(
                        onPressed: onRetry,
                        icon: const Icon(
                          Icons.refresh,
                          size: AppIconSize.small,
                        ),
                        label: Text(AppLocalizations.of(context)!.retry),
                      ),
                  ],
                ),
              ),
            ),
        data: (_) => data,
      );
    } else {
      content = data;
    }

    return Card(
      child: SizedBox(width: double.infinity, child: content),
    );
  }
}
