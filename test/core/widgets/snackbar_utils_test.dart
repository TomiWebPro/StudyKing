import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/snackbar_utils.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _host({
  required void Function(BuildContext) onPressed,
  Brightness brightness = Brightness.light,
  Size size = const Size(375, 800),
  TextScaler textScaler = TextScaler.noScaling,
  Locale locale = const Locale('en'),
}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: ThemeData(brightness: brightness),
    home: MediaQuery(
      data: MediaQueryData(size: size, textScaler: textScaler),
      child: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => onPressed(context),
              child: const Text('Show'),
            ),
          ),
        ),
      ),
    ),
  );
}

double _contrast(Color a, Color b) {
  final lightness = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (lightness.last + .05) / (lightness.first + .05);
}

Color _messageColor(WidgetTester tester) =>
    tester.widget<Text>(find.text('Message')).style!.color!;

void main() {
  group('semantic variants', () {
    for (final brightness in Brightness.values) {
      for (final kind in AppSnackBarKind.values) {
        testWidgets(
          '$kind renders its container pair and icon in $brightness',
          (tester) async {
            await tester.pumpWidget(
              _host(
                brightness: brightness,
                onPressed: (context) =>
                    showAppSnackBar(context, 'Message', kind: kind),
              ),
            );
            await tester.tap(find.text('Show'));
            await tester.pump();

            final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
            final scheme = Theme.of(
              tester.element(find.byType(SnackBar)),
            ).colorScheme;
            final (background, foreground, icon) = switch (kind) {
              AppSnackBarKind.success => (
                scheme.primaryContainer,
                scheme.onPrimaryContainer,
                Icons.check_circle_outline,
              ),
              AppSnackBarKind.error => (
                scheme.errorContainer,
                scheme.onErrorContainer,
                Icons.error_outline,
              ),
              AppSnackBarKind.info => (
                scheme.tertiaryContainer,
                scheme.onTertiaryContainer,
                Icons.info_outline,
              ),
            };
            expect(snackBar.backgroundColor, background);
            expect(_messageColor(tester), foreground);
            expect(find.byIcon(icon), findsOneWidget);
            expect(
              _contrast(background, foreground),
              greaterThanOrEqualTo(4.5),
            );
          },
        );
      }
    }

    testWidgets('success, error and info never look identical', (tester) async {
      final seen = <Color>{};
      final seenIcons = <IconData>{};
      for (final kind in AppSnackBarKind.values) {
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      showAppSnackBar(context, 'Message', kind: kind),
                  child: const Text('Show'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Show'));
        await tester.pump();
        seen.add(
          tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor!,
        );
        seenIcons.add(tester.widget<Icon>(find.byType(Icon)).icon!);
      }
      expect(seen, hasLength(AppSnackBarKind.values.length));
      expect(seenIcons, hasLength(AppSnackBarKind.values.length));
    });

    testWidgets('legacy helpers delegate to the semantic kinds', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(onPressed: (context) => showErrorSnackBar(context, 'Message')),
      );
      await tester.tap(find.text('Show'));
      await tester.pump();
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
    });
  });

  group('layout', () {
    testWidgets('phone width leaves the snackbar full width', (tester) async {
      await tester.pumpWidget(
        _host(
          size: const Size(375, 800),
          onPressed: (context) => showAppSnackBar(context, 'Message'),
        ),
      );
      await tester.tap(find.text('Show'));
      await tester.pump();

      final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snackBar.width, isNull);
      expect(snackBar.behavior, SnackBarBehavior.floating);
    });

    testWidgets('desktop width centers and caps the snackbar at 420', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _host(
          size: const Size(1200, 800),
          onPressed: (context) => showAppSnackBar(context, 'Message'),
        ),
      );
      await tester.tap(find.text('Show'));
      await tester.pumpAndSettle();

      final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snackBar.width, 420);
      expect(snackBar.behavior, SnackBarBehavior.floating);
      final material = tester.getRect(
        find
            .descendant(
              of: find.byType(SnackBar),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.width, lessThanOrEqualTo(420));
      expect(material.center.dx, closeTo(1200 / 2, 1));
    });

    testWidgets('message wraps instead of clipping at 2x text scale', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          textScaler: const TextScaler.linear(2),
          onPressed: (context) => showAppSnackBar(
            context,
            'A fairly long informational message that must wrap at 2x',
          ),
        ),
      );
      await tester.tap(find.text('Show'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('fairly long'), findsOneWidget);
    });
  });

  group('action', () {
    for (final locale in const [Locale('en'), Locale('es')]) {
      testWidgets(
        'action stays visible and tappable at 2x in ${locale.languageCode}',
        (tester) async {
          var tapped = false;
          final l10n = lookupAppLocalizations(locale);
          await tester.pumpWidget(
            _host(
              locale: locale,
              textScaler: const TextScaler.linear(2),
              onPressed: (context) => showAppSnackBar(
                context,
                'Message',
                kind: AppSnackBarKind.error,
                action: SnackBarAction(
                  label: l10n.retry,
                  onPressed: () => tapped = true,
                ),
              ),
            ),
          );
          await tester.tap(find.text('Show'));
          await tester.pumpAndSettle();

          final action = find.widgetWithText(TextButton, l10n.retry);
          expect(action, findsOneWidget);
          expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
          await tester.tap(action);
          expect(tapped, isTrue);
        },
      );
    }
  });
}
