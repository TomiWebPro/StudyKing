import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/utils/error_boundary.dart';

void main() {
  group('ErrorBoundary', () {
    testWidgets('renders child widget', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ErrorBoundary(child: Text('Hello')),
        ),
      ));

      expect(find.text('Hello'), findsOneWidget);
    });

    testWidgets('shows fallback with retry when child builder throws (#856)',
        (tester) async {
      // Mirror main(): the boundary is notified via ErrorWidget.builder.
      // Restore inside the test body (finally): flutter_test verifies
      // ErrorWidget.builder is unchanged before addTearDown runs (#2728).
      final prevBuilder = ErrorWidget.builder;
      ErrorWidget.builder = AppErrorWidgetBuilder.build;
      try {
        var shouldThrow = true;
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Row(
              children: [
                const Text('ShellNav'),
                Expanded(
                  child: ErrorBoundary(
                    child: Builder(
                      builder: (_) {
                        if (shouldThrow) throw Exception('boom');
                        return const Text('Recovered');
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ));
        await tester.pumpAndSettle();

        // Framework caught the build throw and inflated the error widget,
        // which forwarded it to the boundary.
        expect(tester.takeException(), isNotNull);
        expect(find.text('Something went wrong'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        // The rest of the shell around the boundary keeps working.
        expect(find.text('ShellNav'), findsOneWidget);
        expect(find.text('Recovered'), findsNothing);

        shouldThrow = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('Recovered'), findsOneWidget);
        expect(find.text('ShellNav'), findsOneWidget);
      } finally {
        ErrorWidget.builder = prevBuilder;
      }
    });

    testWidgets('wired at app root, builder throw shows fallback (#856)',
        (tester) async {
      // Restore inside the test body (finally): flutter_test verifies
      // ErrorWidget.builder is unchanged before addTearDown runs (#2728).
      final prevBuilder = ErrorWidget.builder;
      ErrorWidget.builder = AppErrorWidgetBuilder.build;
      try {
        var shouldThrow = true;
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => ErrorBoundary(child: child!),
          home: Builder(
            builder: (_) {
              if (shouldThrow) throw Exception('root boom');
              return const Text('Root recovered');
            },
          ),
        ));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNotNull);
        expect(find.text('Something went wrong'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);

        shouldThrow = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('Root recovered'), findsOneWidget);
      } finally {
        ErrorWidget.builder = prevBuilder;
      }
    });

    testWidgets(
        'fallback persists across unrelated parent rebuilds (#1627)',
        (tester) async {
      final prevBuilder = ErrorWidget.builder;
      ErrorWidget.builder = AppErrorWidgetBuilder.build;
      try {
        var throwingBuilds = 0;
        late StateSetter rebuildParent;
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                rebuildParent = setState;
                return Column(
                  children: [
                    const Text('Parent content'),
                    Expanded(
                      child: ErrorBoundary(
                        child: Builder(
                          builder: (_) {
                            throwingBuilds++;
                            throw Exception('boom');
                          },
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNotNull);
        expect(find.text('Something went wrong'), findsOneWidget);
        final buildsAfterError = throwingBuilds;

        // A parent rebuild hands the boundary a brand-new child instance
        // (Widget does not override ==).
        rebuildParent(() {});
        await tester.pumpAndSettle();

        // The caught error is only cleared by the explicit retry: the
        // fallback stays visible and the throwing subtree is not rebuilt.
        expect(find.text('Something went wrong'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(throwingBuilds, buildsAfterError);
        expect(tester.takeException(), isNull);
      } finally {
        ErrorWidget.builder = prevBuilder;
      }
    });
  });

  group('AppErrorWidgetBuilder', () {
    testWidgets('build returns a widget', (tester) async {
      final details = FlutterErrorDetails(
        exception: Exception('test error'),
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AppErrorWidgetBuilder.build(details),
        ),
      ));

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
    });

    testWidgets('renders error icon, title, and message', (tester) async {
      final details = FlutterErrorDetails(
        exception: Exception('test error'),
      );
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: AppErrorWidgetBuilder.build(details),
        ),
      ));

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.textContaining('Error:'), findsOneWidget);
    });

    testWidgets('renders error UI without retry when no callback provided', (
      tester,
    ) async {
      final details = FlutterErrorDetails(
        exception: Exception('test error'),
      );
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: AppErrorWidgetBuilder.build(details),
        ),
      ));

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('handles null AppLocalizations gracefully', (tester) async {
      final details = FlutterErrorDetails(
        exception: Exception('test error'),
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AppErrorWidgetBuilder.build(details),
        ),
      ));

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('An unexpected error occurred.'), findsOneWidget);
    });

    testWidgets('renders without MaterialApp/Directionality ancestor (#2702)',
        (tester) async {
      final details = FlutterErrorDetails(
        exception: Exception('test error'),
      );
      await tester.pumpWidget(AppErrorWidgetBuilder.build(details));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(
        Directionality.maybeOf(
          tester.element(find.byIcon(Icons.error_outline)),
        ),
        TextDirection.ltr,
      );
    });

    testWidgets('ErrorBoundary retry fallback renders without MaterialApp (#2702)',
        (tester) async {
      final prevBuilder = ErrorWidget.builder;
      ErrorWidget.builder = AppErrorWidgetBuilder.build;
      try {
        await tester.pumpWidget(
          ErrorBoundary(
            child: Builder(builder: (_) => throw Exception('boom')),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNotNull);
        expect(find.text('Something went wrong'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
      } finally {
        ErrorWidget.builder = prevBuilder;
      }
    });

    testWidgets(
        'no overflow at 3x text scale on 360x320 surface; retry reachable (#2675)',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 320);
      addTearDown(tester.view.reset);
      final prevBuilder = ErrorWidget.builder;
      ErrorWidget.builder = AppErrorWidgetBuilder.build;
      try {
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 320),
              devicePixelRatio: 1,
              textScaler: TextScaler.linear(3.0),
            ),
            child: Scaffold(
              body: ErrorBoundary(
                child: Builder(builder: (_) => throw Exception('boom')),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNotNull);
        expect(find.text('Something went wrong'), findsOneWidget);
        expect(find.byType(SingleChildScrollView), findsOneWidget);

        await tester.ensureVisible(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.text('Retry'), findsOneWidget);
        expect(tester.getRect(find.text('Retry')).top, lessThan(320));
      } finally {
        ErrorWidget.builder = prevBuilder;
      }
    });
  });
}
