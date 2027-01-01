import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/app_ui_style.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/n77/n77_nav.dart';
import 'package:studyking/core/widgets/r99/r99_marks.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'loading_indicator.dart';

class SplashScreen extends StatelessWidget {
  final String? message;

  /// The interface the app will open in.
  final AppUiStyle interface;

  /// Nobody knows yet how the app will look, so the page stays empty for a
  /// moment instead of showing the wrong face.
  final bool pending;

  const SplashScreen({
    super.key,
    this.message,
    this.interface = AppUiStyle.standard,
    this.pending = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    // An explicit [message] wins; otherwise fall back to the localized
    // `loading` string so the splash path never hardcodes English once
    // localization delegates are installed (#2273).
    final displayMessage = message ?? l10n?.loading ?? 'Loading...';
    // The dark before the lamp is lit; the room comes out of it.
    final (ground, mark) = switch (interface) {
      AppUiStyle.archive1999 => (
        R99Style.forBrightness(theme.brightness).background,
        R99Wordmark(style: R99Style.forBrightness(theme.brightness), size: 34),
      ),
      AppUiStyle.city2077 => (
        N77Style.forBrightness(theme.brightness).ground,
        N77Wordmark(style: N77Style.forBrightness(theme.brightness), size: 32),
      ),
      AppUiStyle.standard => (null, null),
    };
    if (mark != null) {
      return Scaffold(
        backgroundColor: ground,
        body: Center(
          child: Semantics(
            label: '${l10n?.appTitle ?? 'StudyKing'}, $displayMessage',
            child: mark,
          ),
        ),
      );
    }
    return Scaffold(
      body: _Held(
        active: pending,
        child: LayoutBuilder(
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
      ),
    );
  }
}

class _Held extends StatelessWidget {
  const _Held({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: active ? 0 : 1, end: 1),
    duration: active ? const Duration(milliseconds: 1600) : Duration.zero,
    curve: const Interval(0.8, 1),
    builder: (context, t, child) => Opacity(opacity: t, child: child),
    child: child,
  );
}
