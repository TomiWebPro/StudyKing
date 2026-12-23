import 'package:share_plus/share_plus.dart';

/// What the platform reported about a finished share-sheet interaction.
///
/// share_plus distinguishes three outcomes: the user picked a share target
/// ([shared]), closed the sheet without choosing anything ([dismissed]), or
/// the platform cannot report the user's action at all ([unavailable] -
/// common on web and desktop). Only [shared] may be presented as a
/// confirmed export; treating the other two as success made a dismissed
/// sheet look like a completed backup (#1334).
enum ShareOutcome { shared, dismissed, unavailable }

extension ShareResultOutcome on ShareResult {
  /// Maps the share_plus status onto the app's [ShareOutcome].
  ShareOutcome get outcome => switch (status) {
        ShareResultStatus.success => ShareOutcome.shared,
        ShareResultStatus.dismissed => ShareOutcome.dismissed,
        ShareResultStatus.unavailable => ShareOutcome.unavailable,
      };
}
