import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';

void main() {
  testWidgets('aligns the title and actions to a centered column', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: ScreenAppBar(
            maxWidth: 600,
            title: const Text('Ajustes'),
            actions: [
              IconButton(icon: const Icon(Icons.help), onPressed: () {}),
            ],
          ),
        ),
      ),
    );
    expect(tester.getTopLeft(find.text('Ajustes')).dx, 100);
    expect(tester.getTopRight(find.byType(IconButton)).dx, 700);
    expect(
      tester.getSize(find.byType(IconButton)).shortestSide,
      greaterThanOrEqualTo(48),
    );
  });
}
