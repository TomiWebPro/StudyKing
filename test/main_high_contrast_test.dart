import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/main.dart' show AppMediaQueryOverrides;

void main() {
  group('AppMediaQueryOverrides highContrast propagation (#772)', () {
    testWidgets(
      'in-app high contrast is visible via MediaQuery.highContrastOf in subtree',
      (tester) async {
        bool? captured;
        await tester.pumpWidget(
          MaterialApp(
            home: AppMediaQueryOverrides(
              boldText: false,
              highContrast: true,
              disableAnimations: false,
              child: Builder(
                builder: (context) {
                  captured = MediaQuery.highContrastOf(context);
                  return const SizedBox();
                },
              ),
            ),
          ),
        );
        await tester.pump();
        expect(captured, isTrue);
      },
    );

    testWidgets('high contrast off stays off in subtree', (tester) async {
      bool? captured;
      await tester.pumpWidget(
        MaterialApp(
          home: AppMediaQueryOverrides(
            boldText: false,
            highContrast: false,
            disableAnimations: false,
            child: Builder(
              builder: (context) {
                captured = MediaQuery.highContrastOf(context);
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      await tester.pump();
      expect(captured, isFalse);
    });

    testWidgets(
      'MaterialApp.builder wiring propagates high contrast to home subtree',
      (tester) async {
        // Mirrors StudyKingApp.builder: useHighContrast =
        // systemHighContrast || settings.highContrastEnabled, with the
        // in-app setting on and the system value off.
        const settingsHighContrast = true;
        bool? captured;
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) {
              final useHighContrast =
                  MediaQuery.highContrastOf(context) || settingsHighContrast;
              return AppMediaQueryOverrides(
                boldText: false,
                highContrast: useHighContrast,
                disableAnimations: false,
                child: child!,
              );
            },
            home: Builder(
              builder: (context) {
                captured = MediaQuery.highContrastOf(context);
                return const SizedBox();
              },
            ),
          ),
        );
        await tester.pump();
        expect(captured, isTrue);
      },
    );
  });

  group('AppMediaQueryOverrides textScaler clamp (#1789)', () {
    Future<double> effectiveScale(
        WidgetTester tester, double systemScale) async {
      double? captured;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(systemScale)),
            child: AppMediaQueryOverrides(
              boldText: false,
              highContrast: false,
              disableAnimations: false,
              child: Builder(
                builder: (context) {
                  captured = MediaQuery.textScalerOf(context).scale(1);
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return captured!;
    }

    testWidgets('system text scale 3.0 is capped at 2.0', (tester) async {
      expect(await effectiveScale(tester, 3.0), 2.0);
    });

    testWidgets('system text scale below 1.0 is clamped up to 1.0',
        (tester) async {
      expect(await effectiveScale(tester, 0.5), 1.0);
    });

    testWidgets('system text scale within range is unchanged',
        (tester) async {
      expect(await effectiveScale(tester, 1.5), 1.5);
    });
  });
}
