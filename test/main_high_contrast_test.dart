import 'package:flutter/material.dart';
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
}
