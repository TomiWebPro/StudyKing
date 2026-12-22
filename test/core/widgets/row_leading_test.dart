import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/row_leading.dart';

void main() {
  testWidgets('the drill-in arrow points outward in both directions', (
    tester,
  ) async {
    for (final dir in TextDirection.values) {
      await tester.pumpWidget(
        Directionality(textDirection: dir, child: const DirectionalChevron()),
      );
      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(
        icon.icon,
        dir == TextDirection.ltr ? Icons.chevron_right : Icons.chevron_left,
      );
      expect(icon.textDirection, TextDirection.ltr);
    }
  });
  testWidgets('nav chevron is painted only for interactive rows', (
    tester,
  ) async {
    for (final enabled in [true, false]) {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: RowLeading.navChevron(enabled: enabled),
        ),
      );
      expect(
        find.byType(DirectionalChevron),
        enabled ? findsOneWidget : findsNothing,
      );
      expect(
        find.byIcon(Icons.chevron_right),
        enabled ? findsOneWidget : findsNothing,
      );
    }
  });
  testWidgets('only the tile grows on wide screens', (tester) async {
    for (final width in [375.0, 1200.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(size: Size(width, 800)),
              child: Builder(
                builder: (context) => Row(
                  children: [
                    RowLeading.icon(Icons.book),
                    RowLeading.avatar(child: const Icon(Icons.person)),
                    RowLeading.tile(context, Icons.school, Colors.blue),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byIcon(Icons.book)), const Size.square(24));
      expect(tester.getSize(find.byType(CircleAvatar)), const Size.square(40));
      expect(
        tester.getSize(
          find
              .ancestor(
                of: find.byIcon(Icons.school),
                matching: find.byType(Container),
              )
              .first,
        ),
        Size.square(width == 375 ? 48 : 56),
      );
    }
  });
}
