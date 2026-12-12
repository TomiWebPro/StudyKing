import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/core/utils/responsive.dart';
import '../../../../core/widgets/rich_content_renderer.dart';
import '../../../../l10n/generated/app_localizations.dart';

class ChatBubble extends StatelessWidget {
  static final Logger _logger = const Logger('ChatBubble');

  final ConversationMessage message;
  final bool showSender;
  final bool reduceMotion;
  final VoidCallback? onSpeak;
  final VoidCallback? onThumbsUp;
  final VoidCallback? onThumbsDown;

  const ChatBubble({
    super.key,
    required this.message,
    this.showSender = true,
    this.reduceMotion = false,
    this.onSpeak,
    this.onThumbsUp,
    this.onThumbsDown,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isStudent = message.role == MessageRole.student;
    final isTutor = message.role == MessageRole.tutor;
    final isMentor = message.role == MessageRole.mentor;
    final sender = switch (message.role) {
      MessageRole.student => l10n.senderYou,
      MessageRole.tutor => l10n.senderTutor,
      MessageRole.mentor => l10n.senderMentor,
      _ => l10n.senderSystem,
    };

    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: ResponsiveUtils.screenPadding(context).horizontal / 2,
        end: ResponsiveUtils.screenPadding(context).horizontal / 2,
        bottom: 8,
      ),
      child: Row(
        mainAxisAlignment: isStudent
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isStudent) _buildAvatar(context, isTutor, isMentor: isMentor),
          const SizedBox(width: 8),
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 640),
              padding: ResponsiveUtils.cardPadding(context),
              decoration: BoxDecoration(
                color: isStudent
                    ? Theme.of(context).colorScheme.primaryContainer
                    : Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadiusDirectional.only(
                  topStart: const Radius.circular(AppRadius.lg),
                  topEnd: const Radius.circular(AppRadius.lg),
                  bottomStart: Radius.circular(
                    isStudent ? AppRadius.lg : AppRadius.xs,
                  ),
                  bottomEnd: Radius.circular(
                    isStudent ? AppRadius.xs : AppRadius.lg,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showSender)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        sender,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: isStudent
                              ? Theme.of(context).colorScheme.onPrimaryContainer
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                          fontWeight: AppWeight.title,
                        ),
                      ),
                    ),
                  _buildContent(context),
                  if (!isStudent &&
                      !message.isStreaming &&
                      (onSpeak != null ||
                          onThumbsUp != null ||
                          onThumbsDown != null))
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: _buildMessageFeedback(context),
                    ),
                ],
              ),
            ),
          ),
          if (isStudent) const SizedBox(width: 8),
          if (isStudent) _buildAvatar(context, false),
        ],
      ),
    );
  }

  Widget _buildMessageFeedback(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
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

  Widget _buildAvatar(
    BuildContext context,
    bool isTutor, {
    bool isMentor = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    if (message.role == MessageRole.student) {
      return RowLeading.avatar(
        compact: MediaQuery.textScalerOf(context).scale(16) < 20,
        backgroundColor: colors.primary,
        child: Icon(
          Icons.person,
          size: ResponsiveUtils.iconSize(context, AppIconSize.inline),
          color: colors.onPrimary,
        ),
      );
    }
    if (isMentor) {
      return RowLeading.avatar(
        compact: MediaQuery.textScalerOf(context).scale(16) < 20,
        backgroundColor: colors.tertiaryContainer,
        child: Icon(
          Icons.auto_awesome,
          size: ResponsiveUtils.iconSize(context, AppIconSize.inline),
          color: colors.onTertiaryContainer,
        ),
      );
    }
    return RowLeading.avatar(
      compact: MediaQuery.textScalerOf(context).scale(16) < 20,
      backgroundColor: isTutor
          ? Theme.of(context).colorScheme.secondaryContainer
          : Theme.of(context).colorScheme.primaryContainer,
      child: Icon(
        isTutor ? Icons.smart_toy : Icons.person,
        size: ResponsiveUtils.iconSize(context, AppIconSize.inline),
        color: isTutor
            ? Theme.of(context).colorScheme.onSecondaryContainer
            : Theme.of(context).colorScheme.onPrimaryContainer,
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final content = message.content;
    if (message.role == MessageRole.mentor && message.id == 'welcome') {
      final lines = AppLocalizations.of(context)!.mentorWelcomeBody.split('\n');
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
      );
    }

    if (message.type == MessageType.feedback || message.isEvaluation) {
      return _buildEvaluationContent(context, content);
    }

    final textWidget = RichContentRenderer(
      content: content,
      textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: message.role == MessageRole.student
            ? Theme.of(context).colorScheme.onPrimaryContainer
            : Theme.of(context).colorScheme.onSurface,
      ),
    );

    if (message.isStreaming) {
      return Semantics(
        liveRegion: message.content.length < 50,
        child: textWidget,
      );
    }

    return Semantics(label: message.content, child: textWidget);
  }

  String _evaluationSemanticLabel(BuildContext context, double score) {
    final l10n = AppLocalizations.of(context)!;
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
                    AppLocalizations.of(context)!.localeName,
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
            borderRadius: BorderRadius.circular(AppRadius.xs),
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
            Text(
              explanation,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      );
    } catch (e) {
      _logger.w('Failed to build evaluation content', e);
      final l10n = AppLocalizations.of(context)!;
      return Text(l10n.unableToDisplayEvaluation);
    }
  }
}

class _TypingIndicator extends StatefulWidget {
  final bool reduceMotion;

  const _TypingIndicator({this.reduceMotion = false});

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
    if (widget.reduceMotion) {
      return _buildStaticDots(context);
    }
    return SizedBox(
      width: 40,
      child: Row(
        children: [
          _animatedDot(context, 0),
          _animatedDot(context, 0.2),
          _animatedDot(context, 0.4),
        ],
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
