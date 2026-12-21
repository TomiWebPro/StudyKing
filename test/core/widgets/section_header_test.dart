import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/section_header.dart';

void main() {
  for (final (width, spacing) in [
    (375.0, null),
    (1200.0, null),
    (375.0, 4.0),
  ]) {
    testWidgets('reserves ${spacing ?? 8} dp below the row at $width dp', (
      tester,
    ) async {
      const contentKey = Key('section-content');
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                if (spacing == null)
                  const SectionHeader(icon: Icons.list, title: 'Section')
                else
                  SectionHeader(
                    icon: Icons.list,
                    title: 'Section',
                    spacing: spacing,
                  ),
                const SizedBox(key: contentKey, height: 24),
              ],
            ),
          ),
        ),
      );

      final row = find.descendant(
        of: find.byType(SectionHeader),
        matching: find.byType(Row),
      );
      final gap =
          tester.getTopLeft(find.byKey(contentKey)).dy -
          tester.getBottomLeft(row).dy;
      expect(gap, spacing ?? 8);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('title wraps beside a tappable action at large scale', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: SizedBox(
              width: 300,
              child: SectionHeader(
                icon: Icons.list,
                title: 'Modos de práctica',
                trailing: IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: () => taps++,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byIcon(Icons.list)), const Size.square(30));
    final title = find.text('Modos de práctica');
    final style = tester.widget<Text>(title).style!;
    final lineHeight = style.fontSize! * 2 * style.height!;
    expect(tester.getSize(title).height, greaterThan(lineHeight));
    final firstCenter = tester.getTopLeft(title).dy + lineHeight / 2;
    expect(
      tester.getCenter(find.byIcon(Icons.list)).dy,
      closeTo(firstCenter, 2),
    );
    expect(
      tester.getCenter(find.byIcon(Icons.add)).dy,
      closeTo(firstCenter, 2),
    );
    await tester.tap(find.byIcon(Icons.add));
    expect(taps, 1);
  });

  group('heading semantics', () {
    Future<int> headingLevelOf(
      WidgetTester tester,
      Widget header,
      String title,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: header)));
      int? level;
      void visit(SemanticsNode node) {
        final data = node.getSemanticsData();
        if (data.headingLevel > 0 && data.label == title) {
          level = data.headingLevel;
        }
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(
        tester
            .binding
            .renderViews
            .first
            .owner!
            .semanticsOwner!
            .rootSemanticsNode!,
      );
      handle.dispose();
      return level ?? 0;
    }

    testWidgets('defaults to a level-2 section heading', (tester) async {
      expect(
        await headingLevelOf(
          tester,
          const SectionHeader(icon: Icons.list, title: 'Section'),
          'Section',
        ),
        2,
      );
    });

    testWidgets('honours an explicit nested heading level', (tester) async {
      expect(
        await headingLevelOf(
          tester,
          const SectionHeader(
            icon: Icons.list,
            title: 'Nested',
            headingLevel: 3,
          ),
          'Nested',
        ),
        3,
      );
    });
  });
}
