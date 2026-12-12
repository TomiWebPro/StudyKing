import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/row_leading.dart';

void main() {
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
