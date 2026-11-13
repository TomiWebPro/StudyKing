import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class ConversationInput extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool isEnabled;
  final bool isLoading;
  final String hintText;
  final String sendTooltip;
  final VoidCallback onSend;

  /// Optional interrupt action shown while [isLoading]. When provided, the
  /// loading spinner is replaced by an enabled stop button so the student can
  /// cut off a streaming tutor reply (agent_must_read.md §25-30).
  final VoidCallback? onStop;
  final Widget? leading;
  final List<Widget>? trailing;
  final String? semanticsLabel;
  final String? semanticsHint;

  const ConversationInput({
    super.key,
    required this.controller,
    this.focusNode,
    this.isEnabled = true,
    this.isLoading = false,
    required this.hintText,
    required this.sendTooltip,
    required this.onSend,
    this.onStop,
    this.leading,
    this.trailing,
    this.semanticsLabel,
    this.semanticsHint,
  });

  @override
  State<ConversationInput> createState() => _ConversationInputState();
}

class _ConversationInputState extends State<ConversationInput> {
  bool _isSendingInternal = false;

  void _debouncedSend() {
    if (!widget.isEnabled || widget.isLoading || _isSendingInternal) return;
    _isSendingInternal = true;
    widget.onSend();
    Future.delayed(const Duration(milliseconds: 100), () {
      if (mounted) setState(() => _isSendingInternal = false);
    });
  }

  Widget _buildActionButton(BuildContext context, ColorScheme colorScheme) {
    final l10n = AppLocalizations.of(context)!;
    final canStop = widget.isLoading && widget.onStop != null;
    final label = canStop
        ? l10n.stopResponse
        : widget.isLoading
            ? l10n.sending
            : widget.sendTooltip;

    return Semantics(
      label: label,
      button: canStop || !widget.isLoading,
      child: IconButton.filled(
        icon: canStop
            ? const Icon(Icons.stop_rounded)
            : widget.isLoading
                ? Semantics(
                    liveRegion: true,
                    label: l10n.sending,
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colorScheme.onPrimary,
                      ),
                    ),
                  )
                : const Icon(Icons.send_rounded),
        onPressed: canStop
            ? widget.onStop
            : widget.isEnabled && !widget.isLoading && !_isSendingInternal
                ? _debouncedSend
                : null,
        tooltip: label,
        style: IconButton.styleFrom(
          backgroundColor: colorScheme.primary,
          foregroundColor: colorScheme.onPrimary,
          minimumSize: const Size(48, 48),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, shift: true):
            () {},
      },
      child: FocusTraversalGroup(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: EdgeInsetsDirectional.only(
                start: ResponsiveUtils.screenPadding(context).left,
                end: ResponsiveUtils.screenPadding(context).right,
                top: 8,
              ),
              decoration: BoxDecoration(
                color: colorScheme.surface,
                border: Border(
                  top: BorderSide(
                    color: colorScheme.outlineVariant,
                    width: 0.5,
                  ),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (widget.leading != null) ...[
                    widget.leading!,
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: TextField(
                      controller: widget.controller,
                      focusNode: widget.focusNode,
                      maxLines: 4,
                      minLines: 1,
                      textInputAction: TextInputAction.send,
                      enabled: widget.isEnabled && !widget.isLoading,
                      decoration: InputDecoration(
                        hintText: widget.hintText,
                        hintStyle: TextStyle(
                          color: colorScheme.onSurfaceVariant,
                        ),
                        filled: true,
                        fillColor: colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.8),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide(
                            color: colorScheme.primary,
                            width: 1.5,
                          ),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                      ),
                      onSubmitted: (_) => _debouncedSend(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (widget.trailing != null)
                    ...widget.trailing!
                  else
                    _buildActionButton(context, colorScheme),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsetsDirectional.only(
                start: ResponsiveUtils.screenPadding(context).left,
                end: ResponsiveUtils.screenPadding(context).right,
                bottom: MediaQuery.paddingOf(context).bottom + 4,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      AppLocalizations.of(context)!.sendHint,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
