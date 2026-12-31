import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/utils/countdown.dart';
import 'package:studyking/core/widgets/n77/n77_nav.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

const List<N77Item> _items = [
  (icon: Icons.home_outlined, selectedIcon: Icons.home, label: 'Home'),
  (icon: Icons.school_outlined, selectedIcon: Icons.school, label: 'Subjects'),
  (icon: Icons.timer_outlined, selectedIcon: Icons.timer, label: 'Focus'),
];

Widget _rail({
  int selected = 0,
  ValueChanged<int>? onSelected,
  Countdown? running,
  double scale = 1,
}) => MaterialApp(
  theme: AppTheme.city2077Theme(brightness: Brightness.dark),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(scale)),
      child: Material(
        type: MaterialType.transparency,
        child: Align(
          alignment: Alignment.centerLeft,
          child: N77Rail(
            style: N77Style.night,
            selectedIndex: selected,
            onSelected: onSelected ?? (_) {},
            items: _items,
            running: running == null ? null : (2, running),
            clock: () => DateTime(2026, 12, 22, 20, 15),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('tells which page is open and opens another one', (tester) async {
    final semantics = tester.ensureSemantics();
    int? opened;
    await tester.pumpWidget(_rail(selected: 1, onSelected: (i) => opened = i));

    expect(find.byIcon(Icons.school), findsOneWidget);
    expect(find.byIcon(Icons.home_outlined), findsOneWidget);
    expect(
      tester.getSemantics(find.text('Subjects')),
      isSemantics(isSelected: true, isButton: true, hasTapAction: true),
    );

    await tester.tap(find.text('Focus'));
    expect(opened, 2);
    semantics.dispose();
  });

  testWidgets('tells the time', (tester) async {
    await tester.pumpWidget(_rail());
    expect(find.text('8:15 PM'), findsOneWidget);
  });

  testWidgets('tells what is left of a session, while one runs', (
    tester,
  ) async {
    final left = Countdown();
    addTearDown(left.dispose);
    await tester.pumpWidget(_rail(running: left));
    expect(find.text('24:05'), findsNothing);

    left.run(
      const Duration(minutes: 24, seconds: 5),
      whole: const Duration(minutes: 25),
    );
    await tester.pump();
    expect(find.text('24:05'), findsOneWidget);
  });

  testWidgets('keys can be hit and read with large letters', (tester) async {
    await tester.pumpWidget(_rail(scale: 2));
    expect(tester.takeException(), isNull);
    for (final item in _items) {
      final key = find.ancestor(
        of: find.text(item.label),
        matching: find.byType(InkWell),
      );
      expect(tester.getSize(key).height, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('the front of the light is there before its back is', (
    tester,
  ) async {
    Widget light(int index) => Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          width: 300,
          height: 60,
          child: N77BarLight(
            style: N77Style.night,
            index: index,
            count: 3,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    final painted = find.descendant(
      of: find.byType(N77BarLight),
      matching: find.byType(CustomPaint),
    );
    double width() {
      var found = 0.0;
      expect(
        tester.renderObject<RenderCustomPaint>(painted),
        paints..something((method, arguments) {
          if (method != #drawPath) return false;
          found = (arguments.first as Path).getBounds().width;
          return true;
        }),
      );
      return found;
    }

    await tester.pumpWidget(light(0));
    expect(width(), closeTo(44, 0.01));

    await tester.pumpWidget(light(2));
    await tester.pump(const Duration(milliseconds: 90));
    expect(width(), greaterThan(120), reason: 'it reaches from one to another');

    await tester.pump(const Duration(milliseconds: 300));
    expect(width(), closeTo(44, 0.01));
  });

  testWidgets('its width holds the inset of the screen once (#4160)', (
    tester,
  ) async {
    for (final inset in [0.0, 24.0]) {
      late double wanted;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: const Size(800, 600),
            padding: EdgeInsets.only(left: inset),
          ),
          child: MaterialApp(
            useInheritedMediaQuery: true,
            theme: AppTheme.city2077Theme(brightness: Brightness.dark),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) {
                wanted = N77Rail.widthIn(context);
                return Material(
                  child: Row(
                    children: [
                      N77Rail(
                        style: N77Style.night,
                        selectedIndex: 0,
                        onSelected: (_) {},
                        items: _items,
                      ),
                      const Expanded(child: Placeholder()),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(wanted, 148 + inset);
      expect(tester.getSize(find.byType(N77Rail)).width, wanted);
      expect(tester.getTopLeft(find.byType(Placeholder)).dx, wanted);
      expect(tester.getTopLeft(find.text('Home')).dx, greaterThan(inset));
    }
  });
}
