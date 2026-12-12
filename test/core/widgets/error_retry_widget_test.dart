import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  testWidgets('retry leads equal width actions on phone and desktop', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final width in [375.0, 1200.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('es'),
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, 800),
              textScaler: const TextScaler.linear(2),
            ),
            child: Scaffold(
              body: ErrorRetryWidget(
                onRetry: () {},
                secondaryAction: OutlinedButton(
                  onPressed: () {},
                  child: const Text('Ir a ajustes'),
                ),
              ),
            ),
          ),
        ),
      );
      final primary = tester.getRect(find.byType(FilledButton));
      final secondary = tester.getRect(find.byType(OutlinedButton));
      expect(primary.width, secondary.width);
      if (width == 375) {
        expect(primary.bottom, lessThan(secondary.top));
      } else {
        expect(primary.top, secondary.top);
        expect(primary.right, lessThan(secondary.left));
      }
    }
  });

  group('ErrorRetryWidget', () {
    testWidgets('renders error icon and message', (tester) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ErrorRetryWidget(message: 'Something went wrong'),
        ),
      ));

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Something went wrong'), findsOneWidget);
    });

    testWidgets('renders retry button with default label', (tester) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ErrorRetryWidget(
            message: 'Something went wrong',
            onRetry: () {},
          ),
        ),
      ));

      expect(find.text('Retry'), findsOneWidget);
      expect(find.byIcon(Icons.refresh), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
    });

    testWidgets('renders retry button with custom label', (tester) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ErrorRetryWidget(
            message: 'Something went wrong',
            retryLabel: 'Try Again',
            onRetry: () {},
          ),
        ),
      ));

      expect(find.text('Try Again'), findsOneWidget);
    });

    testWidgets('does not render retry button when onRetry is null', (tester) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ErrorRetryWidget(message: 'Something went wrong'),
        ),
      ));

      expect(find.byType(FilledButton), findsNothing);
    });

    testWidgets('retry button fires onRetry callback', (tester) async {
      bool retried = false;
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ErrorRetryWidget(
            message: 'Something went wrong',
            onRetry: () => retried = true,
          ),
        ),
      ));

      await tester.tap(find.text('Retry'));
      expect(retried, isTrue);
    });
  });
}
