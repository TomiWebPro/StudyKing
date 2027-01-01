import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'settings_screen_test_helpers.dart';

/// Locale-formatted hour label, exactly as the screen renders it.
String _hour(String locale, int h) =>
    DateFormat.jm(locale).format(DateTime(2000, 1, 1, h));

/// Locale-formatting regressions for #210: day labels must use ICU plurals
/// (never "1 Days") and hour labels must honour the locale clock
/// (12h en-US vs 24h es).
void main() {
  group('SettingsScreen - locale formatting (#210)', () {
    setUp(() {
      fakeRepo.settings = SettingsBox();
    });

    testWidgets('es renders plural day labels on the SR interval tiles',
        (tester) async {
      await pumpWithSettings(
        tester,
        initialSettings: SettingsBox(),
        locale: const Locale('es'),
      );
      await scrollToWidget(tester, find.text('Intervalo mínimo'));

      expect(find.text('1 día'), findsWidgets);
      expect(find.text('200 días'), findsWidgets);
      expect(find.text('1 Days'), findsNothing);
    });

    testWidgets('es renders plural day options in the min interval sheet',
        (tester) async {
      await pumpWithSettings(
        tester,
        initialSettings: SettingsBox(),
        locale: const Locale('es'),
      );
      await scrollToWidget(tester, find.text('Intervalo mínimo'));
      await tester.tap(find.text('Intervalo mínimo'));
      await tester.pumpAndSettle();

      expect(find.text('2 días'), findsOneWidget);
      expect(find.text('30 días'), findsOneWidget);
      expect(find.text('2 Days'), findsNothing);
    });

    testWidgets('en renders plural day labels on the SR interval tiles',
        (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox());
      await scrollToWidget(tester, find.text('Min interval'));

      expect(find.text('1 day'), findsWidgets);
      expect(find.text('200 days'), findsWidgets);
    });

    testWidgets('es hour picker renders 24h labels', (tester) async {
      await pumpWithSettings(
        tester,
        initialSettings: SettingsBox(),
        prepBudgetRepository: FakePrepBudgetRepository(),
        locale: const Locale('es'),
      );
      await scrollToWidget(tester, find.text('Establecer horas de silencio'));
      await tester.tap(find.text('Establecer horas de silencio'));
      await tester.pumpAndSettle();

      expect(find.text('13:00'), findsOneWidget);
      expect(find.text(_hour('en', 13)), findsNothing);
    });

    testWidgets('en hour picker renders 12h labels', (tester) async {
      await pumpWithSettings(
        tester,
        initialSettings: SettingsBox(),
        prepBudgetRepository: FakePrepBudgetRepository(),
      );
      await scrollToWidget(tester, find.text('Set quiet hours'));
      await tester.tap(find.text('Set quiet hours'));
      await tester.pumpAndSettle();

      expect(find.text(_hour('en', 13)), findsOneWidget);
      expect(find.text('13:00'), findsNothing);
    });
  });
}
