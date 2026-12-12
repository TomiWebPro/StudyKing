import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/status_badge.dart';

void main() {
  testWidgets('a long badge wraps and announces one label', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 95,
            child: StatusBadge(
              icon: Icons.flag,
              label: 'Pendiente de revisión',
            ),
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Pendiente de revisión'), findsOneWidget);
    expect(tester.getSize(find.byIcon(Icons.flag)), const Size.square(12));
    expect(tester.getSize(find.byType(StatusBadge)).height, greaterThan(24));
  });
}
