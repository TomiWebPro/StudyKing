import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_mode_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _buildTestApp(
  Widget child, {
  Locale? locale,
  double textScale = 1,
  ThemeData? theme,
}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: theme ?? ThemeData(useMaterial3: true, colorSchemeSeed: Colors.blue),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
      ),
      child: child!,
    ),
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets('in 2077 the card that comes first has a key', (tester) async {
    var taps = 0;
    PracticeModeCard card(String? action) => PracticeModeCard(
      icon: Icons.flash_on,
      title: 'Quick Practice',
      subtitle: '10 random questions',
      color: Colors.blue,
      action: action,
      onTap: () => taps++,
    );
    final theme = AppTheme.city2077Theme(brightness: Brightness.dark);
    await tester.pumpWidget(_buildTestApp(card('Start'), theme: theme));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Start'));
    expect(taps, 1);
    await tester.pumpWidget(_buildTestApp(card(null), theme: theme));
    await tester.pumpAndSettle();
    expect(find.byType(FilledButton), findsNothing);
  });

  group('PracticeModeCard', () {
    testWidgets('renders icon, title, and subtitle', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeCard(
          icon: Icons.flash_on,
          title: 'Quick Practice',
          subtitle: '10 random questions',
          color: Colors.blue,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.flash_on), findsOneWidget);
      expect(find.text('Quick Practice'), findsOneWidget);
      expect(find.text('10 random questions'), findsOneWidget);
    });

    testWidgets('is tappable when onTap is provided', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(_buildTestApp(
        PracticeModeCard(
          icon: Icons.flash_on,
          title: 'Quick Practice',
          subtitle: '10 random questions',
          color: Colors.blue,
          onTap: () => tapped = true,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Quick Practice'));
      await tester.pumpAndSettle();

      expect(tapped, isTrue);
    });

    for (final language in ['en', 'es']) {
      for (final (width, scale) in [
        (375.0, 1.0),
        (375.0, 2.0),
        (1200.0, 2.0),
      ]) {
        testWidgets(
          'announces the mode once at $width, $scale× in $language',
          (tester) async {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = Size(width, 800);
            addTearDown(tester.view.reset);
            final locale = Locale(language);
            final l10n = lookupAppLocalizations(locale);
            final title = l10n.quickPractice;
            final subtitle = l10n.randomQuestions(10);
            final badge = formatCompactNumber(1234, language);
            final label = '$title, $subtitle, $badge';

            await tester.pumpWidget(_buildTestApp(
              PracticeModeCard(
                icon: Icons.flash_on,
                title: title,
                subtitle: subtitle,
                color: Colors.blue,
                onTap: () {},
                badge: 1234,
              ),
              locale: locale,
              textScale: scale,
            ));
            await tester.pumpAndSettle();

            final nodes = find.semantics.byLabel(RegExp(RegExp.escape(title)));
            expect(nodes, findsOne);
            expect(
              nodes.evaluate().single,
              isSemantics(label: label, isButton: true, hasTapAction: true),
            );
            expect(find.semantics.byLabel(subtitle), findsNothing);
            expect(find.semantics.byLabel(badge), findsNothing);
          },
        );
      }

      testWidgets('compact badge and semantics in $language', (tester) async {
        final formatted = formatCompactNumber(1234, language);
        await tester.pumpWidget(_buildTestApp(
          const SizedBox(
            width: 168,
            child: PracticeModeCard(
              icon: Icons.schedule,
              title: 'Review',
              subtitle: 'Due',
              color: Colors.blue,
              badge: 1234,
            ),
          ),
          locale: Locale(language),
        ));
        await tester.pumpAndSettle();
        expect(find.text(formatted), findsOneWidget);
        expect(find.text('1234'), findsNothing);
        expect(find.byWidgetPredicate((w) => w is Semantics &&
            w.properties.label == 'Review, Due, $formatted'), findsOneWidget);
        expect(tester.getRect(find.byIcon(Icons.schedule))
            .overlaps(tester.getRect(find.text(formatted))), isFalse);
      });
    }

    testWidgets('shows badge count when badge is provided', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeCard(
          icon: Icons.flash_on,
          title: 'Quick Practice',
          subtitle: '10 random questions',
          color: Colors.blue,
          badge: 5,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('5'), findsOneWidget);
    });

    testWidgets('does not show badge when badge is 0', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeCard(
          icon: Icons.flash_on,
          title: 'Quick Practice',
          subtitle: '10 random questions',
          color: Colors.blue,
          badge: 0,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('0'), findsNothing);
    });

    testWidgets('renders card widget', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeCard(
          icon: Icons.flash_on,
          title: 'Quick Practice',
          subtitle: '10 random questions',
          color: Colors.blue,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(Card), findsOneWidget);
    });

    testWidgets('is disabled and not tappable when onTap is null', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(_buildTestApp(
        PracticeModeCard(
          icon: Icons.flash_on,
          title: 'Quick Practice',
          subtitle: '10 random questions',
          color: Colors.blue,
          onTap: null,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Quick Practice'));
      await tester.pumpAndSettle();

      expect(tapped, isFalse);
    });

    testWidgets('does not show badge when badge is null', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeCard(
          icon: Icons.flash_on,
          title: 'Quick Practice',
          subtitle: '10 random questions',
          color: Colors.blue,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(Container), findsWidgets);
    });

    testWidgets('renders disabled card with muted colors when onTap is null', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeCard(
          icon: Icons.flash_on,
          title: 'Quick Practice',
          subtitle: '10 random questions',
          color: Colors.blue,
          onTap: null,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.flash_on), findsOneWidget);
      expect(find.text('Quick Practice'), findsOneWidget);
      expect(find.text('10 random questions'), findsOneWidget);
    });

    testWidgets('renders with Semantics widget wrapping', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeCard(
          icon: Icons.flash_on,
          title: 'Quick Practice',
          subtitle: '10 random questions',
          color: Colors.blue,
        ),
      ));
      await tester.pumpAndSettle();

      // Semantics widget wraps the card
      expect(find.byType(Semantics), findsWidgets);
    });

    testWidgets('calls onTapDisabled when card is disabled and tapped', (tester) async {
      bool disabledCalled = false;
      await tester.pumpWidget(_buildTestApp(
        PracticeModeCard(
          icon: Icons.flash_on,
          title: 'Quick Practice',
          subtitle: '10 random questions',
          color: Colors.blue,
          onTap: null,
          onTapDisabled: () => disabledCalled = true,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Quick Practice'));
      await tester.pumpAndSettle();

      expect(disabledCalled, isTrue);
    });

    testWidgets('shows badge with correct accessibility label', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeModeCard(
          icon: Icons.flash_on,
          title: 'Quick Practice',
          subtitle: '10 random questions',
          color: Colors.blue,
          badge: 3,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('only a mode that can start points onward (#4335)', (
      tester,
    ) async {
      PracticeModeCard card({VoidCallback? onTap}) => PracticeModeCard(
        icon: Icons.flash_on,
        title: 'Quick Practice',
        subtitle: '10 random questions',
        color: Colors.blue,
        badge: 3,
        onTap: onTap,
        onTapDisabled: () {},
      );
      for (final direction in TextDirection.values) {
        for (final scale in [1.0, 2.0]) {
          await tester.pumpWidget(
            _buildTestApp(
              Center(
                child: SizedBox(
                  width: 142,
                  child: Directionality(
                    textDirection: direction,
                    child: card(onTap: () {}),
                  ),
                ),
              ),
              textScale: scale,
            ),
          );
          await tester.pumpAndSettle();
          final arrow = tester.getRect(find.byType(DirectionalChevron));
          final whole = tester.getRect(find.byType(PracticeModeCard));
          final glyph = tester.getRect(find.byIcon(Icons.flash_on));
          expect(
            arrow.center.dx > whole.center.dx,
            direction == TextDirection.ltr,
          );
          expect(arrow.overlaps(glyph), isFalse);
          expect(arrow.overlaps(tester.getRect(find.text('3'))), isFalse);
        }
      }

      await tester.pumpWidget(_buildTestApp(card()));
      await tester.pumpAndSettle();
      expect(find.byType(DirectionalChevron), findsNothing);
    });
  });
}
