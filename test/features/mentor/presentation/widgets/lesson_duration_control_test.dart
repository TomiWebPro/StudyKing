import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/mentor/presentation/widgets/lesson_duration_control.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  testWidgets('duration buttons expose independent semantic taps (#3461)', (
    tester,
  ) async {
    var minutes = 30;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: StatefulBuilder(
          builder: (context, update) => AlertDialog(
            content: LessonDurationControl(
              minutes: minutes,
              onChanged: (value) => update(() => minutes = value),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = lookupAppLocalizations(const Locale('en'));
    final minus = tester.getSemantics(find.byTooltip(l10n.decreaseDuration));
    final plus = tester.getSemantics(find.byTooltip(l10n.increaseDuration));
    expect(minus.id, isNot(plus.id));

    tester.semantics.tap(find.semantics.byPredicate((n) => n.id == minus.id));
    await tester.pump();
    expect(minutes, 25);
    final slider = tester.getSemantics(find.byType(Slider)).getSemanticsData();
    expect(slider.label, l10n.duration);
    expect(slider.value, l10n.minutesValue(25));
    expect(slider.flagsCollection.isSlider, isTrue);

    tester.semantics.tap(find.semantics.byPredicate((n) => n.id == plus.id));
    await tester.pump();
    expect(minutes, 30);
  });
}
