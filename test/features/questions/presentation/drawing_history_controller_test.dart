import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/questions/data/models/drawing_models.dart';
import 'package:studyking/features/questions/presentation/drawing_history_controller.dart';

Stroke _stroke(Offset point) => Stroke(points: [DrawingPoint(point: point)]);

void main() {
  group('DrawingHistoryController', () {
    test('undo stack never exceeds the history limit (#1211)', () {
      final history = DrawingHistoryController();

      for (var i = 0; i < DrawingHistoryController.defaultHistoryLimit + 10; i++) {
        history.strokes.add(_stroke(Offset(i.toDouble(), 0)));
        history.pushUndoSnapshot();
      }

      expect(history.undoStackDepth, DrawingHistoryController.defaultHistoryLimit);

      // The redo stack is bounded by the same limit.
      for (var i = 0; i < DrawingHistoryController.defaultHistoryLimit + 10; i++) {
        history.undo();
      }
      expect(history.redoStackDepth, DrawingHistoryController.defaultHistoryLimit);
    });

    test('a custom history limit bounds both stacks', () {
      final history = DrawingHistoryController(historyLimit: 3);
      for (var i = 0; i < 5; i++) {
        history.strokes.add(_stroke(Offset(i.toDouble(), 0)));
        history.pushUndoSnapshot();
      }
      expect(history.undoStackDepth, 3);
    });

    test('snapshots are deep copies, not views of the live strokes', () {
      final history = DrawingHistoryController();
      final stroke = _stroke(const Offset(1, 1));
      history.strokes.add(stroke);
      history.pushUndoSnapshot();

      // Mutating the live stroke must not rewrite the recorded snapshot.
      history.strokes.last.points.add(DrawingPoint(point: const Offset(9, 9)));
      history.strokes.clear();

      expect(history.undo(), isTrue);
      expect(history.strokes, hasLength(1));
      expect(history.strokes.single.points, hasLength(1));
    });

    test('undo restores the previous strokes and redo re-applies them', () {
      final history = DrawingHistoryController();
      history.strokes.add(_stroke(const Offset(1, 1)));
      history.pushUndoSnapshot();
      history.strokes.add(_stroke(const Offset(2, 2)));

      expect(history.undo(), isTrue);
      expect(history.strokes, hasLength(1));
      expect(history.redoStackDepth, 1);

      expect(history.redo(), isTrue);
      expect(history.strokes, hasLength(2));
    });

    test('undo with an empty stack removes the last stroke', () {
      final history = DrawingHistoryController();
      history.strokes.add(_stroke(const Offset(1, 1)));

      expect(history.undo(), isTrue);
      expect(history.strokes, isEmpty);
    });

    test('undo and redo are no-ops on empty history', () {
      final history = DrawingHistoryController();
      expect(history.undo(), isFalse);
      expect(history.redo(), isFalse);
    });

    test('clear records the strokes for undo and empties the canvas', () {
      final history = DrawingHistoryController();
      history.strokes.add(_stroke(const Offset(1, 1)));

      history.clear();
      expect(history.strokes, isEmpty);

      expect(history.undo(), isTrue);
      expect(history.strokes, hasLength(1));
    });

    test('trimStacks drops snapshots over the limit', () {
      final history = DrawingHistoryController(historyLimit: 2);
      for (var i = 0; i < 4; i++) {
        history.strokes.add(_stroke(Offset(i.toDouble(), 0)));
        history.pushUndoSnapshot();
      }
      history.trimStacks();
      expect(history.undoStackDepth, 2);
    });
  });
}
