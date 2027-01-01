import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_nav.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  testWidgets('the width of the rail holds the inset of the screen once '
      '(#4160)', (tester) async {
    for (final (inset, scale, expected) in [
      (0.0, 1.0, 132.0),
      (24.0, 1.0, 156.0),
      (0.0, 2.0, 196.0),
      (24.0, 2.0, 220.0),
    ]) {
      late double wanted;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.archive1999Theme(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(800, 600),
              padding: EdgeInsets.only(left: inset),
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
            ),
            child: Builder(
              builder: (context) {
                wanted = R99Rail.widthIn(context);
                return Material(
                  child: Row(
                    children: [
                      R99Rail(
                        style: R99Style.night,
                        selectedIndex: 0,
                        onSelected: (_) {},
                        items: const ['Home', 'Subjects', 'Practice'],
                        year: 1999,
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
      await tester.pumpAndSettle();
      expect(wanted, expected);
      expect(tester.getSize(find.byType(R99Rail)).width, wanted);
      expect(tester.getTopLeft(find.byType(Placeholder)).dx, wanted);
      expect(tester.getTopLeft(find.text('Home')).dx, greaterThan(inset));
    }
  });
}
