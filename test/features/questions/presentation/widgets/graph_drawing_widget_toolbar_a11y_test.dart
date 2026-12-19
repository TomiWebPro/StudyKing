import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/questions/presentation/widgets/graph_drawing_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

final _l10n = AppLocalizationsEn();

Widget buildWidget() {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: GraphDrawingWidget(onDrawingComplete: (_) {})),
  );
}

void main() {
  group('GraphDrawingWidget toolbar accessibility', () {
    List<String> allControlLabels() => <String>[
      _l10n.colorBlack,
      _l10n.colorRed,
      _l10n.colorBlue,
      _l10n.colorGreen,
      _l10n.colorOrange,
      _l10n.colorPurple,
      _l10n.strokeWidthThin,
      _l10n.strokeWidthMedium,
      _l10n.strokeWidthThick,
    ];

    testWidgets(
      'every color and stroke control is named, reports its state and is >= 48dp',
      (tester) async {
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(buildWidget());

        for (final label in allControlLabels()) {
          final finder = find.bySemanticsLabel(label);
          expect(
            finder,
            findsOneWidget,
            reason: 'control "$label" must expose a name',
          );
          final size = tester.getSize(finder);
          expect(
            size.width,
            greaterThanOrEqualTo(48.0),
            reason: '"$label" width',
          );
          expect(
            size.height,
            greaterThanOrEqualTo(48.0),
            reason: '"$label" height',
          );
          expect(
            tester.getSemantics(finder),
            isSemantics(
              isButton: true,
              hasSelectedState: true,
              hasTapAction: true,
            ),
            reason: '"$label" must be a button with a selected state',
          );
        }

        // Initial state: black color and thin stroke are the defaults.
        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.colorBlack)),
          isSemantics(isSelected: true),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.colorRed)),
          isSemantics(isSelected: false),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.strokeWidthThin)),
          isSemantics(isSelected: true),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.strokeWidthThick)),
          isSemantics(isSelected: false),
        );

        tester.semantics.tap(find.semantics.byLabel(_l10n.colorRed));
        await tester.pump();
        tester.semantics.tap(find.semantics.byLabel(_l10n.strokeWidthThick));
        await tester.pump();

        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.colorRed)),
          isSemantics(isSelected: true),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.colorBlack)),
          isSemantics(isSelected: false),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.strokeWidthThick)),
          isSemantics(isSelected: true),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.strokeWidthThin)),
          isSemantics(isSelected: false),
        );
        handle.dispose();
      },
    );

    testWidgets('controls are keyboard focusable and activatable', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(buildWidget());

      // Focus order: four tool buttons, then the six color swatches, then the
      // three stroke width buttons. Six tabs land on the red swatch.
      for (var i = 0; i < 6; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(
        tester.getSemantics(find.bySemanticsLabel(_l10n.colorRed)),
        isSemantics(isSelected: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel(_l10n.colorBlack)),
        isSemantics(isSelected: false),
      );

      // From red, seven more tabs land on the thick stroke button.
      for (var i = 0; i < 7; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(
        tester.getSemantics(find.bySemanticsLabel(_l10n.strokeWidthThick)),
        isSemantics(isSelected: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel(_l10n.strokeWidthThin)),
        isSemantics(isSelected: false),
      );
      handle.dispose();
    });
  });
}
