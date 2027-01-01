import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/color_utils.dart';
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
    // Mirrors the widget's private preset list so the test can predict which
    // swatches survive the contrast filter for the active theme.
    const presetColors = <Color>[
      Colors.red,
      Colors.blue,
      Colors.green,
      Colors.orange,
      Colors.purple,
      Colors.brown,
      Colors.grey,
    ];

    /// Color and stroke controls: buttons that carry a label and a selected
    /// state (tool buttons have no selected state).
    Finder toolbarControls() => find.descendant(
      of: find.byType(CanvasDrawingWidget),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.button == true &&
            widget.properties.selected != null &&
            widget.properties.label != null,
      ),
    );

    testWidgets(
      'every color and stroke control is named, reports its state and is >= 48dp',
      (tester) async {
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(buildWidget());

        final scheme = Theme.of(
          tester.element(find.byType(CanvasDrawingWidget)),
        ).colorScheme;
        final expectedSwatches =
            1 +
            ColorUtils.contrastingPalette(presetColors, scheme.surface).length;

        final controls = toolbarControls().evaluate().toList();
        expect(controls.length, 3 + expectedSwatches);

        final labels = <String>[];
        for (final element in controls) {
          final label = (element.widget as Semantics).properties.label!;
          labels.add(label);
          final finder = find.byElementPredicate(
            (candidate) => candidate == element,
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
        expect(
          labels.toSet().length,
          labels.length,
          reason: 'every control must expose a distinct label',
        );

        // Initial state: the default ink is selected; the default stroke width
        // (3.0) matches none of the three presets.
        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.colorDefaultInk)),
          isSemantics(isSelected: true),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.colorRed)),
          isSemantics(isSelected: false),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.strokeWidthThin)),
          isSemantics(isSelected: false),
        );

        tester.semantics.tap(find.semantics.byLabel(_l10n.colorRed));
        await tester.pump();
        tester.semantics.tap(find.semantics.byLabel(_l10n.strokeWidthMedium));
        await tester.pump();

        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.colorRed)),
          isSemantics(isSelected: true),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel(_l10n.colorDefaultInk)),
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

      // Focus order with tools hidden: three stroke buttons, then the swatches
      // (the default ink first). Three tabs land on the thick stroke button.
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
        tester.getSemantics(find.bySemanticsLabel(_l10n.colorDefaultInk)),
        isSemantics(isSelected: false),
      );
      handle.dispose();
    });
  });
}
