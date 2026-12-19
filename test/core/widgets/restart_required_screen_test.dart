import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/restart_required_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _wrap(Widget child, {Locale locale = const Locale('en')}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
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
