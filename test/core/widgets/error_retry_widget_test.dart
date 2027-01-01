import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  testWidgets('retry works without app localizations', (tester) async {
    var retried = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ErrorRetryWidget(onRetry: () => retried = true)),
    ));
    expect(find.text('Something went wrong'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retried, isTrue);
  });

  testWidgets('single retry matches the phone column and caps at 320', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final locale in [const Locale('en'), const Locale('es')]) {
      for (final width in [375.0, 1200.0]) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, 800),
              textScaler: const TextScaler.linear(2),
            ),
            child: Scaffold(body: ErrorRetryWidget(onRetry: () {})),
          ),
        ));
        await tester.pumpAndSettle();
        final retry = tester.getRect(find.byType(FilledButton));
        expect(retry.width, width == 375 ? 311 : 320);
        expect(retry.center.dx, width / 2);
        expect(find.text(lookupAppLocalizations(locale).retry), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });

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
      expect(primary.width, lessThanOrEqualTo(320));
      if (width == 375) {
        expect(primary.width, 311);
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

  group('retry feedback', () {
    Future<void> pumpErrorRetry(
      WidgetTester tester, {
      Locale locale = const Locale('en'),
      double width = 375,
      double textScale = 1,
      bool retrying = false,
      String? retryLabel,
      Widget? secondaryAction,
    }) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, 800),
              textScaler: TextScaler.linear(textScale),
            ),
            child: Scaffold(
              body: ErrorRetryWidget(
                onRetry: () {},
                retrying: retrying,
                retryLabel: retryLabel,
                secondaryAction: secondaryAction,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets(
      'retrying derives the in-flight label and ignores a custom retry label',
      (tester) async {
        for (final locale in [const Locale('en'), const Locale('es')]) {
          await pumpErrorRetry(
            tester,
            locale: locale,
            retrying: true,
            retryLabel: 'Try Again',
          );
          final l10n = lookupAppLocalizations(locale);
          expect(find.text(l10n.retrying), findsOneWidget);
          expect(find.text('Try Again'), findsNothing);
          expect(find.text(l10n.retry), findsNothing);
        }
      },
    );

    testWidgets('idle label still honors the custom retry label', (
      tester,
    ) async {
      await pumpErrorRetry(tester, retryLabel: 'Try Again');
      expect(find.text('Try Again'), findsOneWidget);
      expect(find.text('Retrying...'), findsNothing);
    });

    testWidgets(
      'spinner fills the icon slot and grows with text scale up to the cap',
      (tester) async {
        for (final textScale in [1.0, 2.0]) {
          await pumpErrorRetry(tester, retrying: true, textScale: textScale);
          final spinner = tester.getSize(
            find.descendant(
              of: find.byType(FittedBox),
              matching: find.byType(SizedBox),
            ),
          );
          expect(spinner.width, greaterThanOrEqualTo(18));
          expect(spinner.width, lessThanOrEqualTo(27));
          expect(spinner.width, textScale == 1 ? 18 : 27);
        }
      },
    );

    testWidgets('retry row height does not jump while retrying at 1200px', (
      tester,
    ) async {
      for (final locale in [const Locale('en'), const Locale('es')]) {
        for (final withSecondary in [false, true]) {
          final secondary = withSecondary
              ? OutlinedButton(onPressed: () {}, child: const Text('Settings'))
              : null;
          final reason = 'locale=$locale secondary=$withSecondary';
          await pumpErrorRetry(
            tester,
            locale: locale,
            width: 1200,
            secondaryAction: secondary,
          );
          final idle = tester.getSize(find.byType(FilledButton)).height;
          await pumpErrorRetry(
            tester,
            locale: locale,
            width: 1200,
            retrying: true,
            secondaryAction: secondary,
          );
          final retrying = tester.getSize(find.byType(FilledButton)).height;
          expect(retrying, idle, reason: reason);
        }
      }
    });
  });
}
