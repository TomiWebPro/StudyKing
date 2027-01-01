import 'dart:ui';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/practice/presentation/widgets/confidence_selector.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _buildTestApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  group('ConfidenceSelector', () {
    group('widget', () {
      Widget buildSelector({int value = 3, void Function(int)? onChanged}) {
        return _buildTestApp(
          ConfidenceSelector(value: value, onChanged: onChanged ?? (_) {}),
        );
      }

      testWidgets('renders title text', (tester) async {
        await tester.pumpWidget(buildSelector());
        await tester.pumpAndSettle();

        expect(find.text('How confident are you?'), findsOneWidget);
      });

      testWidgets('renders five rating buttons 1 through 5', (tester) async {
        await tester.pumpWidget(buildSelector());
        await tester.pumpAndSettle();

        expect(find.text('1'), findsOneWidget);
        expect(find.text('2'), findsOneWidget);
        expect(find.text('3'), findsOneWidget);
        expect(find.text('4'), findsOneWidget);
        expect(find.text('5'), findsOneWidget);
      });

      testWidgets('shows label for the selected value 1', (tester) async {
        await tester.pumpWidget(buildSelector(value: 1));
        await tester.pumpAndSettle();

        expect(find.text('Not confident at all'), findsOneWidget);
      });

      testWidgets('shows label for the selected value 2', (tester) async {
        await tester.pumpWidget(buildSelector(value: 2));
        await tester.pumpAndSettle();

        expect(find.text('Slightly confident'), findsOneWidget);
      });

      testWidgets('shows label for the selected value 3', (tester) async {
        await tester.pumpWidget(buildSelector(value: 3));
        await tester.pumpAndSettle();

        expect(find.text('Moderately confident'), findsOneWidget);
      });

      testWidgets('shows label for the selected value 4', (tester) async {
        await tester.pumpWidget(buildSelector(value: 4));
        await tester.pumpAndSettle();

        expect(find.text('Quite confident'), findsOneWidget);
      });

      testWidgets('shows label for the selected value 5', (tester) async {
        await tester.pumpWidget(buildSelector(value: 5));
        await tester.pumpAndSettle();

        expect(find.text('Very confident'), findsOneWidget);
      });

      testWidgets('calls onChanged when a rating is tapped', (tester) async {
        int? captured;
        await tester.pumpWidget(_buildTestApp(
          ConfidenceSelector(
            value: 1,
            onChanged: (v) => captured = v,
          ),
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.text('4'));
        await tester.pumpAndSettle();

        expect(captured, 4);
      });

      testWidgets('highlights selected rating with bold text', (tester) async {
        await tester.pumpWidget(buildSelector(value: 3));
        await tester.pumpAndSettle();

        final text3 = tester.widget<Text>(find.text('3'));
        expect(text3.style?.fontWeight, FontWeight.bold);
      });

      testWidgets('does not bold non-selected ratings', (tester) async {
        await tester.pumpWidget(buildSelector(value: 3));
        await tester.pumpAndSettle();

        final text1 = tester.widget<Text>(find.text('1'));
        expect(text1.style?.fontWeight, FontWeight.normal);
      });

      testWidgets('renders Wrap layout for rating buttons', (tester) async {
        await tester.pumpWidget(buildSelector());
        await tester.pumpAndSettle();

        expect(find.byType(Wrap), findsOneWidget);
      });

      testWidgets('renders Semantics for accessibility', (tester) async {
        await tester.pumpWidget(buildSelector());
        await tester.pumpAndSettle();

        expect(find.byType(Semantics), findsWidgets);
      });

      testWidgets('renders AnimatedContainer for each rating', (tester) async {
        await tester.pumpWidget(buildSelector());
        await tester.pumpAndSettle();

        expect(find.byType(AnimatedContainer), findsNWidgets(5));
      });

      testWidgets('exposes a descriptive accessible name for every rating', (tester) async {
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(buildSelector());
        await tester.pumpAndSettle();

        expect(tester.getSemantics(find.text('1')).label, contains('Not confident at all'));
        expect(tester.getSemantics(find.text('2')).label, contains('Slightly confident'));
        expect(tester.getSemantics(find.text('3')).label, contains('Moderately confident'));
        expect(tester.getSemantics(find.text('4')).label, contains('Quite confident'));
        expect(tester.getSemantics(find.text('5')).label, contains('Very confident'));
        handle.dispose();
      });

      testWidgets('marks only the selected rating as selected in semantics', (tester) async {
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(buildSelector(value: 3));
        await tester.pumpAndSettle();

        expect(
          tester.getSemantics(find.text('3')).getSemanticsData().flagsCollection.isSelected,
          equals(Tristate.isTrue),
        );
        expect(
          tester.getSemantics(find.text('2')).getSemanticsData().flagsCollection.isSelected,
          equals(Tristate.isFalse),
        );
        handle.dispose();
      });

      testWidgets('keeps every rating at the minimum tap target on a narrow screen', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(240, 600);
        addTearDown(tester.view.reset);
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(buildSelector());
        await tester.pumpAndSettle();

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        handle.dispose();
      });

      testWidgets('calls onChanged with correct rating when tapping each button', (tester) async {
        for (final expected in [1, 2, 3, 4, 5]) {
          int? captured;
          await tester.pumpWidget(_buildTestApp(
            ConfidenceSelector(
              value: 1,
              onChanged: (v) => captured = v,
            ),
          ));
          await tester.pumpAndSettle();

          await tester.tap(find.text('$expected'));
          await tester.pumpAndSettle();

          expect(captured, expected);
        }
      });
    });
  });
}
