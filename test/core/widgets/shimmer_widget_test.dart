import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/shimmer_widget.dart';

void main() {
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
