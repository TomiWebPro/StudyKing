import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_dial.dart';
import 'package:studyking/core/widgets/r99/r99_marks.dart';
import 'package:studyking/core/widgets/r99/r99_scene.dart';

void main() {
  group('DialTime', () {
    test('shows a quarter past nine in the evening', () {
      final time = DialTime.of(DateTime(2026, 12, 22, 21, 15));
      expect(time.hour * 12, closeTo(9.25, 1e-9));
      expect(time.minute % 1, closeTo(0.25, 1e-9));
    });

    test('both hands meet at twelve at noon and at midnight', () {
      for (final hour in [0, 12]) {
        final time = DialTime.of(DateTime(2026, 12, 22, hour));
        expect(time.hour, 0);
        expect(time.minute % 1, 0);
      }
    });
  });

  group('romanYear', () {
    test('writes the years that appear in the interface', () {
      expect(romanYear(1999), 'MCMXCIX');
      expect(romanYear(2026), 'MMXXVI');
      expect(romanYear(2044), 'MMXLIV');
    });
  });

  group('R99SceneGeometry', () {
    test('keeps the whole dial inside every cover shape', () {
      for (final size in const [
        Size(320, 560),
        Size(375, 620),
        Size(620, 640),
        Size(1088, 420),
        Size(160, 112),
      ]) {
        final geometry = R99SceneGeometry(size);
        final dial = Rect.fromCircle(
          center: geometry.dialCenter,
          radius: geometry.dialRadius * 1.14,
        );
        final frame = Offset.zero & size;
        expect(frame.contains(dial.topLeft), isTrue, reason: '$size');
        expect(frame.contains(dial.bottomRight), isTrue, reason: '$size');
      }
    });
  });
}
