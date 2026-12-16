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
      final prevBuilder = ErrorWidget.builder;
      ErrorWidget.builder = AppErrorWidgetBuilder.build;
      addTearDown(() => ErrorWidget.builder = prevBuilder);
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
      // #2284: the fallback shows a non-empty, actionable message —
      // never the bare "Error: " produced by errorWithMessage('').
      expect(find.text('Error: Exception: boom'), findsOneWidget);
      expect(find.text('Error: '), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
      // The rest of the shell around the boundary keeps working.
      expect(find.text('ShellNav'), findsOneWidget);
      expect(find.text('Recovered'), findsNothing);

      shouldThrow = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Recovered'), findsOneWidget);
      expect(find.text('ShellNav'), findsOneWidget);
      // Restore before the body ends: flutter_test verifies
      // ErrorWidget.builder at body end, before addTearDown runs (#2728).
      ErrorWidget.builder = prevBuilder;
    });

    testWidgets('wired at app root, builder throw shows fallback (#856)',
        (tester) async {
      final prevBuilder = ErrorWidget.builder;
      ErrorWidget.builder = AppErrorWidgetBuilder.build;
      addTearDown(() => ErrorWidget.builder = prevBuilder);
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
      // Restore before the body ends (see #2728 note above).
      ErrorWidget.builder = prevBuilder;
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
      // #2284: the visible message carries the sanitized exception
      // summary instead of an empty error string.
      expect(find.text('Error: Exception: test error'), findsOneWidget);
      expect(find.text('Error: '), findsNothing);
    });

    testWidgets('shows only the first line of a multi-line exception (#2284)',
        (tester) async {
      final details = FlutterErrorDetails(
        exception: Exception('first-line-marker\nsecond-line-secret'),
      );
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: AppErrorWidgetBuilder.build(details),
        ),
      ));

      expect(find.text('Error: Exception: first-line-marker'), findsOneWidget);
      expect(find.textContaining('second-line-secret'), findsNothing);
    });

    testWidgets('truncates a very long exception summary (#2284)',
        (tester) async {
      final details = FlutterErrorDetails(
        exception: Exception('x' * 300),
      );
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: AppErrorWidgetBuilder.build(details),
        ),
      ));

      final textWidget = tester.widget<Text>(find.textContaining('xxxx'));
      expect(textWidget.data, endsWith('…'));
      expect(
        textWidget.data!.length,
        lessThanOrEqualTo('Error: '.length + 120),
      );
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
      // #2284: even without localization the message is non-empty and
      // carries the sanitized summary (English fallback pattern).
      expect(
        find.text('An unexpected error occurred: Exception: test error'),
        findsOneWidget,
      );
    });
  });
}
