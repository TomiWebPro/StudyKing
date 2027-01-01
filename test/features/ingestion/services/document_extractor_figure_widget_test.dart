import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/extraction/pdf_extractor.dart';
import 'package:studyking/features/ingestion/services/document_extractor.dart';

/// Widget-level proof for #1635: a figure built from FlateDecode samples
/// must carry bytes that the real image codec can decode (the renderer
/// feeds them straight to `Image.memory`), and its MIME type must match
/// the actual byte format.
void main() {
  testWidgets(
    'FlateDecode figure bytes decode with Image.memory (#1635)',
    (tester) async {
      // 2x2 RGB, 8 bits/component decoded samples: red, green / blue, white.
      final pixels = Uint8List.fromList([
        255, 0, 0, 0, 255, 0, //
        0, 0, 255, 255, 255, 255,
      ]);
      final figures = DocumentExtractor.figuresFromPdfImages([
        PdfPageImage(
          pageNumber: 1,
          bytes: pixels,
          width: 2,
          height: 2,
          bitsPerComponent: 8,
          colorSpace: 'DeviceRGB',
          filter: 'FlateDecode',
          name: 'chart',
        ),
      ]);
      expect(figures, hasLength(1));
      final figure = figures.single;
      expect(figure.mimeType, 'image/png');

      // Definitive decode proof through the engine image codec.
      await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(figure.bytes);
        final frame = await codec.getNextFrame();
        expect(frame.image.width, 2);
        expect(frame.image.height, 2);
        frame.image.dispose();
        codec.dispose();
      });

      // And the widget itself renders without surfacing a decode error.
      await tester.pumpWidget(
        MaterialApp(home: Image.memory(figure.bytes)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(Image), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
