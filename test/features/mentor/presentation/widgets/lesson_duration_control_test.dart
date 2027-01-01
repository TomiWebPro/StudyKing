import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/mentor/presentation/widgets/lesson_duration_control.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  /// Pumps the control with a mutable duration and records every emitted
  /// value, so taps are observed exactly as the mentor screen consumes them.
  Future<List<int>> pumpControl(WidgetTester tester, {int initial = 30}) async {
    final emitted = <int>[];
    var minutes = initial;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: StatefulBuilder(
          builder: (context, update) => AlertDialog(
            content: LessonDurationControl(
              minutes: minutes,
              onChanged: (value) {
                emitted.add(value);
                update(() => minutes = value);
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return emitted;
  }

  IconButton iconButton(WidgetTester tester, IconData icon) =>
      tester.widget<IconButton>(
        find.ancestor(of: find.byIcon(icon), matching: find.byType(IconButton)),
      );

  testWidgets('duration buttons expose independent semantic taps (#3461)', (
    tester,
  ) async {
    final emitted = await pumpControl(tester);
    final minus = tester.getSemantics(find.byTooltip(l10n.decreaseDuration));
    final plus = tester.getSemantics(find.byTooltip(l10n.increaseDuration));
    expect(minus.id, isNot(plus.id));

    tester.semantics.tap(find.semantics.byPredicate((n) => n.id == minus.id));
    await tester.pump();
    expect(emitted, [25]);
    final slider = tester.getSemantics(find.byType(Slider)).getSemanticsData();
    expect(slider.label, l10n.duration);
    expect(slider.value, l10n.minutesValue(25));
    expect(slider.flagsCollection.isSlider, isTrue);

    tester.semantics.tap(find.semantics.byPredicate((n) => n.id == plus.id));
    await tester.pump();
    expect(emitted, [25, 30]);
  });

  testWidgets('slider spans the full 5-480 minute range in 5-minute steps', (
    tester,
  ) async {
    await pumpControl(tester);
    final slider = tester.widget<Slider>(find.byType(Slider));
    // Literal values pin the #3565 regression: a 5-180 slider or a 35-division
    // step would fail here even if the shared constants drifted together.
    expect(slider.min, 5);
    expect(slider.max, 480);
    expect(slider.divisions, 95);
    expect((slider.max - slider.min) / slider.divisions!, 5);
  });

  testWidgets(
    'plus reaches 480 from 475 and both bounds disable their button',
    (tester) async {
      final emitted = await pumpControl(tester, initial: 475);
      expect(iconButton(tester, Icons.add_circle_outline).onPressed, isNotNull);
      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pump();
      expect(emitted, [480]);
      expect(iconButton(tester, Icons.add_circle_outline).onPressed, isNull);
      expect(
        iconButton(tester, Icons.remove_circle_outline).onPressed,
        isNotNull,
      );

      final emittedAtMin = await pumpControl(tester, initial: 5);
      expect(iconButton(tester, Icons.remove_circle_outline).onPressed, isNull);
      expect(iconButton(tester, Icons.add_circle_outline).onPressed, isNotNull);
      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pump();
      expect(emittedAtMin, [10]);
      expect(
        iconButton(tester, Icons.remove_circle_outline).onPressed,
        isNotNull,
      );
    },
  );
}
