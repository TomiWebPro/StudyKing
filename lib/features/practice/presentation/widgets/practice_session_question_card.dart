import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/rich_content_renderer.dart';
import 'package:studyking/core/theme/n77_shapes.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/r99/r99_paper.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/multi_answer_codec.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/questions/presentation/widgets/single_answer_widget.dart';
import 'package:studyking/features/questions/presentation/widgets/canvas_drawing_widget.dart';
import 'package:studyking/features/questions/presentation/widgets/graph_drawing_widget.dart';
import 'package:studyking/features/questions/presentation/widgets/math_expression_widget.dart';
import 'package:studyking/features/questions/presentation/widgets/math_input_toolbar.dart';
import 'package:studyking/features/questions/presentation/widgets/file_upload_widget.dart';
import 'package:studyking/features/questions/presentation/widgets/audio_recording_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show settingsProvider;
import 'package:studyking/core/providers/service_providers.dart'
    show visionInterpretationServiceProvider;
import 'package:studyking/features/practice/services/question_type_localizer.dart';

class PracticeSessionQuestionCard extends ConsumerWidget {
  final Question question;
  final bool? isCorrect;
  final String? currentAnswer;
  final bool isSubmitted;
  final bool isFeedbackVisible;
  final ValueChanged<String?> onAnswerSelected;

  const PracticeSessionQuestionCard({
    super.key,
    required this.question,
    this.isCorrect,
    required this.currentAnswer,
    required this.isSubmitted,
    required this.isFeedbackVisible,
    required this.onAnswerSelected,
  });

  Widget _buildTypedAnswerWidget(BuildContext context) {
    return _FreeTextAnswer(
      currentAnswer: currentAnswer,
      onAnswerSelected: onAnswerSelected,
      isSubmitted: isSubmitted,
      minLines: 3,
      maxLines: 5,
    );
  }

  Widget _buildEssayWidget(BuildContext context) {
    return _FreeTextAnswer(
      currentAnswer: currentAnswer,
      onAnswerSelected: onAnswerSelected,
      isSubmitted: isSubmitted,
      minLines: 3,
      maxLines: 8,
      isEssay: true,
    );
  }

  Widget _buildMultiChoiceContent(BuildContext context) {
    final options = question.options;
    if (options.isEmpty) {
      return Text(AppLocalizations.of(context)!.noOptionsAvailable);
    }

    // Restore the stored key onto the current options: the key may be
    // canonical (','/JSON) or legacy ('||') and its labels may differ in
    // case/outer whitespace from the option text that renders.
    final selected = MultiAnswerCodec.resolveSelection(currentAnswer, options);

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.4,
      ),
      child: ListView(
        shrinkWrap: true,
        children: options.map((option) {
          final isSelected = selected.contains(option);
          return Material(
            color: Colors.transparent,
            child: CheckboxListTile(
              value: isSelected,
              onChanged: isSubmitted
                  ? null
                  : (value) {
                      final updated = Set<String>.from(selected);
                      if (value ?? false) {
                        updated.add(option);
                      } else {
                        updated.remove(option);
                      }
                      onAnswerSelected(
                        updated.isEmpty
                            ? null
                            : MultiAnswerCodec.encode(updated),
                      );
                    },
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              title: Text(option),
            ),
          );
        }).toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (R99Style.maybeOf(context) != null) {
      return R99Paper(
        padding: EdgeInsets.zero,
        child: Builder(builder: (context) => _sheet(context, ref)),
      );
    }
    if (N77Style.maybeOf(context) case final city?) {
      return N77Panel(
        style: city,
        cuts: const N77Cuts.end(18),
        padding: ResponsiveUtils.cardPadding(context),
        child: _content(context, ref),
      );
    }
    return Container(
      padding: ResponsiveUtils.cardPadding(context),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: AppRadius.circularMd,
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).shadowColor.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: _content(context, ref),
    );
  }

  /// The question on a sheet of paper, its kind in the head.
  Widget _sheet(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final style = R99Style.maybeOf(context)!;
    final text = Theme.of(context).textTheme;
    final unverified =
        question.validationStatus == ValidationStatus.pending ||
        question.validationStatus == ValidationStatus.needsReview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        R99PaperHead(
          child: Wrap(
            spacing: 14,
            runSpacing: 2,
            children: [
              Text(
                question.type.localizedLabel(l10n),
                style: text.labelLarge?.copyWith(color: style.accentText),
              ),
              // An unreviewed AI-generated question must say so (see below).
              if (unverified)
                Text(
                  l10n.aiGeneratedUnverified,
                  style: text.labelLarge?.copyWith(color: style.pending),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RichContentRenderer(
                content: question.text,
                textStyle: text.titleLarge?.copyWith(height: 1.4),
              ),
              const SizedBox(height: 22),
              _buildQuestionWidget(context, ref),
            ],
          ),
        ),
      ],
    );
  }

  Widget _content(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final city = N77Style.maybeOf(context);
    return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primary.withValues(alpha: 0.1),
                  borderRadius: AppRadius.circularSm,
                ),
                child: Text(
                  question.type.localizedLabel(l10n),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: AppWeight.title,
                  ),
                ),
              ),
              // Never let an unreviewed AI-generated question look like a
              // vetted one (agent_must_read.md §9; vision_next_term.md §4.3).
              if (question.answerVerification !=
                  AnswerVerification.verified) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.tertiaryContainer,
                    borderRadius: AppRadius.circularSm,
                  ),
                  child: Text(
                    l10n.aiGeneratedUnverified,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onTertiaryContainer,
                      fontWeight: AppWeight.title,
                    ),
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: ResponsiveUtils.verticalSpacing(context)),
          RichContentRenderer(
            content: question.text,
            textStyle: city != null
                // To be read, so it is not in the cut face.
                ? Theme.of(context).textTheme.bodyLarge?.copyWith(
                    fontSize: 22,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                    color: city.text,
                  )
                : Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: AppWeight.medium),
          ),
          SizedBox(height: ResponsiveUtils.verticalSpacing(context) * 2),
          _buildQuestionWidget(context, ref),
        ],
      );
  }

  Widget _buildQuestionWidget(BuildContext context, WidgetRef ref) {
    switch (question.type) {
      case QuestionType.singleChoice:
        final correctAnswer = question.markscheme?.correctAnswer ?? '';
        if (question.options.isEmpty) {
          return Text(AppLocalizations.of(context)!.noOptionsAvailable);
        }
        return SingleAnswerWidget(
          options: question.options,
          correctAnswer: correctAnswer,
          isCorrect: isCorrect,
          selectedAnswer: currentAnswer,
          isSubmitted: isSubmitted,
          isFeedbackVisible: isFeedbackVisible,
          onAnswerSelected: onAnswerSelected,
          reduceMotion: ref.watch(settingsProvider).reduceMotion,
        );

      case QuestionType.multiChoice:
        return _buildMultiChoiceContent(context);

      case QuestionType.mathExpression:
        return _MathExpressionAnswer(
          expression: question.text,
          currentAnswer: currentAnswer,
          isSubmitted: isSubmitted,
          onAnswerSelected: onAnswerSelected,
        );

      case QuestionType.canvas:
        return _buildCanvasAnswer(context, ref);
      case QuestionType.graphDrawing:
        return GraphDrawingWidget(
          instruction: question.text,
          initialDrawing: currentAnswer,
          isSubmitted: isSubmitted,
          onDrawingComplete: (data) => onAnswerSelected(base64Encode(data)),
          onAlternativeAnswer: (answer) =>
              onAnswerSelected(answer.trim().isEmpty ? null : answer),
          largeTouchTargets: ref.watch(settingsProvider).largeTouchTargets,
        );

      case QuestionType.typedAnswer:
      case QuestionType.stepByStep:
        return _buildTypedAnswerWidget(context);

      case QuestionType.essay:
        return _buildEssayWidget(context);

      case QuestionType.fileUpload:
        return FileUploadWidget(
          currentAnswer: currentAnswer,
          isSubmitted: isSubmitted,
          onAnswerChanged: onAnswerSelected,
        );
      case QuestionType.audioRecording:
        return AudioRecordingWidget(
          currentAnswer: currentAnswer,
          isSubmitted: isSubmitted,
          onAnswerChanged: onAnswerSelected,
        );
    }
  }

  Widget _buildCanvasAnswer(BuildContext context, WidgetRef ref) {
    return _CanvasAnswerWithVision(
      instruction: question.text,
      currentAnswer: currentAnswer,
      isSubmitted: isSubmitted,
      largeTouchTargets: ref.watch(settingsProvider).largeTouchTargets,
      onAnswerSelected: onAnswerSelected,
    );
  }
}

/// Free-text answer input for typed / step-by-step / essay questions.
///
/// The controller is seeded from [currentAnswer] and kept in sync when the
/// parent restores a draft (navigating Back/Next recreates this widget, and
/// the practice session also swaps questions in place). Previously the
/// fields had no controller at all, so a restored draft lived only in the
/// parent's `_currentAnswer`: Submit was enabled for text the student could
/// not see, and the first keystroke replaced the draft entirely.
class _FreeTextAnswer extends StatefulWidget {
  final String? currentAnswer;
  final ValueChanged<String?> onAnswerSelected;
  final int minLines;
  final int maxLines;
  final bool isEssay;
  final bool isSubmitted;

  const _FreeTextAnswer({
    required this.currentAnswer,
    required this.onAnswerSelected,
    required this.minLines,
    required this.maxLines,
    this.isEssay = false,
    this.isSubmitted = false,
  });

  @override
  State<_FreeTextAnswer> createState() => _FreeTextAnswerState();
}

class _FreeTextAnswerState extends State<_FreeTextAnswer> {
  late final TextEditingController _controller;
  bool _applyingExternalAnswer = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.currentAnswer ?? '');
    _controller.addListener(_emit);
  }

  @override
  void didUpdateWidget(covariant _FreeTextAnswer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentAnswer != oldWidget.currentAnswer &&
        widget.currentAnswer != _controller.text) {
      // Applying the parent-driven answer fires the listener synchronously;
      // suppress the echo so no setState lands mid-build.
      _applyingExternalAnswer = true;
      _controller.text = widget.currentAnswer ?? '';
      _applyingExternalAnswer = false;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_emit);
    _controller.dispose();
    super.dispose();
  }

  void _emit() {
    if (_applyingExternalAnswer) return;
    // Blank (including whitespace-only) text is not an answer: emit null
    // so the parent disables Submit and re-shows Skip, mirroring
    // _MathExpressionAnswerState._emit. Emitting ''/spaces enabled Submit
    // and recorded a mastery attempt for an empty answer.
    final text = _controller.text;
    widget.onAnswerSelected(text.trim().isEmpty ? null : text);
    // Refresh the essay character count even before the parent echoes the
    // new answer back through [widget.currentAnswer].
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final charCount = _controller.text.length;
    return Semantics(
      label: widget.isEssay ? '${l10n.yourAnswer}, $charCount' : l10n.yourAnswer,
      child: TextField(
        controller: _controller,
        // Freeze the field once the answer is graded: edits would change the
        // visible answer while the graded/reviewed answer stays the submitted
        // one (#1362).
        enabled: !widget.isSubmitted,
        decoration: InputDecoration(
          labelText: widget.isEssay
              ? l10n.yourAnswerCharacters(charCount)
              : l10n.yourAnswer,
          border: OutlineInputBorder(
            borderRadius: AppRadius.circularSm,
          ),
          filled: true,
        ),
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        keyboardType: TextInputType.multiline,
      ),
    );
  }
}

/// Answer input for [QuestionType.mathExpression] practice questions.
///
/// Renders the prompt as a styled expression, then a symbol toolbar plus a
/// text field bound to [onAnswerSelected], with a live preview of the typed
/// answer. Previously the practice card rendered only a read-only
/// [MathExpressionWidget], so math questions could never be answered by
/// typing and Submit stayed disabled.
class _MathExpressionAnswer extends StatefulWidget {
  final String expression;
  final String? currentAnswer;
  final bool isSubmitted;
  final ValueChanged<String?> onAnswerSelected;

  const _MathExpressionAnswer({
    required this.expression,
    required this.currentAnswer,
    required this.isSubmitted,
    required this.onAnswerSelected,
  });

  @override
  State<_MathExpressionAnswer> createState() => _MathExpressionAnswerState();
}

class _MathExpressionAnswerState extends State<_MathExpressionAnswer> {
  late final TextEditingController _controller;
  bool _applyingExternalAnswer = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.currentAnswer ?? '');
    // A controller listener (rather than TextField.onChanged) also fires for
    // programmatic edits from MathInputToolbar symbol inserts, so toolbar
    // input reaches onAnswerSelected and enables Submit.
    _controller.addListener(_emit);
  }

  @override
  void didUpdateWidget(covariant _MathExpressionAnswer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentAnswer != oldWidget.currentAnswer &&
        widget.currentAnswer != _controller.text) {
      // Applying the parent-driven answer fires the listener synchronously;
      // suppress the echo so no setState lands mid-build.
      _applyingExternalAnswer = true;
      _controller.text = widget.currentAnswer ?? '';
      _applyingExternalAnswer = false;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _emit() {
    if (_applyingExternalAnswer) return;
    // A graded answer is read-only: neither the text field nor the symbol
    // toolbar may change the answer that was submitted (#2454).
    if (widget.isSubmitted) return;
    final text = _controller.text;
    widget.onAnswerSelected(text.trim().isEmpty ? null : text);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        MathExpressionWidget(
          expression: widget.expression,
          isSolution: false,
        ),
        const SizedBox(height: 12),
        MathInputToolbar(controller: _controller, enabled: !widget.isSubmitted),
        const SizedBox(height: 8),
        Semantics(
          label: l10n.yourAnswer,
          child: TextField(
            controller: _controller,
            enabled: !widget.isSubmitted,
            decoration: InputDecoration(
              labelText: l10n.yourAnswer,
              border: OutlineInputBorder(
                borderRadius: AppRadius.circularSm,
              ),
              filled: true,
            ),
            keyboardType: TextInputType.text,
          ),
        ),
        if (_controller.text.trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          MathExpressionWidget(
            expression: _controller.text,
            isSolution: false,
          ),
        ],
      ],
    );
  }
}

class _CanvasAnswerWithVision extends ConsumerStatefulWidget {
  final String? instruction;
  final String? currentAnswer;
  final bool isSubmitted;
  final bool largeTouchTargets;
  final ValueChanged<String?> onAnswerSelected;

  const _CanvasAnswerWithVision({
    this.instruction,
    this.currentAnswer,
    this.isSubmitted = false,
    this.largeTouchTargets = false,
    required this.onAnswerSelected,
  });

  @override
  ConsumerState<_CanvasAnswerWithVision> createState() =>
      _CanvasAnswerWithVisionState();
}

class _CanvasAnswerWithVisionState
    extends ConsumerState<_CanvasAnswerWithVision> {
  static final Logger _logger = const Logger('CanvasAnswerWithVision');
  bool _isInterpreting = false;
  String? _recognizedPreview;
  bool _visionFailed = false;

  Future<void> _pickAndInterpretImage() async {
    if (widget.isSubmitted || _isInterpreting) return;
    setState(() {
      _isInterpreting = true;
      _visionFailed = false;
    });
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.image,
        withData: true,
      );
      if (!mounted) return;
      final bytes = picked?.files.first.bytes;
      if (bytes == null || bytes.isEmpty) {
        setState(() => _isInterpreting = false);
        return;
      }
      final result = await ref
          .read(visionInterpretationServiceProvider)
          .interpretImage(bytes);
      if (!mounted) return;
      if (result.isSuccess) {
        final text = result.data!;
        setState(() {
          _recognizedPreview = text;
          _isInterpreting = false;
        });
        widget.onAnswerSelected(text);
      } else {
        setState(() {
          _visionFailed = true;
          _isInterpreting = false;
        });
      }
    } catch (e) {
      _logger.w('Image vision interpretation failed', e);
      if (mounted) {
        setState(() {
          _visionFailed = true;
          _isInterpreting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CanvasDrawingWidget(
          instruction: widget.instruction,
          onDrawingComplete: (data) =>
              widget.onAnswerSelected(base64Encode(data)),
          onTextRecognized: (text) => widget.onAnswerSelected(text),
          showInputModeSelector: true,
          initialDrawing: widget.currentAnswer,
          isSubmitted: widget.isSubmitted,
          largeTouchTargets: widget.largeTouchTargets,
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: (widget.isSubmitted || _isInterpreting)
              ? null
              : _pickAndInterpretImage,
          icon: _isInterpreting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: LoadingIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.photo_camera),
          label: Text(
            _isInterpreting ? l10n.interpretingImage : l10n.uploadPhotoOfWork,
          ),
        ),
        if (_recognizedPreview != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                l10n.recognizedFromImage(_recognizedPreview!),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
        if (_visionFailed)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                l10n.visionInterpretationFailed,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
