import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_morph.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';

Widget _figure(R99Plate plate, {bool still = false}) => MaterialApp(
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: R99Morph(plate: plate, brightness: Brightness.dark),
    ),
  ),
);

/// Lets pictures decode, which needs real time.
Future<void> _decode(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump();
  }
}

List<String> _plates(WidgetTester tester) => [
  for (final image in tester.widgetList<Image>(find.byType(Image)))
    (image.image as AssetImage).assetName,
];

final Finder _film = find.descendant(
  of: find.byType(R99Morph),
  matching: find.byType(CustomPaint),
);

String _asset(R99Plate plate) => plate.asset(Brightness.dark);

void main() {
  setUp(() => imageCache.clear());

  testWidgets('one object turns into the next and only that one stays', (
    tester,
  ) async {
    await tester.pumpWidget(_figure(R99Plate.home));
    await _decode(tester);
    await tester.pumpAndSettle();
    expect(_plates(tester), [_asset(R99Plate.home)]);

    await tester.pumpWidget(_figure(R99Plate.subjects));
    await _decode(tester);
    await tester.pump(R99Morph.change * 0.4);
    expect(_film, findsOneWidget);
    expect(_plates(tester), [_asset(R99Plate.home), _asset(R99Plate.subjects)]);

    await tester.pumpAndSettle();
    expect(_film, findsNothing);
    expect(_plates(tester), [_asset(R99Plate.subjects)]);
  });

  testWidgets('a change of mind runs the film backwards', (tester) async {
    await tester.pumpWidget(_figure(R99Plate.home));
    await _decode(tester);
    await tester.pumpWidget(_figure(R99Plate.subjects));
    await _decode(tester);
    await tester.pump(R99Morph.change * 0.3);
    expect(_film, findsOneWidget);

    await tester.pumpWidget(_figure(R99Plate.home));
    await tester.pumpAndSettle();
    expect(_plates(tester), [_asset(R99Plate.home)]);
  });

  testWidgets('a third tab waits for the second and is not lost', (
    tester,
  ) async {
    await tester.pumpWidget(_figure(R99Plate.home));
    await _decode(tester);
    await tester.pumpWidget(_figure(R99Plate.subjects));
    await _decode(tester);
    await tester.pump(R99Morph.change * 0.6);
    await tester.pumpWidget(_figure(R99Plate.focus));
    await tester.pumpAndSettle();
    await _decode(tester);
    await tester.pumpAndSettle();
    expect(_plates(tester), [_asset(R99Plate.focus)]);
  });

  testWidgets('without animations the object is simply there', (tester) async {
    await tester.pumpWidget(_figure(R99Plate.home, still: true));
    await tester.pumpWidget(_figure(R99Plate.mentor, still: true));
    await tester.pump();
    expect(_film, findsNothing);
    expect(_plates(tester), [_asset(R99Plate.mentor)]);
  });
}
