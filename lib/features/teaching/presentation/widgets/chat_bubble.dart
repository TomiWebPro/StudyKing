import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_paper.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/core/utils/responsive.dart';
import '../../../../core/widgets/rich_content_renderer.dart';
import '../../../../l10n/generated/app_localizations.dart';

class ChatBubble extends StatelessWidget {
  static final Logger _logger = const Logger('ChatBubble');

  AppLocalizations _localizations(BuildContext context) =>
      AppLocalizations.of(context) ?? lookupAppLocalizations(const Locale('en'));

  final ConversationMessage message;
  final bool showSender;
  final bool reduceMotion;
  final VoidCallback? onSpeak;
  final VoidCallback? onThumbsUp;
  final VoidCallback? onThumbsDown;

  /// Draws a tinted surface, with the student's turns at the end side, so the
  /// two voices can be told apart (#236). Off keeps the flat transcript.
  final bool bubble;

  const ChatBubble({
    super.key,
    required this.message,
    this.showSender = true,
    this.reduceMotion = false,
    this.onSpeak,
    this.onThumbsUp,
    this.onThumbsDown,
    this.bubble = false,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = _localizations(context);
    final isStudent = message.role == MessageRole.student;
    final isTutor = message.role == MessageRole.tutor;
    final isMentor = message.role == MessageRole.mentor;
    final sender = switch (message.role) {
      MessageRole.student => l10n.senderYou,
      MessageRole.tutor => l10n.senderTutor,
      MessageRole.mentor => l10n.senderMentor,
      _ => l10n.senderSystem,
    };

    if (R99Style.maybeOf(context) case final archive?) {
      return Padding(
        padding: EdgeInsets.symmetric(
          horizontal: ResponsiveUtils.screenPadding(context).left,
          vertical: 10,
        ),
        child: isStudent
            ? _slip(context, sender)
            : _voice(context, archive, sender),
      );
    }

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = isStudent
        ? colors.onSurfaceVariant
        : isMentor
        ? colors.secondary
        : colors.primary;
    final body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showSender) ...[
            if (!bubble) const SizedBox(height: 16),
            Row(
              children: [
                Icon(
                  isStudent
                      ? Icons.person
                      : isTutor
                      ? Icons.smart_toy
                      : isMentor
                      ? Icons.auto_awesome
                      : Icons.info_outline,
                  color: accent,
                  size: ResponsiveUtils.iconSize(context, AppIconSize.inline),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    headingLevel: 3,
                    child: Text(
                      sender,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: accent,
                        fontWeight: AppWeight.title,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          _StreamCompletionAnnouncer(
            messageId: message.id,
            isStreaming: message.isStreaming,
            completionLabel: l10n.assistantResponseComplete,
            child: _buildContent(context),
          ),
          if (!isStudent &&
              !message.isStreaming &&
              (onSpeak != null || onThumbsUp != null || onThumbsDown != null))
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: _buildMessageFeedback(context),
            ),
          if (!bubble) const SizedBox(height: 12),
        ],
      );
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: ResponsiveUtils.screenPadding(context).left,
      ),
      child: !bubble
          ? body
          : Align(
              alignment: isStudent
                  ? AlignmentDirectional.centerEnd
                  : AlignmentDirectional.centerStart,
              child: FractionallySizedBox(
                widthFactor: 0.85,
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isStudent
                        ? colors.surfaceContainerHighest
                        : colors.surfaceContainerLow,
                    borderRadius: AppRadius.circularMd,
                  ),
                  child: body,
                ),
              ),
            ),
    );
  }

  /// What the student said: a slip of paper handed across the desk.
  Widget _slip(BuildContext context, String sender) => Align(
    alignment: AlignmentDirectional.centerEnd,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * (bubble ? 0.72 : 0.86),
      ),
      child: R99Paper(
        lift: 0.4,
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
        child: Builder(
          builder: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showSender) _speaker(context, sender),
              _buildContent(context),
            ],
          ),
        ),
      ),
    ),
  );

  /// What the room answers: plain text beside a star, without a balloon.
  Widget _voice(BuildContext context, R99Style style, String sender) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 14,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: ExcludeSemantics(
          child: R99StarMark(color: style.star, size: 16),
        ),
      ),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showSender) _speaker(context, sender),
            _buildContent(context),
            if (!message.isStreaming &&
                (onSpeak != null || onThumbsUp != null || onThumbsDown != null))
              _buildMessageFeedback(context),
          ],
        ),
      ),
    ],
  );

  Widget _speaker(BuildContext context, String sender) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Semantics(
      headingLevel: 3,
      child: Text(
        sender,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: R99Style.maybeOf(context)?.camel,
          fontWeight: AppWeight.title,
        ),
      ),
    ),
  );

  Widget _buildMessageFeedback(BuildContext context) {
    final l10n = _localizations(context);
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onSpeak != null)
          IconButton(
            icon: Icon(
              Icons.volume_up,
              size: ResponsiveUtils.iconSize(context, AppIconSize.small),
            ),
            onPressed: onSpeak,
            tooltip: l10n.readAloud,
            visualDensity: VisualDensity.standard,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          ),
        if (onThumbsUp != null)
          IconButton(
            icon: Icon(
              Icons.thumb_up_outlined,
              size: ResponsiveUtils.iconSize(context, AppIconSize.small),
            ),
            onPressed: onThumbsUp,
            tooltip: l10n.feedbackThumbsUp,
            color: theme.colorScheme.onSurfaceVariant,
            visualDensity: VisualDensity.standard,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          ),
        if (onThumbsDown != null)
          IconButton(
            icon: Icon(
              Icons.thumb_down_outlined,
              size: ResponsiveUtils.iconSize(context, AppIconSize.small),
            ),
            onPressed: onThumbsDown,
            tooltip: l10n.feedbackThumbsDown,
            color: theme.colorScheme.onSurfaceVariant,
            visualDensity: VisualDensity.standard,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          ),
      ],
    );
  }

  Widget _buildContent(BuildContext context) {
    final content = message.content;
    if (message.role == MessageRole.mentor && message.id == 'welcome') {
      final lines = _localizations(context).mentorWelcomeBody.split('\n');
      final text = Theme.of(context).textTheme;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            if (line.startsWith('• '))
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('• ', style: text.bodyMedium),
                  Expanded(
                    child: Text(line.substring(2), style: text.bodyMedium),
                  ),
                ],
              )
            else if (line.isEmpty)
              const SizedBox(height: 8)
            else
              Text(line, style: text.titleSmall),
        ],
      );
    }

    if (message.isStreaming && content.isEmpty) {
      return _TypingIndicator(
        reduceMotion: reduceMotion || MediaQuery.disableAnimationsOf(context),
        label: _localizations(context).assistantResponding,
      );
    }

    if (message.type == MessageType.feedback || message.isEvaluation) {
      return _buildEvaluationContent(context, content);
    }

    final textWidget = RichContentRenderer(
      content: content,
      textStyle: Theme.of(context).textTheme.bodyLarge?.copyWith(
        height: 1.55,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    );

    if (message.isStreaming) {
      // Stable status node: the label never depends on the reply length, so a
      // streaming reply stays announced once instead of dropping out after 50
      // characters (and growing content never re-triggers the live region).
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            liveRegion: true,
            label: _localizations(context).assistantResponding,
            child: const SizedBox.shrink(),
          ),
          textWidget,
        ],
      );
    }

    return textWidget;
  }

  String _evaluationSemanticLabel(BuildContext context, double score) {
    final l10n = _localizations(context);
    final label = score >= 0.7
        ? l10n.correctFeedback
        : (score <= 0.3 ? l10n.incorrectFeedback : l10n.partialLabel);
    return '$label, ${formatPercent(score * 100, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)}';
  }

  Widget _buildEvaluationContent(BuildContext context, String content) {
    try {
      final data = jsonDecode(content) as Map<String, dynamic>;
      final score = (data['score'] as num).toDouble();
      final explanation = data['explanation'] as String? ?? '';
      final cs = Theme.of(context).colorScheme;
      final evalColor = score >= 0.7
          ? cs.primary
          : score <= 0.3
          ? cs.error
          : cs.tertiary;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            label: _evaluationSemanticLabel(context, score),
            child: Row(
              children: [
                Icon(
                  score >= 0.7
                      ? Icons.check_circle
                      : (score <= 0.3 ? Icons.cancel : Icons.info),
                  size: AppIconSize.inline,
                  color: evalColor,
                ),
                const SizedBox(width: 8),
                Text(
                  formatPercent(
                    score * 100,
                    AppLocalizations.of(context)?.localeName ?? 'en',
                    minFractionDigits: 0,
                    maxFractionDigits: 0,
                  ),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: AppWeight.emphasis,
                    color: evalColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: AppRadius.circularXs,
            child: LinearProgressIndicator(
              value: score,
              minHeight: AppTheme.regularProgressHeight,
              borderRadius: AppTheme.progressRadius,
              backgroundColor: Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(evalColor),
            ),
          ),
          if (explanation.isNotEmpty) ...[
            const SizedBox(height: 8),
            RichContentRenderer(
              content: explanation,
              textStyle: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      );
    } catch (e) {
      _logger.w('Failed to build evaluation content', e);
      return Text(
        AppLocalizations.of(context)?.unableToDisplayEvaluation ??
            'Unable to display evaluation result',
      );
    }
  }
}

/// Announces the end of a streaming reply exactly once (screen readers), and
/// otherwise stays invisible. The start of a reply is announced by the stable
/// live-region status node rendered while [isStreaming] is true.
class _StreamCompletionAnnouncer extends StatefulWidget {
  final String messageId;
  final bool isStreaming;
  final String completionLabel;
  final Widget child;

  const _StreamCompletionAnnouncer({
    required this.messageId,
    required this.isStreaming,
    required this.completionLabel,
    required this.child,
  });

  @override
  State<_StreamCompletionAnnouncer> createState() =>
      _StreamCompletionAnnouncerState();
}

class _StreamCompletionAnnouncerState extends State<_StreamCompletionAnnouncer> {
  @override
  void didUpdateWidget(_StreamCompletionAnnouncer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.messageId == widget.messageId &&
        oldWidget.isStreaming &&
        !widget.isStreaming) {
      unawaited(
        SemanticsService.sendAnnouncement(
          View.of(context),
          widget.completionLabel,
          Directionality.of(context),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _TypingIndicator extends StatefulWidget {
  final bool reduceMotion;
  final String label;

  const _TypingIndicator({this.reduceMotion = false, required this.label});

  @override
  State<_TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<_TypingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void initState() {
    super.initState();
    if (!widget.reduceMotion) _controller.repeat();
  }

  @override
  void didUpdateWidget(_TypingIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reduceMotion == oldWidget.reduceMotion) return;
    if (widget.reduceMotion) {
      _controller.stop();
    } else {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      label: widget.label,
      excludeSemantics: true,
      child: widget.reduceMotion
          ? _buildStaticDots(context)
          : SizedBox(
              width: 40,
              child: Row(
                children: [
                  _animatedDot(context, 0),
                  _animatedDot(context, 0.2),
                  _animatedDot(context, 0.4),
                ],
              ),
            ),
    );
  }

  Widget _buildStaticDots(BuildContext context) {
    return SizedBox(
      width: 40,
      child: Row(
        children: List.generate(
          3,
          (i) => Container(
            margin: const EdgeInsets.symmetric(horizontal: 2),
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.onSurface.withValues(alpha: 0.6),
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }

  Widget _animatedDot(BuildContext context, double delay) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final phase = (_controller.value - delay).clamp(0.0, 1.0);
        final value = (phase * 4.0) % 1.0;
        final opacity = 0.3 + (0.7 * _easeInOut(value));
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: opacity),
            shape: BoxShape.circle,
          ),
        );
      },
    );
  }

  double _easeInOut(double t) {
    if (t < 0.5) return 2 * t * t;
    return -1 + (4 - 2 * t) * t;
  }
}
