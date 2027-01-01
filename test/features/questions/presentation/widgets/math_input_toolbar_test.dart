import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/questions/presentation/widgets/math_expression_widget.dart';
import 'package:studyking/features/questions/presentation/widgets/math_input_toolbar.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _buildTestApp(Widget widget) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: widget,
    ),
  );
}

void main() {
  group('MathInputToolbar', () {
    testWidgets('renders all symbol buttons', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      expect(find.byType(SingleChildScrollView), findsOneWidget);
      expect(find.byType(InkWell), findsNWidgets(17));
    });

    testWidgets('tapping ^ symbol inserts caret at end', (tester) async {
      final controller = TextEditingController(text: 'x');
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('xⁿ'));
      await tester.pumpAndSettle();

      expect(controller.text, 'x^');
      expect(controller.selection.baseOffset, 2);
    });

    testWidgets('tapping sqrt symbol at cursor position', (tester) async {
      final controller = TextEditingController(text: 'x+1');
      controller.selection = TextSelection.collapsed(offset: 1);
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('√'));
      await tester.pumpAndSettle();

      expect(controller.text, r'x\sqrt{+1');
      expect(controller.selection.baseOffset, 7);
    });

    testWidgets('tapping pi inserts pi symbol text', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('π'));
      await tester.pumpAndSettle();

      expect(controller.text, r'\pi');
    });

    testWidgets('tapping theta inserts theta text', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('θ'));
      await tester.pumpAndSettle();

      expect(controller.text, r'\theta');
    });

    testWidgets('tapping alpha inserts alpha text', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('α'));
      await tester.pumpAndSettle();

      expect(controller.text, r'\alpha');
    });

    testWidgets('tapping infty inserts infty text', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('∞'));
      await tester.pumpAndSettle();

      expect(controller.text, r'\infty');
    });

    testWidgets('tapping sum inserts sum text', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('Σ'));
      await tester.pumpAndSettle();

      expect(controller.text, r'\sum');
    });

    testWidgets('tapping int inserts int text', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('∫'));
      await tester.pumpAndSettle();

      expect(controller.text, r'\int');
    });

    testWidgets('tapping frac inserts frac template text', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('a/b'));
      await tester.pumpAndSettle();

      expect(controller.text, r'\frac{}{}');
    });

    testWidgets('tapping pm inserts plusminus text', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('±'));
      await tester.pumpAndSettle();

      expect(controller.text, r'\pm');
    });

    testWidgets('tapping times inserts times text', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('×'));
      await tester.pumpAndSettle();

      expect(controller.text, r'\times');
    });

    testWidgets('tapping rightarrow inserts rightarrow text', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('→'));
      await tester.pumpAndSettle();

      expect(controller.text, r'\rightarrow');
    });

    testWidgets('tapping geq inserts geq text', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('≥'));
      await tester.pumpAndSettle();

      expect(controller.text, r'\ge');
    });

    testWidgets('tapping leq inserts leq text', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.ensureVisible(find.text('≤'));
      await tester.tap(find.text('≤'));
      await tester.pumpAndSettle();

      expect(controller.text, r'\le');
    });

    testWidgets('tapping neq inserts neq text', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.ensureVisible(find.text('≠'));
      await tester.tap(find.text('≠'));
      await tester.pumpAndSettle();

      expect(controller.text, r'\neq');
    });

    testWidgets('inserts at cursor position when not at end', (tester) async {
      final controller = TextEditingController(text: 'ab');
      controller.selection = TextSelection.collapsed(offset: 1);
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('xⁿ'));
      await tester.pumpAndSettle();

      expect(controller.text, 'a^b');
      expect(controller.selection.baseOffset, 2);
    });

    testWidgets('inserting with a non-collapsed selection replaces the selected text', (tester) async {
      final controller = TextEditingController(text: 'abcd');
      controller.selection = const TextSelection(baseOffset: 1, extentOffset: 3);
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('xⁿ'));
      await tester.pumpAndSettle();

      expect(controller.text, 'a^d');
      expect(controller.selection.isCollapsed, isTrue);
      expect(controller.selection.baseOffset, 2);
    });

    testWidgets('reversed selection range is replaced from start to end', (tester) async {
      final controller = TextEditingController(text: 'abcd');
      controller.selection = const TextSelection(baseOffset: 3, extentOffset: 1);
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('xⁿ'));
      await tester.pumpAndSettle();

      expect(controller.text, 'a^d');
      expect(controller.selection.baseOffset, 2);
    });

    testWidgets('multiple taps insert multiple symbols', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('π'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('×'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('xⁿ'));
      await tester.pumpAndSettle();

      expect(controller.text, r'\pi\times^');
    });

    testWidgets('all symbol buttons have semantics', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      final semantics = find.descendant(
        of: find.byType(MathInputToolbar),
        matching: find.bySemanticsLabel(RegExp(r'.+')),
      );
      expect(semantics, findsNWidgets(17));
    });

    testWidgets('every symbol button has a minimum 48x48 tap target (#3375)', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      final buttons = find.byType(InkWell);
      expect(buttons, findsNWidgets(17));
      for (var i = 0; i < 17; i++) {
        final rect = tester.getRect(buttons.at(i));
        expect(
          rect.width,
          greaterThanOrEqualTo(48.0),
          reason: 'button $i width',
        );
        expect(
          rect.height,
          greaterThanOrEqualTo(48.0),
          reason: 'button $i height',
        );
      }
    });

    testWidgets('buttons grow instead of clipping at 2x text scale (#3375)', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: MathInputToolbar(controller: controller),
          ),
        ),
      ));

      expect(tester.takeException(), isNull);
      final rect = tester.getRect(find.byType(InkWell).first);
      expect(rect.width, greaterThanOrEqualTo(48.0));
      expect(rect.height, greaterThanOrEqualTo(48.0));
    });

    testWidgets('symbol button semantics announce human labels, not LaTeX (#3375)', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      final l10n = AppLocalizations.of(tester.element(find.byType(MathInputToolbar)))!;
      final expected = [
        l10n.insertMathSymbol(l10n.mathSymbolPower),
        l10n.insertMathSymbol(l10n.mathSymbolSubscript),
        l10n.insertMathSymbol(l10n.mathSymbolSquareRoot),
        l10n.insertMathSymbol(l10n.mathSymbolPi),
        l10n.insertMathSymbol(l10n.mathSymbolTheta),
        l10n.insertMathSymbol(l10n.mathSymbolAlpha),
        l10n.insertMathSymbol(l10n.mathSymbolBeta),
        l10n.insertMathSymbol(l10n.mathSymbolInfinity),
        l10n.insertMathSymbol(l10n.mathSymbolSum),
        l10n.insertMathSymbol(l10n.mathSymbolIntegral),
        l10n.insertMathSymbol(l10n.mathSymbolFraction),
        l10n.insertMathSymbol(l10n.mathSymbolPlusMinus),
        l10n.insertMathSymbol(l10n.mathSymbolTimes),
        l10n.insertMathSymbol(l10n.mathSymbolRightArrow),
        l10n.insertMathSymbol(l10n.mathSymbolGreaterOrEqual),
        l10n.insertMathSymbol(l10n.mathSymbolLessOrEqual),
        l10n.insertMathSymbol(l10n.mathSymbolNotEqual),
      ];

      final handle = tester.ensureSemantics();
      final targets = find.byType(InkWell);
      expect(targets, findsNWidgets(17));
      for (var i = 0; i < 17; i++) {
        final node = tester.getSemantics(targets.at(i));
        expect(node.label, expected[i], reason: 'button $i label');
        expect(node.label.startsWith(r'\'), isFalse, reason: 'button $i announces LaTeX');
        expect(node.label.contains('{'), isFalse, reason: 'button $i announces LaTeX');
        expect(
          node.getSemanticsData().hasAction(SemanticsAction.tap),
          isTrue,
          reason: 'button $i is announced but not actionable',
        );
      }

      // The announced action must actually insert, not just exist.
      final firstNode = tester.getSemantics(targets.first);
      firstNode.owner!.performAction(firstNode.id, SemanticsAction.tap);
      await tester.pump();
      expect(controller.text, '^');
      handle.dispose();
    });

    testWidgets('handles empty controller gracefully', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      await tester.tap(find.text('xⁿ'));
      await tester.pumpAndSettle();

      expect(controller.text, '^');
    });

    testWidgets('renders with showPreview true does not crash', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(
          controller: controller,
          showPreview: true,
        ),
      ));

      expect(find.byType(MathInputToolbar), findsOneWidget);
    });

    testWidgets('renders with showPreview false does not crash', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(
          controller: controller,
          showPreview: false,
        ),
      ));

      expect(find.byType(MathInputToolbar), findsOneWidget);
    });

    testWidgets('renders all display labels', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller),
      ));

      final expectedLabels = ['xⁿ', 'xₙ', '√', 'π', 'θ', 'α', 'β', '∞', 'Σ',
        '∫', 'a/b', '±', '×', '→', '≥', '≤', '≠'];

      for (final label in expectedLabels) {
        expect(find.text(label), findsOneWidget);
      }
    });

    // #2454: once the answer is graded the toolbar must not edit it.
    testWidgets('disabled toolbar does not insert symbols', (tester) async {
      final controller = TextEditingController(text: 'x');
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller, enabled: false),
      ));

      await tester.tap(find.text('xⁿ'));
      await tester.pumpAndSettle();

      expect(controller.text, 'x');
    });

    testWidgets('disabled toolbar renders inert symbol buttons', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        MathInputToolbar(controller: controller, enabled: false),
      ));

      final inkWells = tester.widgetList<InkWell>(find.byType(InkWell));
      expect(inkWells, isNotEmpty);
      expect(inkWells.every((w) => w.onTap == null), isTrue);
    });

    testWidgets('every symbol button renders its symbol in the preview', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(
        Column(
          children: [
            MathInputToolbar(controller: controller),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) =>
                  MathExpressionWidget(expression: value.text),
            ),
          ],
        ),
      ));

      const expectedSymbols = <String, String>{
        '√': '\u221A',
        'π': '\u03C0',
        'θ': '\u03B8',
        'α': '\u03B1',
        'β': '\u03B2',
        '∞': '\u221E',
        'Σ': '\u03A3',
        '∫': '\u222B',
        'a/b': '/',
        '±': '\u00B1',
        '×': '\u00D7',
        '→': '\u2192',
        '≥': '\u2265',
        '≤': '\u2264',
        '≠': '\u2260',
      };

      for (final entry in expectedSymbols.entries) {
        controller.clear();
        await tester.pump();
        await tester.ensureVisible(find.text(entry.key));
        await tester.tap(find.text(entry.key));
        await tester.pumpAndSettle();

        final richText = tester.widget<RichText>(
          find.descendant(
            of: find.byType(MathExpressionWidget),
            matching: find.byType(RichText),
          ),
        );
        final spans = (richText.text as TextSpan).children ?? const <InlineSpan>[];
        final rendered = spans.whereType<TextSpan>().map((s) => s.text ?? '').join();
        expect(
          rendered,
          contains(entry.value),
          reason: 'button "${entry.key}" inserted "${controller.text}"',
        );
      }
    });
  });
}
