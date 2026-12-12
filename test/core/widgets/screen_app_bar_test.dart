import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';

void main() {
  testWidgets(
    'large titles scale with their toolbar and preserve the action gutter',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(375, 800),
              textScaler: TextScaler.linear(2),
            ),
            child: Builder(
              builder: (context) => Scaffold(
                appBar: ScreenAppBar(
                  toolbarHeight: ScreenAppBar.heightFor(context),
                  title: const Text('Study'),
                  actions: [
                    IconButton(onPressed: () {}, icon: const Icon(Icons.help)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        tester.getSize(find.byType(AppBar)).height,
        greaterThan(kToolbarHeight),
      );
      expect(
        MediaQuery.textScalerOf(tester.element(find.text('Study'))).scale(16),
        32,
      );
      expect(tester.getTopLeft(find.text('Study')).dx, 12);
      expect(tester.getTopRight(find.byType(IconButton)).dx, 788);
    },
  );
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
