import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show localeProvider;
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

    testWidgets('retry after a failure re-runs startup', (tester) async {
      var calls = 0;
      final never = Completer<Result<void>>();
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          startupTimeout: const Duration(milliseconds: 50),
          initializer: () {
            calls++;
            if (calls == 1) {
              return Future.value(Result<void>.failure('first failure'));
            }
            return never.future;
          },
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(app.startupState, app.AppStartupState.failed);

      await tester.tap(find.text('Retry'));
      await tester.pump();

      // Retry returns to the splash and launches a second run instead of
      // staying on the error screen.
      expect(find.byType(app.StartupErrorScreen), findsNothing);
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(calls, 2);

      // Let the second run time out so its timer is not left pending.
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(app.startupState, app.AppStartupState.failed);

      never.complete(Result<void>.success(null));
      await tester.pump();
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
