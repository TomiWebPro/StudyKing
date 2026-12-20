import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'loading_indicator.dart';

class SplashScreen extends StatelessWidget {
  final String? message;

  const SplashScreen({super.key, this.message});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    // An explicit [message] wins; otherwise fall back to the localized
    // `loading` string so the splash path never hardcodes English once
    // localization delegates are installed (#2273).
    final displayMessage = message ?? l10n?.loading ?? 'Loading...';
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          // Short viewports (landscape phones, split screen) combined with a
          // large accessibility text scale can exceed the viewport: make the
          // splash scrollable instead of overflowing, while keeping the
          // content vertically centred when it fits (#2525).
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.school,
                    size: AppIconSize.hero,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 24),
                  Text(
                    l10n?.appTitle ?? 'StudyKing',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n?.tagline ?? 'AI-Native Learning Companion',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 48),
                  const LoadingIndicator(),
                  const SizedBox(height: 16),
                  Text(
                    displayMessage,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
