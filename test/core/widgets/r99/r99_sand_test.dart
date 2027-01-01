import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/countdown.dart';
import 'package:studyking/core/widgets/r99/r99_sand.dart';

/// Holds one film of a glass in which every level is the same dot.
class _Glass extends CachingAssetBundle {
  final List<String> asked = [];

  static final Uint8List _dot = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWj'
    'R9awAAAABJRU5ErkJggg==',
  );

  @override
  Future<ByteData> load(String key) async {
    asked.add(key);
    const levels = 5;
    final head = ByteData(6 + 4 * levels)
      ..setUint32(0, 0x46393952, Endian.little)
      ..setUint16(4, levels, Endian.little);
    final film = BytesBuilder();
    for (var i = 0; i < levels; i++) {
      head.setUint32(6 + 4 * i, _dot.length, Endian.little);
    }
    film.add(head.buffer.asUint8List());
    for (var i = 0; i < levels; i++) {
      film.add(_dot);
    }
    return ByteData.sublistView(film.toBytes());
  }
}

Future<void> _pump(
  WidgetTester tester,
  _Glass glass,
  Countdown time, {
  bool stands = true,
}) => tester.pumpWidget(
  DefaultAssetBundle(
    bundle: glass,
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          width: 960,
          height: 540,
          child: R99Sand(
            time: time,
            stands: stands,
            brightness: Brightness.dark,
          ),
        ),
      ),
    ),
  ),
);

/// Gives the decoder time, and then the glass.
Future<void> _wait(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 500));
  }
}

void main() {
  const whole = Duration(minutes: 25);
  final sand = find.byType(R99Sand);

  testWidgets('sand falls as long as the clock runs', (tester) async {
    final time = Countdown();
    addTearDown(time.dispose);
    final glass = _Glass();
    await _pump(tester, glass, time);
    await tester.pumpAndSettle();
    expect(glass.asked, isEmpty, reason: 'without a session nothing is needed');
    expect(sand, isNot(paints..circle()));

    time.run(whole, whole: whole);
    await _wait(tester);
    expect(glass.asked, ['assets/r99/morph/glass_night.r99']);
    expect(sand, paints..circle());
    expect(tester.hasRunningAnimations, isTrue);

    // In a pause it rests at once, and the glass stays as full as it is.
    const left = Duration(minutes: 12);
    time.run(left, whole: whole, resting: true);
    await tester.pumpAndSettle();
    expect(sand, isNot(paints..circle()));

    time.run(left, whole: whole);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(sand, paints..circle());

    time.stop();
    await tester.pumpAndSettle();
    expect(sand, isNot(paints..circle()));
  });

  testWidgets('sand waits until the hourglass stands there', (tester) async {
    final time = Countdown()..run(whole, whole: whole);
    addTearDown(time.dispose);
    final glass = _Glass();
    await _pump(tester, glass, time, stands: false);
    await _wait(tester);
    expect(sand, isNot(paints..circle()));

    await _pump(tester, glass, time);
    await _wait(tester);
    expect(sand, paints..circle());

    await _pump(tester, glass, time, stands: false);
    await tester.pumpAndSettle();
    expect(sand, isNot(paints..circle()));
  });
}
