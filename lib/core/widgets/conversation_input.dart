import 'dart:async';

import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/constants/app_radius.dart';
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
  Timer? _sendCooldown;
  bool get _isSendingInternal => _sendCooldown?.isActive ?? false;

  @override
  void dispose() {
    _sendCooldown?.cancel();
    super.dispose();
  }

  void _debouncedSend() {
    if (!widget.isEnabled ||
        widget.isLoading ||
        _isSendingInternal ||
        widget.controller.text.trim().isEmpty) {
      return;
    }
    _sendCooldown = Timer(const Duration(milliseconds: 100), () {
      setState(() => _sendCooldown = null);
    });
    widget.onSend();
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
                  child: LoadingIndicator(
                    strokeWidth: 2,
                    color: colorScheme.onPrimary,
                  ),
                ),
              )
            : const Icon(Icons.send_rounded),
        onPressed: canStop
            ? widget.onStop
            : widget.isEnabled &&
                  !widget.isLoading &&
                  !_isSendingInternal &&
                  widget.controller.text.trim().isNotEmpty
            ? _debouncedSend
            : null,
        tooltip: label,
        style: IconButton.styleFrom(
          disabledBackgroundColor: colorScheme.onSurface.withValues(
            alpha: 0.12,
          ),
          disabledForegroundColor: colorScheme.onSurface.withValues(
            alpha: 0.38,
          ),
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
        const SingleActivator(LogicalKeyboardKey.enter): _debouncedSend,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
          if (!widget.isEnabled || widget.isLoading) return;
          final value = widget.controller.value;
          final selection = value.selection.isValid
              ? value.selection
              : TextSelection.collapsed(offset: value.text.length);
          widget.controller.value = value
              .replaced(selection, '\n')
              .copyWith(
                selection: TextSelection.collapsed(offset: selection.start + 1),
              );
        },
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
                    width: Theme.of(context).dividerTheme.thickness ?? 1,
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
                        hintMaxLines: 1,
                        constraints: const BoxConstraints(minHeight: 48),
                        hintStyle: TextStyle(
                          color: colorScheme.onSurfaceVariant,
                        ),
                        // Chat retains its pill silhouette with the standard field colors.
                        enabledBorder: OutlineInputBorder(
                          borderRadius: AppRadius.circularXl,
                          borderSide: BorderSide(color: colorScheme.outline),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: AppRadius.circularXl,
                          borderSide: BorderSide(
                            color: colorScheme.primary,
                            width: 2,
                          ),
                        ),
                      ),
                      onSubmitted: (_) => _debouncedSend(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (widget.trailing != null)
                    ...widget.trailing!
                  else
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: widget.controller,
                      builder: (context, value, child) =>
                          _buildActionButton(context, colorScheme),
                    ),
                ],
              ),
            ),
            if (ResponsiveUtils.breakpointOf(context).isXs)
              SizedBox(height: MediaQuery.paddingOf(context).bottom + 4)
            else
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
