import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class PracticeSessionNavButtons extends StatelessWidget {
  final VoidCallback? onPrevious;

  /// Null while a completion/save is in flight: the button stays visible
  /// but disabled so a double tap cannot re-enter completion (#1355).
  final VoidCallback? onNext;

  /// Optional focus targets so a screen can move focus onto an action after
  /// submitting, when the focused Submit button leaves the tree (#3805).
  final FocusNode? previousFocusNode;
  final FocusNode? nextFocusNode;

  const PracticeSessionNavButtons({
    super.key,
    this.onPrevious,
    required this.onNext,
    this.previousFocusNode,
    this.nextFocusNode,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final bp = ResponsiveUtils.breakpointOf(context);

    final previous = FocusTraversalOrder(
      order: const NumericFocusOrder(5),
      // Next is the way on, so it alone is filled. The 1999 and 2077 keys
      // have their own look.
      child: hasRoomBehind(context)
          ? ElevatedButton.icon(
              onPressed: onPrevious,
              focusNode: previousFocusNode,
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              icon: const Icon(Icons.arrow_back),
              label: Text(l10n.previous),
            )
          : OutlinedButton.icon(
              onPressed: onPrevious,
              focusNode: previousFocusNode,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              icon: const Icon(Icons.arrow_back),
              label: Text(l10n.previous),
            ),
    );
    final next = FocusTraversalOrder(
      order: const NumericFocusOrder(6),
      child: ElevatedButton.icon(
        onPressed: onNext,
        focusNode: nextFocusNode,
        style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        icon: const Icon(Icons.arrow_forward),
        label: Text(l10n.next),
      ),
    );
    return bp.isXs
        ? Column(spacing: 16, children: [previous, next])
        : Row(
            spacing: 16,
            children: [
              Expanded(child: previous),
              Expanded(child: next),
            ],
          );
  }
}
