import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/questions/presentation/widgets/canvas_drawing_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

final _l10n = AppLocalizationsEn();

Widget buildWidget() {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: CanvasDrawingWidget(
        onDrawingComplete: (_) {},
        showStrokeWidth: true,
        showColorPicker: true,
      ),
    ),
  );
}

void main() {
  group('CanvasDrawingWidget toolbar accessibility', () {
    List<String> allControlLabels() => <String>[
      _l10n.strokeWidthThin,
      _l10n.strokeWidthMedium,
      _l10n.strokeWidthThick,
      _l10n.colorBlack,
      _l10n.colorRed,
      _l10n.colorBlue,
      _l10n.colorGreen,
      _l10n.colorOrange,
      _l10n.colorPurple,
      _l10n.colorBrown,
      _l10n.colorGrey,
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

        // Initial state: black color; the default stroke width (3.0) matches
        // none of the three presets.
        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.colorBlack)),
          isSemantics(isSelected: true),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.colorGrey)),
          isSemantics(isSelected: false),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.strokeWidthThin)),
          isSemantics(isSelected: false),
        );

        tester.semantics.tap(find.semantics.byLabel(_l10n.colorGrey));
        await tester.pump();
        tester.semantics.tap(find.semantics.byLabel(_l10n.strokeWidthMedium));
        await tester.pump();

        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.colorGrey)),
          isSemantics(isSelected: true),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.colorBlack)),
          isSemantics(isSelected: false),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.strokeWidthMedium)),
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

      // Focus order with tools hidden: three stroke buttons, then the eight
      // color swatches. Three tabs land on the thick stroke button.
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(
        tester.getSemantics(find.bySemanticsLabel(_l10n.strokeWidthThick)),
        isSemantics(isSelected: true),
      );

      // From thick, two more tabs land on the red swatch.
      for (var i = 0; i < 2; i++) {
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
      handle.dispose();
    });
  });
}
