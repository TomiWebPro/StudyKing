import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/database_migration.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show localeProvider;
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/widgets/splash_screen.dart';
import 'package:studyking/main.dart' as app;

Widget _buildApp({
  required Locale locale,
  required app.StartupInitializer initializer,
  Duration startupTimeout = const Duration(seconds: 30),
}) {
  return ProviderScope(
    overrides: [
      localeProvider.overrideWith((ref) => locale),
    ],
    child: app.StudyKingApp(
      startupInitializer: initializer,
      startupTimeout: startupTimeout,
    ),
  );
}

void main() {
  group('StudyKingApp startup (#2268)', () {
    testWidgets('failing startup reaches the error state, not the splash',
        (tester) async {
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          initializer: () async =>
              Result<void>.failure('database init failed'),
        ),
      );
      // First frame: splash. Post-frame callback launches startup.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(find.byType(SplashScreen), findsNothing);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(app.startupState, app.AppStartupState.failed);
      expect(app.startupState, isNot(app.AppStartupState.ready));
      expect(tester.takeException(), isNull);
    });

    testWidgets('failure detail is shown on the error screen', (tester) async {
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          initializer: () async => Result<void>.failure(
            'Your encrypted study data cannot be opened.',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(
        find.text('Your encrypted study data cannot be opened.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('throwing startup reaches the error state', (tester) async {      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          initializer: () async => throw StateError('hive exploded'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(app.startupState, app.AppStartupState.failed);
      expect(app.startupState, isNot(app.AppStartupState.ready));
      expect(tester.takeException(), isNull);
    });

    testWidgets('timing-out startup reaches the error state',
        (tester) async {
      final never = Completer<Result<void>>();
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          initializer: () => never.future,
          startupTimeout: const Duration(milliseconds: 50),
        ),
      );
      await tester.pump();
      expect(find.byType(SplashScreen), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(find.byType(SplashScreen), findsNothing);
      expect(app.startupState, app.AppStartupState.failed);
      expect(app.startupState, isNot(app.AppStartupState.ready));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'a newer database version blocks startup with a downgrade screen',
        (tester) async {
      const downgrade = UnsupportedDatabaseVersionException(
        storedVersion: 3,
        supportedVersion: 2,
      );
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          initializer: () async => Result<void>.failure(downgrade.message),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(find.textContaining('Downgrading is not supported'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      // The normal app shell must not render over the uninitialized database.
      expect(app.startupState, app.AppStartupState.failed);
      expect(app.startupState, isNot(app.AppStartupState.ready));
      expect(tester.takeException(), isNull);
    });
  });

  group('LLM core services startup gate (#1156)', () {
    testWidgets('shell does not flip ready until the LLM services settle',
        (tester) async {
      final llmReady = Completer<void>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localeProvider.overrideWith((ref) => const Locale('en')),
            llmCoreServicesReadyProvider
                .overrideWith((ref) => llmReady.future),
          ],
          child: app.StudyKingApp(
            startupInitializer: () async => Result<void>.success(null),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Database startup succeeded, but the box-backed LLM init has not:
      // the shell must stay behind the splash.
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(app.startupState, app.AppStartupState.initializing);

      llmReady.completeError(
        StateError('LLM core services failed to initialize: LlmTaskManager'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(find.textContaining('LlmTaskManager'), findsOneWidget);
      expect(app.startupState, app.AppStartupState.failed);
      expect(tester.takeException(), isNull);
    });

    testWidgets('retry invalidates a failed LLM readiness so it runs again',
        (tester) async {
      var attempts = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localeProvider.overrideWith((ref) => const Locale('en')),
            llmCoreServicesReadyProvider.overrideWith((ref) {
              attempts++;
              return Future<void>.error(StateError(
                'LLM core services failed to initialize: attempt $attempts',
              ));
            }),
          ],
          child: app.StudyKingApp(
            startupInitializer: () async => Result<void>.success(null),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('attempt 1'), findsOneWidget);
      expect(attempts, 1);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Behavioural assertion: retry invalidated the ready provider, so it
      // ran again instead of replaying the cached error.
      expect(attempts, 2);
      expect(find.textContaining('attempt 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('startup splash theming (#440)', () {
    testWidgets(
        'platform dark mode renders the app dark theme, not the default M3 palette',
        (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final never = Completer<Result<void>>();
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          initializer: () => never.future,
        ),
      );
      await tester.pump();

      final theme = Theme.of(tester.element(find.byType(SplashScreen)));
      expect(theme.brightness, Brightness.dark);
      // The app's dark primary, not Flutter's default M3 purple.
      expect(theme.colorScheme.primary, const Color(0xFF79DFCB));
      expect(theme.colorScheme.primary, isNot(const Color(0xFF6750A4)));

      never.complete(Result<void>.failure('test finished'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('platform light mode renders the app light theme',
        (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final never = Completer<Result<void>>();
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          initializer: () => never.future,
        ),
      );
      await tester.pump();

      final theme = Theme.of(tester.element(find.byType(SplashScreen)));
      expect(theme.brightness, Brightness.light);
      expect(theme.colorScheme.primary, const Color(0xFF00665D));
      expect(theme.colorScheme.primary, isNot(const Color(0xFF6750A4)));

      never.complete(Result<void>.failure('test finished'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    });
  });

  group('splash localization (#2273)', () {
    testWidgets('splash renders in Spanish under a Spanish locale',
        (tester) async {
      final never = Completer<Result<void>>();
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('es'),
          initializer: () => never.future,
        ),
      );
      await tester.pump();

      expect(find.byType(SplashScreen), findsOneWidget);
      // Localized tagline and loading text, never the English fallbacks.
      expect(
        find.text('Compañero de aprendizaje con IA'),
        findsOneWidget,
      );
      expect(find.text('Cargando...'), findsOneWidget);
      expect(find.text('AI-Native Learning Companion'), findsNothing);
      expect(find.text('Loading...'), findsNothing);
      expect(tester.takeException(), isNull);

      // Release the pending startup so its timeout timer is cancelled
      // instead of leaking past the end of the test.
      never.complete(Result<void>.failure('test finished'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    });
  });
}
