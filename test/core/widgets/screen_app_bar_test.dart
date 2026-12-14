import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../helpers/visual_goldens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';

void main() {
  testWidgets('overflow has a tooltip without app localizations', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = phone;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        appBar: ScreenAppBar(
          title: const Text('Error'),
          commands: [AppBarAction(Icons.help, 'Help', () {})],
        ),
      ),
    ));
    expect(find.byTooltip('More options'), findsOneWidget);
  });

  testWidgets(
    'large mobile dashboard titles fit and all commands remain reachable',
    (tester) async {
      await tester.runAsync(loadScreenshotFonts);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = phone;
      addTearDown(tester.view.reset);
      for (final locale in visualLocales) {
        final l10n = lookupAppLocalizations(locale);
        var activated = false;
        await tester.pumpWidget(
          visualApp(
            Builder(
              builder: (context) => Scaffold(
                appBar: ScreenAppBar(
                  title: Text(l10n.studyDashboard),
                  toolbarHeight: ScreenAppBar.heightFor(context),
                  commands: [
                    AppBarAction(
                      Icons.settings,
                      l10n.settings,
                      () => activated = true,
                      primary: true,
                    ),
                    AppBarAction(
                      Icons.help,
                      l10n.quickGuide,
                      () {},
                      primary: true,
                    ),
                  ],
                ),
              ),
            ),
            locale,
            ThemeMode.light,
            2,
          ),
        );
        await tester.pumpAndSettle();
        final title = tester.renderObject<RenderParagraph>(
          find.text(l10n.studyDashboard),
        );
        expect(title.didExceedMaxLines, isFalse);
        await tester.tap(find.byTooltip(l10n.moreOptions));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.settings));
        await tester.pumpAndSettle();
        expect(activated, isTrue);
      }
    },
  );

  testWidgets(
    'large titles scale with their toolbar and preserve the action gutter',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(375, 800),
              textScaler: TextScaler.linear(2),
            ),
            child: Builder(
              builder: (context) => Scaffold(
                appBar: ScreenAppBar(
                  toolbarHeight: ScreenAppBar.heightFor(context),
                  title: const Text('Study'),
                  actions: [
                    IconButton(onPressed: () {}, icon: const Icon(Icons.help)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        tester.getSize(find.byType(AppBar)).height,
        greaterThan(kToolbarHeight),
      );
      expect(
        MediaQuery.textScalerOf(tester.element(find.text('Study'))).scale(16),
        32,
      );
      expect(tester.getTopLeft(find.text('Study')).dx, 12);
      expect(tester.getTopRight(find.byType(IconButton)).dx, 788);
    },
  );
  testWidgets('aligns the title and actions to a centered column', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: ScreenAppBar(
            maxWidth: 600,
            title: const Text('Ajustes'),
            actions: [
              IconButton(icon: const Icon(Icons.help), onPressed: () {}),
            ],
          ),
        ),
      ),
    );
    expect(tester.getTopLeft(find.text('Ajustes')).dx, 100);
    expect(tester.getTopRight(find.byType(IconButton)).dx, 700);
    expect(
      tester.getSize(find.byType(IconButton)).shortestSide,
      greaterThanOrEqualTo(48),
    );
  });
}
