import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:studyking/core/theme/app_theme.dart';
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

  testWidgets('1999: a single entry stands beside the others', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = phone;
    addTearDown(tester.view.reset);
    var opened = false;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.archive1999Theme(brightness: Brightness.dark),
      home: Scaffold(
        appBar: ScreenAppBar(
          title: const Text('Home'),
          commands: [
            AppBarAction(Icons.settings, 'Settings', () {}, primary: true),
            AppBarAction(Icons.help, 'Help', () => opened = true),
          ],
        ),
      ),
    ));
    expect(find.byTooltip('More options'), findsNothing);
    await tester.tap(find.byTooltip('Help'));
    expect(opened, isTrue);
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

  testWidgets('a one-line title reserves a single title line at 2x', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = phone;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    late double oneLine;
    late double twoLines;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Builder(
          builder: (context) {
            oneLine = ScreenAppBar.heightFor(context, titleLines: 1);
            twoLines = ScreenAppBar.heightFor(context);
            return const SizedBox();
          },
        ),
      ),
    );

    // titleLarge is 22sp at height 1.3, so 2x gives ceil(57.2) or
    // ceil(114.4) before the 120dp cap.
    expect(oneLine, 58);
    expect(twoLines, 115);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Scaffold(
          appBar: ScreenAppBar(
            toolbarHeight: oneLine,
            titleLines: 1,
            title: const Text('Study Planner'),
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byType(AppBar)).height, oneLine);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.text('Study Planner'),
    );
    expect(paragraph.maxLines, 1);
    expect(paragraph.didExceedMaxLines, isFalse);
  });

  testWidgets('the title-line hint does not change desktop geometry', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = desktop;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    late double hinted;
    late double plain;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Builder(
          builder: (context) {
            hinted = ScreenAppBar.heightFor(context, titleLines: 1);
            plain = ScreenAppBar.heightFor(context);
            return const SizedBox();
          },
        ),
      ),
    );

    expect(hinted, plain);
    expect(hinted, 72);
  });
}
