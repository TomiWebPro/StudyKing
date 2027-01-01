import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

/// A [Dialog] shell that keeps its content inside the viewport.
///
/// The dialog is capped at [maxWidth] and at the height left by the route
/// insets and the on-screen keyboard. [body] occupies the flexible space
/// above [actions]: it either scrolls ([scrollable] is true) or simply
/// flexes. [actions] is pinned, so primary buttons stay reachable on short
/// viewports and at large text scales.
class ResponsiveDialogShell extends StatelessWidget {
  const ResponsiveDialogShell({
    super.key,
    required this.body,
    this.actions,
    this.maxWidth = 480,
    this.scrollable = false,
    this.padding = const EdgeInsets.all(8),
  });

  /// The flexible content shown above [actions].
  final Widget body;

  /// Content pinned to the bottom of the dialog (buttons, footer rows).
  final Widget? actions;

  /// Horizontal cap; 480 by default, 560 opt-in for wide confirmations.
  final double maxWidth;

  /// Whether [body] scrolls when it does not fit instead of being laid out
  /// with the space it is given.
  final bool scrollable;

  /// Padding between the dialog edge and its content.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // Dialog folds viewInsets into its own insetPadding and removes them
    // for its child, so this is only an upper bound here: taking the minimum
    // never subtracts the keyboard twice, and the shell stays correct if the
    // route padding changes.
    final keyboardSafeHeight = math.max(
      0.0,
      media.size.height - media.viewInsets.bottom,
    );

    return Dialog(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxHeight = constraints.maxHeight.isFinite
              ? math.min(constraints.maxHeight, keyboardSafeHeight)
              : keyboardSafeHeight;
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: maxWidth,
              maxHeight: maxHeight,
            ),
            child: SafeArea(
              child: Padding(
                padding: padding,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Flexible(
                      child: scrollable
                          ? SingleChildScrollView(child: body)
                          : body,
                    ),
                    if (actions != null) actions!,
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
