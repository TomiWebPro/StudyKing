import '../data/models/drawing_models.dart';

/// Owns the stroke list and the bounded undo/redo history shared by the
/// canvas and graph drawing widgets.
///
/// Both widgets render and edit strokes differently, but the history
/// mechanism (snapshots, trimming, undo/redo/clear semantics) is identical and
/// lives here once so future fixes cannot diverge between the two.
class DrawingHistoryController {
  DrawingHistoryController({this.historyLimit = defaultHistoryLimit});

  /// Maximum number of undo/redo history snapshots retained in memory.
  static const int defaultHistoryLimit = 50;

  /// Maximum number of snapshots each of the undo and redo stacks keeps.
  final int historyLimit;

  /// The live strokes, mutated by the owning widget while drawing.
  final List<Stroke> strokes = <Stroke>[];

  final List<List<Stroke>> _undoStack = <List<Stroke>>[];
  final List<List<Stroke>> _redoStack = <List<Stroke>>[];

  int get undoStackDepth => _undoStack.length;
  int get redoStackDepth => _redoStack.length;

  List<Stroke> _snapshotStrokes() {
    return strokes
        .map((s) => Stroke(
              points: s.points
                  .map((p) => DrawingPoint(point: p.point, pressure: p.pressure))
                  .toList(),
              color: s.color,
              strokeWidth: s.strokeWidth,
              tool: s.tool,
            ))
        .toList();
  }

  void _trim(List<List<Stroke>> stack) {
    while (stack.length > historyLimit) {
      stack.removeAt(0);
    }
  }

  /// Records the current strokes so [undo] can restore them, dropping any
  /// pending redo history.
  void pushUndoSnapshot() {
    _undoStack.add(_snapshotStrokes());
    _trim(_undoStack);
    _redoStack.clear();
  }

  /// Restores the previous strokes. Returns whether the strokes changed.
  bool undo() {
    if (strokes.isEmpty && _undoStack.isEmpty) return false;
    _redoStack.add(_snapshotStrokes());
    _trim(_redoStack);
    if (_undoStack.isNotEmpty) {
      final restored = _undoStack.removeLast();
      strokes
        ..clear()
        ..addAll(restored);
    } else {
      strokes.removeLast();
    }
    return true;
  }

  /// Re-applies the strokes removed by [undo]. Returns whether the strokes
  /// changed.
  bool redo() {
    if (_redoStack.isEmpty) return false;
    _undoStack.add(_snapshotStrokes());
    _trim(_undoStack);
    final restored = _redoStack.removeLast();
    strokes
      ..clear()
      ..addAll(restored);
    return true;
  }

  /// Records the current strokes and empties the canvas.
  void clear() {
    pushUndoSnapshot();
    strokes.clear();
  }

  /// Drops snapshots over the limit from both stacks (called after captures).
  void trimStacks() {
    _trim(_undoStack);
    _trim(_redoStack);
  }
}
