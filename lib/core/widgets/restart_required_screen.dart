import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Non-dismissible surface shown after an irreversible storage purge
/// (delete account) closed Hive and deleted its data key (#3340).
///
/// The shell must never keep serving box-backed screens on closed storage,
/// so the purge replaces the whole navigation stack with this screen. The
/// only action is to leave the app; a fresh launch provisions a new key and
/// starts from a clean state.
class RestartRequiredScreen extends StatelessWidget {
  /// Called when the user leaves the app; defaults to
  /// [SystemNavigator.pop]. Injectable so widget tests can observe the
  /// action without the platform channel.
  final VoidCallback? onExit;

  const RestartRequiredScreen({super.key, this.onExit});

  @override
  Widget build(BuildContext context) {
    // Shown only from the running app, so the delegates are installed.
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            // Scrolls instead of overflowing on small phones at large text
            // scales: the screen is forced and non-dismissible, so the exit
            // action must always stay reachable.
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.restart_alt,
                    size: 64,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l10n.restartRequiredTitle,
                    style: theme.textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.profileDeleted,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.restartRequiredBody,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: onExit ?? SystemNavigator.pop,
                    icon: const Icon(Icons.power_settings_new),
                    label: Text(l10n.closeApp),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
