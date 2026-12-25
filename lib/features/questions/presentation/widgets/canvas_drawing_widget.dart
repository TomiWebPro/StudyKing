import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import '../../../../core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/features/questions/data/models/drawing_models.dart';
import 'package:studyking/features/questions/presentation/painters/drawing_painter.dart';
import 'package:studyking/features/questions/presentation/painters/grid_painter.dart';
import 'package:studyking/core/services/handwriting_recognition_service.dart';
import '../drawing_history_controller.dart';
import 'drawing_capture.dart';

class CanvasDrawingWidget extends StatefulWidget {
  final String? instruction;
  final ValueChanged<Uint8List> onDrawingComplete;

  /// Intermediate recognition updates (after every stroke). Consumers should
  /// update their answer preview, not treat this as a submission.
  final ValueChanged<String>? onTextRecognized;

  /// Explicit submission of the recognized text (the Submit button in a
  /// handwriting mode). Falls back to [onTextRecognized] when not provided.
  final ValueChanged<String>? onTextSubmitted;

  final CanvasInputMode? inputMode;
  final ValueChanged<CanvasInputMode>? onInputModeChanged;
  final String? initialDrawing;

  /// Locks every input (drawing, tools, save) once the question is graded,
  /// so the visible answer can never diverge from the graded one.
  final bool isSubmitted;
  final bool largeTouchTargets;
  final bool showTools;
  final bool showColorPicker;
  final bool showStrokeWidth;
  final bool showInputModeSelector;

  /// Test seam: replaces the repaint-boundary capture so widget tests can
  /// force a failed capture without driving the rasterizer.
  @visibleForTesting
  final Future<Uint8List?> Function()? captureOverride;

  const CanvasDrawingWidget({
    super.key,
    this.instruction,
    required this.onDrawingComplete,
    this.onTextRecognized,
    this.onTextSubmitted,
    this.inputMode,
    this.onInputModeChanged,
    this.initialDrawing,
    this.isSubmitted = false,
    this.largeTouchTargets = false,
    this.showTools = false,
    this.showColorPicker = false,
    this.showStrokeWidth = false,
    this.showInputModeSelector = false,
    this.captureOverride,
  });

  @override
  State<CanvasDrawingWidget> createState() => _CanvasDrawingWidgetState();
}

class _CanvasDrawingWidgetState extends State<CanvasDrawingWidget> {
  static final Logger _logger = const Logger('CanvasDrawingWidget');
  final GlobalKey _paintKey = GlobalKey();
  final DrawingHistoryController _history = DrawingHistoryController();
  final TextEditingController _textController = TextEditingController();
  final FocusNode _textFocusNode = FocusNode();
  List<Stroke> get _strokes => _history.strokes;
  bool _isDrawing = false;
  bool _isSaving = false;
  bool? _saveSucceeded;
  String _recognizedText = '';
  double _recognitionConfidence = 0.0;

  /// Raster answer restored from [CanvasDrawingWidget.initialDrawing] when it
  /// holds a base64 PNG rather than stroke JSON. Shown read-only because a
  /// raster cannot be turned back into editable strokes.
  Uint8List? _restoredImage;

  DrawingTool _currentTool = DrawingTool.freehand;
  Color _currentColor = Colors.black;
  bool _userPickedColor = false;
  double _currentStrokeWidth = 3.0;
  CanvasInputMode _currentInputMode = CanvasInputMode.draw;

  HandwritingRecognitionService? _recognitionService;

  static const List<Color> _presetColors = [
    Colors.red,
    Colors.blue,
    Colors.green,
    Colors.orange,
    Colors.purple,
    Colors.brown,
    Colors.grey,
  ];

  static const double _thinWidth = 2.0;
  static const double _mediumWidth = 4.0;
  static const double _thickWidth = 7.0;

  CanvasInputMode get _effectiveInputMode => widget.inputMode ?? _currentInputMode;

  @visibleForTesting
  int get undoStackDepth => _history.undoStackDepth;

  @override
  void initState() {
    super.initState();
    _loadInitialDrawing();
    _initRecognitionService();
  }

  void _initRecognitionService() {
    _recognitionService = HandwritingRecognitionService();
    _recognitionService!.recognizedText.listen((result) {
      if (mounted) {
        setState(() {
          _recognizedText = result.recognizedText;
          _recognitionConfidence = result.confidence;
        });
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The canvas paints colorScheme.surface, so the default ink must be the
    // matching onSurface colour: a fixed black stroke is invisible on the
    // dark-theme canvas (1.21:1 contrast).
    if (!_userPickedColor) {
      _currentColor = Theme.of(context).colorScheme.onSurface;
    }
  }

  @override
  void dispose() {
    _recognitionService?.dispose();
    _textController.dispose();
    _textFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isEmpty = _strokes.isEmpty;
    final typedAnswer = _effectiveInputMode == CanvasInputMode.draw ? '' : _textController.text.trim();
    final canSubmit = !widget.isSubmitted &&
        !_isSaving &&
        (!isEmpty || (typedAnswer.isNotEmpty && widget.onTextRecognized != null));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showInputModeSelector && !widget.isSubmitted)
          _buildInputModeSelector(l10n),
        if (widget.instruction != null)
          Semantics(
            header: true,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(widget.instruction!, style: const TextStyle(fontSize: 14)),
            ),
          ),
        if (!widget.isSubmitted &&
            (widget.showTools || widget.showColorPicker || widget.showStrokeWidth))
          _buildToolbar(l10n),
        Semantics(
          container: true,
          label: widget.instruction ?? l10n.drawingCanvas,
          hint: l10n.drawYourAnswer,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: widget.isSubmitted ? null : _handlePanStart,
            onPanUpdate: widget.isSubmitted ? null : _handlePanUpdate,
            onPanEnd: widget.isSubmitted ? null : _handlePanEnd,
            child: SizedBox(
              width: double.infinity,
              height: (MediaQuery.sizeOf(context).height * 0.4).clamp(200.0, 500.0),
              child: _restoredImage != null
                  ? Image.memory(
                      _restoredImage!,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      semanticLabel: l10n.drawingCanvas,
                    )
                  : Stack(
                children: [
                  // Only the painting layers are captured when the drawing is
                  // saved: the buttons, hints and recognition overlay above are
                  // editor chrome and must never end up in the PNG.
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: AppRadius.circularSm,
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
                  if (_effectiveInputMode != CanvasInputMode.draw && _recognizedText.isNotEmpty)
                    Positioned(
                      left: 8,
                      bottom: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.9),
                          borderRadius: AppRadius.circularXs,
                          border: Border.all(color: Theme.of(context).colorScheme.outline),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _effectiveInputMode == CanvasInputMode.handwriteMath
                                  ? 'LaTeX: $_recognizedText'
                                  : _recognizedText,
                              style: TextStyle(
                                fontSize: 14,
                                color: Theme.of(context).colorScheme.onSurface,
                                fontFamily: _effectiveInputMode == CanvasInputMode.handwriteMath ? 'monospace' : null,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Icon(
                                  _recognitionConfidence > 0.6
                                      ? Icons.check_circle
                                      : Icons.help_outline,
                                  size: 12,
                                  color: _recognitionConfidence > 0.6
                                      ? Colors.green
                                      : Colors.orange,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '${(_recognitionConfidence * 100).round()}% ${l10n.confidence}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (isEmpty && !_isDrawing)
                    Semantics(
                      label: l10n.canvasIsEmpty,
                      excludeSemantics: true,
                      child: Center(
                        child: Text(
                          _effectiveInputMode == CanvasInputMode.draw
                              ? l10n.drawHere
                              : l10n.writeHere,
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
                        _buildIconButton(icon: Icons.undo, onTap: widget.isSubmitted ? null : _handleUndo, label: l10n.undoLastStroke),
                        const SizedBox(width: 8),
                        _buildIconButton(icon: Icons.redo, onTap: widget.isSubmitted ? null : _handleRedo, label: l10n.redoLastStroke),
                        const SizedBox(width: 8),
                        _buildIconButton(icon: Icons.delete_outline, onTap: widget.isSubmitted ? null : _handleClear, label: l10n.clearAllDrawings),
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
                          borderRadius: AppRadius.circularSm,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_effectiveInputMode != CanvasInputMode.draw)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextField(
              key: const Key('canvas-typed-answer'),
              controller: _textController,
              focusNode: _textFocusNode,
              enabled: !_isSaving && !widget.isSubmitted,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) async {
                if (canSubmit) await _handleSave();
              },
              decoration: InputDecoration(
                hintText: l10n.typeYourAnswerHere,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
        // Not a live region: it changes with every stroke (#3863).
        Semantics(
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _strokes.isEmpty ? l10n.canvasIsEmpty : l10n.drawingWithStrokes(_strokes.length),
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: ElevatedButton(
                onPressed: canSubmit ? _handleSave : null,
                child: _isSaving
                    ? ResponsiveUtils.loaderInTouchTarget(size: 16)
                    : Text(_effectiveInputMode == CanvasInputMode.draw
                        ? l10n.saveDrawing
                        : l10n.submitText),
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

  Widget _buildInputModeSelector(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SegmentedButton<CanvasInputMode>(
        segments: [
          ButtonSegment<CanvasInputMode>(
            value: CanvasInputMode.draw,
            label: Text(l10n.drawModeLabel),
            icon: const Icon(Icons.brush, size: 16),
          ),
          ButtonSegment<CanvasInputMode>(
            value: CanvasInputMode.handwriteText,
            label: Text(l10n.textModeLabel),
            icon: const Icon(Icons.text_fields, size: 16),
          ),
          ButtonSegment<CanvasInputMode>(
            value: CanvasInputMode.handwriteMath,
            label: Text(l10n.math),
            icon: const Icon(Icons.functions, size: 16),
          ),
        ],
        selected: {_effectiveInputMode},
        onSelectionChanged: (selected) {
          if (selected.isNotEmpty) {
            final mode = selected.first;
            setState(() {
              _currentInputMode = mode;
              _recognizedText = '';
              _recognitionConfidence = 0.0;
            });
            widget.onInputModeChanged?.call(mode);
          }
        },
      ),
    );
  }

  Widget _buildToolbar(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.showTools)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildToolButton(l10n.toolFreehand, DrawingTool.freehand, Icons.brush),
                  const SizedBox(width: 4),
                  _buildToolButton(l10n.toolLine, DrawingTool.line, Icons.show_chart),
                  const SizedBox(width: 4),
                  _buildToolButton(l10n.toolRectangle, DrawingTool.rectangle, Icons.crop_square),
                  const SizedBox(width: 4),
                  _buildToolButton(l10n.toolCircle, DrawingTool.circle, Icons.circle_outlined),
                  const SizedBox(width: 4),
                  _buildToolButton(l10n.toolPlotPoint, DrawingTool.plotPoint, Icons.gps_fixed),
                  const SizedBox(width: 4),
                  _buildToolButton(l10n.toolEraser, DrawingTool.eraser, Icons.auto_fix_high),
                ],
              ),
            ),
          if (widget.showStrokeWidth) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildStrokeWidthButton(_thinWidth, Icons.horizontal_rule, l10n.strokeWidthThin),
                const SizedBox(width: 4),
                _buildStrokeWidthButton(_mediumWidth, Icons.remove, l10n.strokeWidthMedium),
                const SizedBox(width: 4),
                _buildStrokeWidthButton(_thickWidth, Icons.radio_button_unchecked, l10n.strokeWidthThick),
              ],
            ),
          ],
          if (widget.showColorPicker) ...[
            const SizedBox(height: 4),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: _swatchColors(Theme.of(context).colorScheme).map((color) => Padding(
                  padding: const EdgeInsetsDirectional.only(end: 4),
                  child: _buildColorButton(color, l10n),
                )).toList(),
              ),
            ),
          ],
        ],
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
        borderRadius: AppRadius.circularSm,
        child: InkWell(
          onTap: () => setState(() => _currentTool = tool),
          borderRadius: AppRadius.circularSm,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(icon, size: 20, color: isSelected ? Theme.of(context).colorScheme.onPrimaryContainer : Theme.of(context).colorScheme.onSurfaceVariant),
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
        child: Material(
          color: isSelected ? colorScheme.primaryContainer : colorScheme.surface,
          borderRadius: AppRadius.circularSm,
          child: InkWell(
            onTap: () => setState(() => _currentStrokeWidth = width),
            borderRadius: AppRadius.circularSm,
            child: Center(
              child: Icon(icon, size: 20,
                color: isSelected ? colorScheme.onPrimaryContainer : colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The default ink first, then every preset that stays visible on the
  /// canvas background (>= 3:1, the WCAG non-text minimum).
  List<Color> _swatchColors(ColorScheme scheme) {
    return [
      scheme.onSurface,
      ...ColorUtils.contrastingPalette(_presetColors, scheme.surface),
    ];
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
          onTap: () => setState(() {
            _userPickedColor = true;
            _currentColor = color;
          }),
          customBorder: const CircleBorder(),
          child: Center(
            child: Container(
              width: 28,
              height: 28,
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
    if (color == Theme.of(context).colorScheme.onSurface) {
      return l10n.colorDefaultInk;
    }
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
        painter: GridPainter(gridColor: Theme.of(context).colorScheme.outlineVariant, textDirection: Directionality.of(context)),
      ),
    );
  }

  Widget _buildIconButton({required IconData icon, required VoidCallback? onTap, String? label}) {
    final effectivePadding = widget.largeTouchTargets
        ? (ResponsiveUtils.minTouchTarget - 20) / 2
        : ResponsiveUtils.minTouchTarget * 0.3;
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: AppRadius.circularSm,
        elevation: 2,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.circularSm,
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
      } else if (lastStroke.points.length < 2) {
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
    final recognizedText = _triggerRecognition();
    if (recognizedText != null) {
      widget.onTextRecognized?.call(recognizedText);
    }
  }

  String? _triggerRecognition() {
    if (_effectiveInputMode == CanvasInputMode.draw) return null;
    if (_strokes.isEmpty) return null;

    final mode = _effectiveInputMode == CanvasInputMode.handwriteMath
        ? RecognitionMode.math
        : RecognitionMode.text;

    final result = _recognitionService?.recognizeStrokes(_strokes, mode);
    if (result == null || result.recognizedText.isEmpty) return null;
    if (mounted) {
      setState(() {
        _recognizedText = result.recognizedText;
        _recognitionConfidence = result.confidence;
      });
    }
    return result.recognizedText;
  }

  void _saveToUndo() => _history.pushUndoSnapshot();

  void _handleUndo() {
    if (_history.undo()) setState(() {});
  }

  void _handleRedo() {
    if (_history.redo()) setState(() {});
  }

  void _handleClear() {
    setState(() {
      _history.clear();
      _textController.clear();
    });
  }

  Future<void> _handleSave() async {
    if (widget.isSubmitted || _isSaving) return;
    final typedAnswer = _effectiveInputMode == CanvasInputMode.draw ? '' : _textController.text.trim();
    setState(() {
      _isSaving = true;
      _saveSucceeded = null;
    });
    try {
      if (typedAnswer.isNotEmpty && widget.onTextRecognized != null) {
        // Keyboard-only path: the answer was typed instead of drawn, so no
        // strokes or repaint capture are involved.
        widget.onTextRecognized!(typedAnswer);
      } else if (_effectiveInputMode == CanvasInputMode.draw) {
        if (!await _emitDrawingData()) return;
      } else {
        // #646: use the fresh recognition result exactly once instead of the
        // possibly-stale _recognizedText field.
        final recognizedText = _triggerRecognition();
        if (recognizedText != null) {
          (widget.onTextSubmitted ?? widget.onTextRecognized)
              ?.call(recognizedText);
        } else if (!await _emitDrawingData()) {
          return;
        }
      }
      _history.trimStacks();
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

  /// Captures the canvas and hands it to [CanvasDrawingWidget.onDrawingComplete].
  ///
  /// Returns `false` and surfaces the error state when the capture produced no
  /// usable payload, so a failed repaint is never reported as a saved (empty)
  /// drawing and never overwrites the answer.
  Future<bool> _emitDrawingData() async {
    final data = await _generateDrawingData();
    if (data == null || data.isEmpty) {
      _logger.w('Drawing capture failed; not reporting an empty drawing as saved');
      if (mounted) {
        setState(() {
          _saveSucceeded = false;
        });
      }
      return false;
    }
    widget.onDrawingComplete(data);
    return true;
  }

  Future<Uint8List?> _generateDrawingData() {
    final override = widget.captureOverride;
    if (override != null) return override();
    return captureDrawingPng(_paintKey);
  }

  void _loadInitialDrawing() {
    final raw = widget.initialDrawing;
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final loadedStrokes = <Stroke>[];
      for (final stroke in decoded) {
        if (stroke is! List) continue;
        final points = <DrawingPoint>[];
        for (final p in stroke) {
          if (p is Map<String, dynamic>) {
            final dx = (p['x'] as num?)?.toDouble();
            final dy = (p['y'] as num?)?.toDouble();
            final pressure = (p['pressure'] as num?)?.toDouble();
            if (dx != null && dy != null) {
              points.add(DrawingPoint(point: Offset(dx, dy), pressure: pressure));
            }
          }
        }
        if (points.isNotEmpty) {
          loadedStrokes.add(Stroke(points: points));
        }
      }
      if (loadedStrokes.isNotEmpty) {
        _strokes.addAll(loadedStrokes);
      }
    } catch (e) {
      // Not stroke JSON: _handleSave in draw mode persists a base64 PNG, so
      // restore that as a read-only image instead of dropping the answer.
      final imageBytes = _decodePngPayload(raw);
      if (imageBytes != null) {
        _restoredImage = imageBytes;
        return;
      }
      _logger.w('Invalid initial drawing payload', e);
    }
  }

  /// Decodes [raw] as base64 and returns the bytes only when they are a PNG
  /// (the format this widget persists). Anything else (recognized text, a
  /// truncated payload) is rejected so it is never rendered as an image.
  Uint8List? _decodePngPayload(String raw) {
    try {
      final bytes = base64Decode(raw);
      const pngSignature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
      if (bytes.length < pngSignature.length) return null;
      for (var i = 0; i < pngSignature.length; i++) {
        if (bytes[i] != pngSignature[i]) return null;
      }
      return bytes;
    } catch (e) {
      _logger.w('Initial drawing is neither stroke JSON nor a PNG payload', e);
      return null;
    }
  }
}
