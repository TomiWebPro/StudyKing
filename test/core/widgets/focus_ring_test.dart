import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/focus_ring.dart';

void main() {
  group('FocusRing (#3948)', () {
    FocusRingPainter? painterOf(WidgetTester tester) {
      final CustomPaint paint = tester.widget<CustomPaint>(
        find
            .descendant(
              of: find.byType(FocusRing),
              matching: find.byType(CustomPaint),
            )
            .first,
      );
      final CustomPainter? foreground = paint.foregroundPainter;
      return foreground is FocusRingPainter ? foreground : null;
    }

    Future<FocusNode> pumpRing(
      WidgetTester tester, {
      FocusRing Function(FocusNode node)? ring,
      FocusNode? node,
    }) async {
      final FocusNode focusNode = node ?? FocusNode();
      addTearDown(focusNode.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: Center(
              child:
                  ring?.call(focusNode) ??
                  FocusRing(
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      focusNode: focusNode,
                      onTap: () {},
                      child: const SizedBox(width: 120, height: 48),
                    ),
                  ),
            ),
          ),
        ),
      );
      return focusNode;
    }

    testWidgets('paints a ring only while a descendant holds focus', (
      WidgetTester tester,
    ) async {
      final focusNode = await pumpRing(tester);
      expect(painterOf(tester), isNull);

      final Size sizeBefore = tester.getSize(find.byType(FocusRing));
      focusNode.requestFocus();
      await tester.pumpAndSettle();

      final painter = painterOf(tester);
      expect(painter, isNotNull);
      expect(painter!.color, AppTheme.lightTheme().colorScheme.primary);
      expect(painter.width, 2);
      expect(painter.borderRadius, BorderRadius.circular(12));
      // The ring is a foreground painter: it must not move or resize layout.
      expect(tester.getSize(find.byType(FocusRing)), sizeBefore);

      focusNode.unfocus();
      await tester.pumpAndSettle();
      expect(painterOf(tester), isNull);
    });

    testWidgets('honors a custom color and width', (WidgetTester tester) async {
      final focusNode = await pumpRing(
        tester,
        ring: (node) => FocusRing(
          color: const Color(0xFFB00020),
          width: 3,
          child: InkWell(
            focusNode: node,
            onTap: () {},
            child: const SizedBox(width: 80, height: 40),
          ),
        ),
      );

      focusNode.requestFocus();
      await tester.pumpAndSettle();

      final painter = painterOf(tester);
      expect(painter, isNotNull);
      expect(painter!.color, const Color(0xFFB00020));
      expect(painter.width, 3);
    });

    testWidgets('adds no tab stop of its own', (WidgetTester tester) async {
      final FocusNode first = FocusNode();
      final FocusNode second = FocusNode();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: Column(
              children: [
                FocusRing(
                  child: InkWell(
                    focusNode: first,
                    onTap: () {},
                    child: const SizedBox(width: 100, height: 40),
                  ),
                ),
                InkWell(
                  focusNode: second,
                  onTap: () {},
                  child: const SizedBox(width: 100, height: 40),
                ),
              ],
            ),
          ),
        ),
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(first.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(second.hasFocus, isTrue);
      expect(first.hasFocus, isFalse);
    });
  });
}
