import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/section_header.dart';

void main() {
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
}
