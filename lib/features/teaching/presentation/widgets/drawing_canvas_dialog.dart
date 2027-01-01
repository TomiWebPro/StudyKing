import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

import 'package:studyking/features/questions/data/models/drawing_models.dart';
import 'package:studyking/features/questions/presentation/widgets/canvas_drawing_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// What the drawing canvas dialog hands back: a captured PNG of the drawing,
/// or the recognized text the student explicitly submitted.
class CanvasSubmitResult {
  final Uint8List? imageData;
  final String? text;
  final bool isText;

  const CanvasSubmitResult({this.imageData, this.text, this.isText = false});
}

/// Modal drawing canvas used by the tutor.
///
/// Intermediate handwriting recognition keeps the dialog open - the canvas
/// keeps previewing the cumulative recognized text - and only an explicit
/// submission closes it with a [CanvasSubmitResult]: the Submit button in
/// handwriting modes, or Save in draw mode.
class DrawingCanvasDialog extends StatefulWidget {
  final AppLocalizations l10n;
  final bool largeTouchTargets;

  const DrawingCanvasDialog({
    super.key,
    required this.l10n,
    required this.largeTouchTargets,
  });

  @override
  State<DrawingCanvasDialog> createState() => _DrawingCanvasDialogState();
}

class _DrawingCanvasDialogState extends State<DrawingCanvasDialog> {
  CanvasInputMode _inputMode = CanvasInputMode.draw;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height - 32,
        ),
        child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  widget.l10n.drawingCanvas,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: MaterialLocalizations.of(context).closeButtonLabel,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                child: CanvasDrawingWidget(
                  onDrawingComplete: (data) {
                    Navigator.pop(context, CanvasSubmitResult(imageData: data));
                  },
                  onTextSubmitted: (text) {
                    Navigator.pop(
                      context,
                      CanvasSubmitResult(text: text, isText: true),
                    );
                  },
                  inputMode: _inputMode,
                  onInputModeChanged: (mode) {
                    setState(() {
                      _inputMode = mode;
                    });
                  },
                  largeTouchTargets: widget.largeTouchTargets,
                  showTools: true,
                  showColorPicker: true,
                  showStrokeWidth: true,
                  showInputModeSelector: true,
                ),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }
}
