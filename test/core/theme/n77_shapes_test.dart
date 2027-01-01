import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/n77_shapes.dart';

void main() {
  const box = Rect.fromLTWH(0, 0, 100, 40);

  group('cut corners', () {
    test('lie at 45 degrees and only where they are asked for', () {
      final path = const N77Cuts.across(10).path(box);
      expect(path.contains(const Offset(4, 4)), isFalse);
      expect(path.contains(const Offset(6, 6)), isTrue);
      expect(path.contains(const Offset(96, 36)), isFalse);
      expect(path.contains(const Offset(98, 2)), isTrue);
      expect(path.contains(const Offset(2, 38)), isTrue);
    });

    test('are on the other side where text runs to the left', () {
      final path = const N77Cuts.end(12).path(box, rtl: true);
      expect(path.contains(const Offset(3, 37)), isFalse);
      expect(path.contains(const Offset(97, 37)), isTrue);
    });

    test('never meet in a small box', () {
      const small = Rect.fromLTWH(0, 0, 10, 6);
      final path = const N77Cuts.across(16).path(small);
      expect(path.getBounds(), small);
      expect(path.contains(small.center), isTrue);
    });

    test('an inner line stays parallel to the outer one', () {
      const cuts = N77Cuts.end(12);
      final inner = cuts.inset(2);
      expect(inner.topLeft, 0, reason: 'a square corner stays square');
      // The distance between the two slanted lines is that of the others.
      final outerEdge = 100 + 40 - cuts.bottomRight;
      final innerEdge = 98 + 38 - inner.bottomRight;
      expect((outerEdge - innerEdge) / 1.41421356, closeTo(2, 1e-6));
    });
  });

  group('borders', () {
    test('of one kind turn into each other', () {
      const a = N77CutBorder(cuts: N77Cuts.end(4));
      const b = N77CutBorder(cuts: N77Cuts.end(12));
      final half = ShapeBorder.lerp(a, b, 0.5)! as N77CutBorder;
      expect(half.cuts, const N77Cuts.end(8));
    });

    test('are equal when they look the same', () {
      const side = BorderSide(color: Color(0xFF00E5F5));
      expect(
        const N77CutBorder(side: side),
        const N77CutBorder(side: side, cuts: N77Cuts.across(10)),
      );
      expect(
        const N77InputBorder(borderSide: side),
        isNot(const N77InputBorder(borderSide: side, cut: 4)),
      );
      expect(
        const N77FrameBorder(light: Colors.cyan),
        isNot(const N77CutBorder()),
      );
    });

    test('a field keeps its cut when the theme changes its line', () {
      final border = const N77InputBorder(
        cut: 6,
      ).copyWith(borderSide: const BorderSide(width: 2));
      expect(border.cut, 6);
      expect(border.borderSide.width, 2);
      expect(border.getOuterPath(box).contains(const Offset(99, 39)), isFalse);
    });
  });
}
