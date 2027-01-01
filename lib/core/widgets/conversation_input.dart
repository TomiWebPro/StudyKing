import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/r99/r99_press.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:flutter/services.dart';
import 'package:studyking/core/theme/n77_shapes.dart';
import 'package:studyking/core/theme/r99_shapes.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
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
    final l10n = AppLocalizations.of(context);
    final canStop = widget.isLoading && widget.onStop != null;
    final label = canStop
        ? l10n?.stopResponse ?? 'Stop response'
        : widget.isLoading
        ? l10n?.sending ?? 'Sending'
        : widget.sendTooltip;
    final archive = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);

    final button = IconButton.filled(
      icon: canStop
          ? const Icon(Icons.stop_rounded)
          : widget.isLoading
          ? SizedBox(
              width: 20,
              height: 20,
              child: LoadingIndicator(
                strokeWidth: 2,
                color: city?.onAct ?? colorScheme.onPrimary,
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
      style: R99Press.on(context, IconButton.styleFrom(
        disabledBackgroundColor: colorScheme.onSurface.withValues(alpha: 0.12),
        disabledForegroundColor: colorScheme.onSurface.withValues(alpha: 0.38),
        backgroundColor: archive?.accent ?? city?.act ?? colorScheme.primary,
        foregroundColor:
            archive?.onAccent ?? city?.onAct ?? colorScheme.onPrimary,
        minimumSize: const Size(48, 48),
      )),
    );
    return widget.isLoading && !canStop
        ? Semantics(
            container: true,
            excludeSemantics: true,
            liveRegion: true,
            label: label,
            child: button,
          )
        : button;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final archive = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);

    return CallbackShortcuts(
      bindings: {
        // Ctrl+Enter stays composer-wide: it only edits the draft.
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
              margin: EdgeInsets.symmetric(
                horizontal: ResponsiveUtils.screenPadding(context).left,
                vertical: 6,
              ),
              padding: const EdgeInsets.all(6),
              // A line to write on instead of a box.
              decoration: archive != null
                  ? ShapeDecoration(
                      shape: R99RuleBorder(color: archive.lineStrong),
                    )
                  : city != null
                  ? ShapeDecoration(
                      color: city.well,
                      shape: N77CutBorder(
                        side: BorderSide(color: city.lineStrong),
                        cuts: const N77Cuts.across(12),
                      ),
                    )
                  : BoxDecoration(
                      color: colorScheme.brightness == Brightness.light
                          ? colorScheme.surfaceContainerLowest
                          : colorScheme.surfaceContainerLow,
                      borderRadius: AppRadius.circularLg,
                      border: Border.all(color: colorScheme.outline),
                    ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final stack =
                      constraints.maxWidth < 480 && widget.leading != null;
                  final field = CallbackShortcuts(
                    // Plain Enter sends only while the text field is focused.
                    // Scoping it here keeps the composer's buttons on the
                    // default Enter -> ActivateIntent, so a focused mic /
                    // image / send button activates instead of sending the
                    // draft (#3984).
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.enter):
                          _debouncedSend,
                    },
                    child: Semantics(
                      label: widget.semanticsLabel,
                      hint: widget.semanticsHint,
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
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 12,
                          ),
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          focusedBorder: archive != null
                              ? UnderlineInputBorder(
                                  borderRadius: BorderRadius.zero,
                                  borderSide: BorderSide(
                                    color: archive.accentText,
                                    width: 2,
                                  ),
                                )
                              : city != null
                              ? N77InputBorder(
                                  borderSide: BorderSide(
                                    color: city.focus,
                                    width: 2,
                                  ),
                                )
                              : OutlineInputBorder(
                                  borderRadius: AppRadius.circularSm,
                                  borderSide: BorderSide(
                                    color: colorScheme.primary,
                                    width: 2,
                                  ),
                                ),
                        ),
                        onSubmitted: (_) => _debouncedSend(),
                      ),
                    ),
                  );
                  final actions = Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (widget.leading != null)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth:
                                (constraints.maxWidth - (stack ? 60 : 248))
                                    .clamp(0, double.infinity),
                          ),
                          child: widget.leading!,
                        ),
                      if (stack) const Spacer() else Expanded(child: field),
                      const SizedBox(width: 4),
                      if (widget.trailing != null)
                        ...widget.trailing!
                      else
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: widget.controller,
                          builder: (context, value, child) =>
                              _buildActionButton(context, colorScheme),
                        ),
                    ],
                  );
                  return stack
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [field, actions],
                        )
                      : actions;
                },
              ),
            ),
            if (ResponsiveUtils.breakpointOf(context).isXs)
              SizedBox(height: MediaQuery.paddingOf(context).bottom + 4)
            else
              Padding(
                padding: EdgeInsetsDirectional.only(
                  start: ResponsiveUtils.screenPadding(context).left,
                  end: ResponsiveUtils.screenPadding(context).right,
                  bottom:
                      MediaQuery.paddingOf(context).bottom +
                      (archive == null && city == null ? 4 : 14),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        AppLocalizations.of(context)?.sendHint ??
                            'Press Enter to send, Ctrl+Enter for new line',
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
