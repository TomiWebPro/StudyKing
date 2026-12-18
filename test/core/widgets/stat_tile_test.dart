import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/stat_tile.dart';

void main() {
  testWidgets('narrow practice summaries reflow into rows at large scale', (
    tester,
  ) async {
    for (final scale in [1.0, 2.0]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: const Size(375, 800),
                textScaler: TextScaler.linear(scale),
              ),
              child: SizedBox(
                width: 319,
                child: StatTile.group(const [
                  StatTile(
                    icon: Icons.today,
                    label: 'Preguntas hoy',
                    value: '2',
                  ),
                  StatTile(
                    icon: Icons.schedule,
                    label: 'Pendientes de repaso',
                    value: '3',
                  ),
                  StatTile(icon: Icons.book, label: 'Materias', value: '4'),
                ]),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final first = tester.getCenter(find.byIcon(Icons.today));
      final second = tester.getCenter(find.byIcon(Icons.schedule));
      if (scale == 1) {
        expect(first.dy, second.dy);
      } else {
        expect(first.dx, second.dx);
        expect(first.dy, lessThan(second.dy));
        expect(
          tester.getRect(find.text('Pendientes de repaso')).width,
          greaterThan(150),
        );
      }
    }
  });

  testWidgets(
    'app font size and platform scaling both affect rendered captions',
    (tester) async {
      Future<double> labelHeight(double fontSize, double scale) async {
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: AppTheme.lightTheme(fontSize: fontSize),
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: const StatTile(
                  icon: Icons.school,
                  label: 'Topics',
                  value: '3',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return tester.getSize(find.text('Topics')).height;
      }

      expect(await labelHeight(10, 1), lessThan(await labelHeight(16, 1)));
      expect(await labelHeight(16, 2), lessThan(await labelHeight(30, 2)));
    },
  );

  testWidgets('large text scales the glyph and lets the label wrap', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(2)),
            child: SizedBox(
              width: 120,
              child: StatTile(
                icon: Icons.school,
                label: 'Pendientes de repaso',
                value: '12',
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byIcon(Icons.school)), const Size.square(30));
    expect(
      tester.getSize(find.text('Pendientes de repaso')).height,
      greaterThan(tester.getSize(find.text('12')).height),
    );
  });

  testWidgets('valueScale shrinks the value text, null keeps it at full size', (
    tester,
  ) async {
    Future<Size> valueSize(double? scale) async {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: StatTile(
                icon: Icons.school,
                label: 'Questions',
                value: '25 questions',
                valueScale: scale,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.getSize(find.text('25 questions'));
    }

    final full = await valueSize(null);
    final scaled = await valueSize(0.5);
    expect(scaled.height, lessThan(full.height));
    expect(scaled.width, lessThan(full.width));
  });
}
