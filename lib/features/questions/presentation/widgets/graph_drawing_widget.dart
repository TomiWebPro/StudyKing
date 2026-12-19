import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/features/questions/data/models/drawing_models.dart';
import 'package:studyking/features/questions/presentation/painters/drawing_painter.dart';
import 'package:studyking/features/questions/presentation/painters/grid_painter.dart';
import 'drawing_capture.dart';

class GraphDrawingWidget extends StatefulWidget {
  final String? instruction;
  final ValueChanged<Uint8List> onDrawingComplete;
  final bool largeTouchTargets;

  /// Test seam: replaces the repaint-boundary capture so widget tests can
  /// force a failed capture without driving the rasterizer.
  @visibleForTesting
  final Future<Uint8List?> Function()? captureOverride;

  const GraphDrawingWidget({
    super.key,
    this.instruction,
    required this.onDrawingComplete,
    this.largeTouchTargets = false,
    this.captureOverride,
  });

  @override
  State<GraphDrawingWidget> createState() => _GraphDrawingWidgetState();
}

class _GraphDrawingWidgetState extends State<GraphDrawingWidget> {
  static final Logger _logger = const Logger('GraphDrawingWidget');
  final GlobalKey _paintKey = GlobalKey();
  final List<Stroke> _strokes = <Stroke>[];
  final List<List<Stroke>> _undoStack = <List<Stroke>>[];
  final List<List<Stroke>> _redoStack = <List<Stroke>>[];
  bool _isDrawing = false;
  bool _isSaving = false;
  bool? _saveSucceeded;

  DrawingTool _currentTool = DrawingTool.freehand;
  Color _currentColor = Colors.black;
  double _currentStrokeWidth = 2.0;

  static const List<Color> _presetColors = [
    Colors.black,
    Colors.red,
    Colors.blue,
    Colors.green,
    Colors.orange,
    Colors.purple,
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isEmpty = _strokes.isEmpty;
    final totalPoints = _strokes.fold<int>(0, (sum, s) => sum + s.points.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.instruction != null)
          Semantics(
            header: true,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(widget.instruction!, style: const TextStyle(fontSize: 14)),
            ),
          ),
        _buildToolbar(l10n),
        Semantics(
          container: true,
          label: l10n.graphCanvas,
          hint: l10n.drawYourGraphHere,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: _handlePanStart,
            onPanUpdate: _handlePanUpdate,
            onPanEnd: _handlePanEnd,
            child: SizedBox(
              width: double.infinity,
              height: (MediaQuery.sizeOf(context).height * 0.4).clamp(200.0, 500.0),
              child: Stack(
                children: [
                  // Capture only the graph layers: the hint and the editor
                  // buttons are chrome and must stay out of the saved PNG.
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: RepaintBoundary(
                        key: _paintKey,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: ColoredBox(color: Theme.of(context).colorScheme.surface),
                            ),
                            Positioned.fill(child: RepaintBoundary(child: _buildGrid(context))),
                            Positioned.fill(
                              child: CustomPaint(
                                painter: DrawingPainter(strokes: _strokes),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (isEmpty && !_isDrawing)
                    Semantics(
                      label: l10n.canvasIsEmpty,
                      excludeSemantics: true,
                      child: Center(
                        child: Text(
                          l10n.drawYourGraphHere,
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 16),
                        ),
                      ),
                    ),
                  Positioned.directional(
                    textDirection: Directionality.of(context),
                    end: 8,
                    top: 8,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildIconButton(icon: Icons.undo, onTap: _handleUndo, label: l10n.undoLastStroke),
                        const SizedBox(width: 8),
                        _buildIconButton(icon: Icons.redo, onTap: _handleRedo, label: l10n.redoLastStroke),
                        const SizedBox(width: 8),
                        _buildIconButton(icon: Icons.delete_outline, onTap: _handleClear, label: l10n.clearAllDrawings),
                      ],
                    ),
                  ),
                  // The border is an overlay so its width changes never shift
                  // the capture boundary the strokes are stored against.
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: _isDrawing
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).colorScheme.outline,
                            width: _isDrawing ? 2 : 1,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _strokes.isEmpty ? l10n.canvasIsEmpty : l10n.strokesCountPoints(_strokes.length, totalPoints),
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: ElevatedButton(
                onPressed: (isEmpty || _isSaving) ? null : _handleSave,
                child: _isSaving
                    ? ResponsiveUtils.loaderInTouchTarget(size: 16)
                    : Text(l10n.saveDrawing),
              ),
            ),
            if (_saveSucceeded != null) ...[
              const SizedBox(width: 8),
              Expanded(child: Text(_saveSucceeded! ? l10n.drawingSaved : l10n.failedToSaveDrawing, style: Theme.of(context).textTheme.bodySmall)),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildToolbar(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildToolButton(l10n.toolFreehand, DrawingTool.freehand, Icons.brush),
            const SizedBox(width: 4),
            _buildToolButton(l10n.toolLine, DrawingTool.line, Icons.show_chart),
            const SizedBox(width: 4),
            _buildToolButton(l10n.toolPlotPoint, DrawingTool.plotPoint, Icons.gps_fixed),
            const SizedBox(width: 4),
            _buildToolButton(l10n.toolEraser, DrawingTool.eraser, Icons.auto_fix_high),
            const SizedBox(width: 12),
            ..._presetColors.map((color) => Padding(
              padding: const EdgeInsetsDirectional.only(end: 4),
              child: _buildColorButton(color, l10n),
            )),
            const SizedBox(width: 8),
            _buildStrokeWidthButton(2.0, Icons.horizontal_rule, l10n.strokeWidthThin),
            const SizedBox(width: 4),
            _buildStrokeWidthButton(4.0, Icons.remove, l10n.strokeWidthMedium),
            const SizedBox(width: 4),
            _buildStrokeWidthButton(6.0, Icons.radio_button_unchecked, l10n.strokeWidthThick),
          ],
        ),
      ),
    );
  }

  Widget _buildToolButton(String label, DrawingTool tool, IconData icon) {
    final isSelected = _currentTool == tool;
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: isSelected ? Theme.of(context).colorScheme.primaryContainer : Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: () => setState(() => _currentTool = tool),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(icon, size: 20,
              color: isSelected ? Theme.of(context).colorScheme.onPrimaryContainer : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStrokeWidthButton(double width, IconData icon, String label) {
    final isSelected = _currentStrokeWidth == width;
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      child: SizedBox(
        width: ResponsiveUtils.minTouchTarget,
        height: ResponsiveUtils.minTouchTarget,
        child: InkWell(
          onTap: () => setState(() => _currentStrokeWidth = width),
          borderRadius: BorderRadius.circular(8),
          excludeFromSemantics: true,
          child: Center(
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isSelected ? colorScheme.primaryContainer : colorScheme.surface,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 20,
                color: isSelected ? colorScheme.onPrimaryContainer : colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildColorButton(Color color, AppLocalizations l10n) {
    final isSelected = _currentColor == color;
    return Semantics(
      button: true,
      selected: isSelected,
      label: _colorLabel(color, l10n),
      child: SizedBox(
        width: ResponsiveUtils.minTouchTarget,
        height: ResponsiveUtils.minTouchTarget,
        child: InkWell(
          onTap: () => setState(() => _currentColor = color),
          customBorder: const CircleBorder(),
          excludeFromSemantics: true,
          child: Center(
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _colorLabel(Color color, AppLocalizations l10n) {
    switch (color) {
      case Colors.black:
        return l10n.colorBlack;
      case Colors.red:
        return l10n.colorRed;
      case Colors.blue:
        return l10n.colorBlue;
      case Colors.green:
        return l10n.colorGreen;
      case Colors.orange:
        return l10n.colorOrange;
      case Colors.purple:
        return l10n.colorPurple;
      case Colors.brown:
        return l10n.colorBrown;
      case Colors.grey:
        return l10n.colorGrey;
      default:
        return color.toString();
    }
  }

  Widget _buildGrid(BuildContext context) {
    return Container(
      decoration: BoxDecoration(border: Border.all(color: Theme.of(context).colorScheme.outlineVariant)),
      child: CustomPaint(
        size: Size.infinite,
        painter: GridPainter(
          gridColor: Theme.of(context).colorScheme.outlineVariant,
          showAxes: true,
          axisColor: Theme.of(context).colorScheme.onSurface,
          pixelsPerUnit: 20,
          textDirection: Directionality.of(context),
        ),
      ),
    );
  }

  Widget _buildIconButton({required IconData icon, required VoidCallback onTap, String? label}) {
    final effectivePadding = widget.largeTouchTargets
        ? (ResponsiveUtils.minTouchTarget - 20) / 2
        : ResponsiveUtils.minTouchTarget * 0.3;
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        elevation: 2,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: EdgeInsets.all(effectivePadding),
            child: Icon(icon, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }

  void _handlePanStart(DragStartDetails details) {
    final box = _paintKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final point = box.globalToLocal(details.globalPosition);
    _saveToUndo();
    setState(() {
      _isDrawing = true;
      final isEraser = _currentTool == DrawingTool.eraser;
      _strokes.add(Stroke(
        points: <DrawingPoint>[DrawingPoint(point: point)],
        color: isEraser ? Colors.white : _currentColor,
        strokeWidth: isEraser ? 20.0 : _currentStrokeWidth,
        tool: _currentTool,
      ));
    });
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    if (!_isDrawing || _strokes.isEmpty) return;
    final box = _paintKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final point = box.globalToLocal(details.globalPosition);
    setState(() {
      final lastStroke = _strokes.last;
      if (lastStroke.tool == DrawingTool.freehand || lastStroke.tool == DrawingTool.plotPoint || lastStroke.tool == DrawingTool.eraser) {
        lastStroke.points.add(DrawingPoint(point: point));
      } else {
        lastStroke.points.last = DrawingPoint(point: point);
      }
    });
  }

  void _handlePanEnd(DragEndDetails details) {
    setState(() {
      _isDrawing = false;
      if (_strokes.isNotEmpty && _strokes.last.tool != DrawingTool.freehand && _strokes.last.tool != DrawingTool.plotPoint) {
        if (_strokes.last.points.length < 2) {
          _strokes.removeLast();
        }
      }
    });
  }

  void _saveToUndo() {
    _undoStack.add(List<Stroke>.from(_strokes.map((s) => Stroke(
      points: List<DrawingPoint>.from(s.points.map((p) => DrawingPoint(point: p.point, pressure: p.pressure))),
      color: s.color,
      strokeWidth: s.strokeWidth,
      tool: s.tool,
    ))));
    _redoStack.clear();
  }

  void _handleUndo() {
    if (_strokes.isEmpty && _undoStack.isEmpty) return;
    _redoStack.add(List<Stroke>.from(_strokes.map((s) => Stroke(
      points: List<DrawingPoint>.from(s.points.map((p) => DrawingPoint(point: p.point, pressure: p.pressure))),
      color: s.color,
      strokeWidth: s.strokeWidth,
      tool: s.tool,
    ))));
    if (_undoStack.isNotEmpty) {
      final restored = _undoStack.removeLast();
      setState(() {
        _strokes..clear()..addAll(restored);
      });
    } else {
      setState(() {
        _strokes.removeLast();
      });
    }
  }

  void _handleRedo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(List<Stroke>.from(_strokes.map((s) => Stroke(
      points: List<DrawingPoint>.from(s.points.map((p) => DrawingPoint(point: p.point, pressure: p.pressure))),
      color: s.color,
      strokeWidth: s.strokeWidth,
      tool: s.tool,
    ))));
    final restored = _redoStack.removeLast();
    setState(() {
      _strokes..clear()..addAll(restored);
    });
  }

  void _handleClear() {
    _saveToUndo();
    setState(() {
      _strokes.clear();
    });
  }

  Future<void> _handleSave() async {
    setState(() {
      _isSaving = true;
      _saveSucceeded = null;
    });
    try {
      final data = await _generateDrawingData();
      if (data == null || data.isEmpty) {
        _logger.w('Drawing capture failed; not reporting an empty drawing as saved');
        if (mounted) {
          setState(() {
            _saveSucceeded = false;
          });
        }
        return;
      }
      widget.onDrawingComplete(data);
      if (mounted) {
        setState(() {
          _saveSucceeded = true;
        });
      }
    } catch (e) {
      _logger.w('Failed to save drawing', e);
      if (mounted) {
        setState(() {
          _saveSucceeded = false;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  Future<Uint8List?> _generateDrawingData() {
    final override = widget.captureOverride;
    if (override != null) return override();
    return captureDrawingPng(_paintKey);
  }
}
