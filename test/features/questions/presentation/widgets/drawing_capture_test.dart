import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/questions/presentation/widgets/drawing_capture.dart';

void main() {
  group('captureDrawingPng', () {
    testWidgets('returns null when the paint boundary is not mounted',
        (tester) async {
      final paintKey = GlobalKey();

      final result = await captureDrawingPng(paintKey);

      expect(
        result,
        isNull,
        reason: 'a null repaint boundary must not produce an empty payload',
      );
    });

    testWidgets('returns null when the key is attached to a non-boundary',
        (tester) async {
      final paintKey = GlobalKey();
      await tester.pumpWidget(MaterialApp(home: SizedBox(key: paintKey)));

      final result = await captureDrawingPng(paintKey);

      expect(result, isNull);
    });

    testWidgets('captures PNG bytes from a mounted RepaintBoundary',
        (tester) async {
      final paintKey = GlobalKey();
      await tester.pumpWidget(MaterialApp(
        home: RepaintBoundary(
          key: paintKey,
          child: const ColoredBox(
            color: Colors.red,
            child: SizedBox(width: 20, height: 20),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      Uint8List? bytes;
      // toImage rasterizes on the real event loop, outside the fake clock.
      await tester.runAsync(() async {
        bytes = await captureDrawingPng(paintKey);
      });

      expect(bytes, isNotNull);
      expect(bytes!.length, greaterThan(0));
      expect(
        bytes!.sublist(0, 8),
        [137, 80, 78, 71, 13, 10, 26, 10],
        reason: 'the capture must be a real PNG payload',
      );
    });
  });
}
