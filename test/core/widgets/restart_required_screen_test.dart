import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/restart_required_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _wrap(
  Widget child, {
  Locale locale = const Locale('en'),
  TextScaler textScaler = TextScaler.noScaling,
}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: textScaler),
      child: child!,
    ),
    home: child,
  );
}

void main() {
  testWidgets('explains the restart and offers only an exit action', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const RestartRequiredScreen()));

    expect(find.text('Restart required'), findsOneWidget);
    expect(find.textContaining('Close and reopen StudyKing'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Close app'), findsOneWidget);
  });

  testWidgets('localizes to Spanish', (tester) async {
    await tester.pumpWidget(
      _wrap(const RestartRequiredScreen(), locale: const Locale('es')),
    );

    expect(find.text('Reinicio necesario'), findsOneWidget);
    expect(find.textContaining('Cierre y vuelva a abrir'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Cerrar la aplicación'),
      findsOneWidget,
    );
  });

  testWidgets('cannot be dismissed with the back gesture', (tester) async {
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const RestartRequiredScreen(),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(RestartRequiredScreen), findsOneWidget);

    // Simulates the Android back button: the route must stay on screen.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(RestartRequiredScreen), findsOneWidget);
  });

  // The screen is forced and non-dismissible, so an overflowing layout could
  // push the only exit action out of reach. Small phones + large text scales
  // are the worst case (#3340 gate-1 review).
  testWidgets('lays out without overflow on small phones at large text scale', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1.0;

    const sizes = [Size(375, 667), Size(320, 568)];
    const scales = [2.0, 3.0];
    const locales = [Locale('en'), Locale('es')];

    for (final size in sizes) {
      tester.view.physicalSize = size;
      for (final scale in scales) {
        for (final locale in locales) {
          await tester.pumpWidget(
            _wrap(
              const RestartRequiredScreen(),
              locale: locale,
              textScaler: TextScaler.linear(scale),
            ),
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'overflowed at $size with text scale $scale ($locale)',
          );
        }
      }
    }
  });

  testWidgets('exit action is invoked once', (tester) async {
    var exits = 0;
    await tester.pumpWidget(
      _wrap(RestartRequiredScreen(onExit: () => exits++)),
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Close app'));
    await tester.pump();

    expect(exits, 1);
  });
}
