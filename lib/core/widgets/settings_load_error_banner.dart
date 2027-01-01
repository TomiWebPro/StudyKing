import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/shared_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Shell banner for a failed persisted-settings load (#2646).
///
/// A failure is never presented as "loaded defaults": the banner stays
/// visible with a retry action until a load succeeds.
class SettingsLoadErrorBanner extends ConsumerWidget {
  const SettingsLoadErrorBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loadState = ref.watch(settingsLoadStateProvider);
    return ValueListenableBuilder<SettingsLoadState>(
      valueListenable: loadState,
      builder: (context, state, _) {
        if (!state.isError) return const SizedBox.shrink();
        final l10n = AppLocalizations.of(context);
        final theme = Theme.of(context);
        final foreground = theme.colorScheme.onErrorContainer;
        return Semantics(
          liveRegion: true,
          container: true,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: theme.colorScheme.errorContainer,
            child: Row(
              children: [
                Icon(Icons.sync_problem, color: foreground, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    l10n?.settingsLoadFailedUsingDefaults ??
                        'Could not load your settings. Using defaults.',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: foreground),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: foreground),
                  onPressed: () {
                    unawaited(
                      ref.read(settingsProvider.notifier).loadSettings(),
                    );
                  },
                  child: Text(l10n?.retry ?? 'Retry'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
