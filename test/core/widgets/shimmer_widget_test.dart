import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/shimmer_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  group('loading semantics', () {
    Widget app(Widget child) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    );

    Finder semanticsUnderShimmer() => find.descendant(
      of: find.byType(ShimmerWidget),
      matching: find.byType(Semantics),
    );

    testWidgets('a bare shimmer never announces Loading', (tester) async {
      await tester.pumpWidget(app(const ShimmerWidget(width: 100, height: 20)));

      expect(semanticsUnderShimmer(), findsNothing);
    });

    testWidgets('announceLoading opts into exactly one live region', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(const ShimmerWidget(width: 100, height: 20, announceLoading: true)),
      );

      expect(semanticsUnderShimmer(), findsOneWidget);
      final semantics = tester.widget<Semantics>(semanticsUnderShimmer());
      expect(semantics.properties.liveRegion, isTrue);
      expect(
        semantics.properties.label,
        lookupAppLocalizations(const Locale('en')).loading,
      );
    });
  });

  for (final theme in [AppTheme.lightTheme(), AppTheme.darkTheme()]) {
    for (final width in [375.0, 1200.0]) {
      testWidgets(
        'pulse keeps 3:1 contrast in ${theme.brightness.name} at $width',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 800);
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: const Scaffold(
                body: ShimmerWidget(width: double.infinity, height: 100),
              ),
            ),
          );

          final shimmer = find.byType(ShimmerWidget);
          final block = find.descendant(
            of: shimmer,
            matching: find.byType(Container),
          );
          BoxDecoration decoration() =>
              tester.widget<Container>(block).decoration! as BoxDecoration;
          expect(tester.getSize(block), Size(width, 100));
          expect(decoration().borderRadius, AppRadius.circularMd);
          final fills = <Color>[decoration().color!];
          for (var frame = 0; frame < 2; frame++) {
            await tester.pump(Timeouts.dashboardAnimation ~/ 2);
            fills.add(decoration().color!);
          }
          expect(fills.toSet(), hasLength(3));
          expect(
            find.descendant(of: shimmer, matching: find.byType(Opacity)),
            findsNothing,
          );
          for (final fill in fills) {
            expect(fill.a, 1);
            for (final background in [
              theme.scaffoldBackgroundColor,
              theme.cardTheme.color!,
            ]) {
              final foregroundLuminance = fill.computeLuminance();
              final backgroundLuminance = background.computeLuminance();
              final ratio =
                  (math.max(foregroundLuminance, backgroundLuminance) + .05) /
                  (math.min(foregroundLuminance, backgroundLuminance) + .05);
              expect(
                ratio,
                greaterThanOrEqualTo(3),
                reason: '$fill on $background',
              );
            }
          }
        },
      );
    }
  }
}
