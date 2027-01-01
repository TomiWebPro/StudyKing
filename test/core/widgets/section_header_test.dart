import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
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
                title: 'Modo de uso libre',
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
    final title = find.text('Modo de uso libre');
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

  testWidgets('trailing action keeps its 48dp target on the title line', (
    tester,
  ) async {
    var taps = 0;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SectionHeader(
            icon: Icons.list,
            title: 'Section',
            trailing: TextButton(
              onPressed: () => taps++,
              child: const Text('View all'),
            ),
          ),
        ),
      ),
    );

    final title = tester.getRect(find.text('Section'));
    final button = tester.getRect(find.byType(TextButton));
    final label = tester.getRect(find.text('View all'));

    // The action keeps a full Material tap target...
    expect(button.height, greaterThanOrEqualTo(kMinInteractiveDimension));
    expect(button.width, greaterThanOrEqualTo(kMinInteractiveDimension));
    // ...the header row is exactly as tall as that target...
    final row = find.descendant(
      of: find.byType(SectionHeader),
      matching: find.byType(Row),
    );
    expect(tester.getSize(row.first).height, kMinInteractiveDimension);
    // ...and the title's first line is centred against it, so the trailing
    // label sits on the same visual line instead of ~10dp below.
    expect(label.center.dy, closeTo(title.top + title.height / 2, 1));
    // The whole target is inside the header, so its bottom edge is tappable.
    await tester.tapAt(Offset(button.center.dx, button.bottom - 1));
    expect(taps, 1);
  });

  testWidgets("action moves below a title it would squeeze (#4292 #4282)", (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 343,
                child: SectionHeader(
                  icon: Icons.list,
                  title: "Próximas lecciones",
                  trailing: TextButton(
                    onPressed: () => taps++,
                    child: const Text("Ver todo"),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    final title = tester.getRect(find.text("Próximas lecciones"));
    final button = tester.getRect(find.byType(TextButton));
    expect(button.top, greaterThanOrEqualTo(title.bottom));
    expect(button.right, 343);
    await tester.tap(find.byType(TextButton));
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
