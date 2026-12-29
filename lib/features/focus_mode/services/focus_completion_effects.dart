import 'dart:async';

import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/utils/logger.dart';

/// Root-scoped owner of the post-completion side effects (plan adherence,
/// badge unlocks) for timer sessions.
///
/// The shared timer service is root-scoped and keeps running when the Focus
/// tab is unmounted, but the screen's listener dies with it (issue #2197),
/// so side effects registered there are lost. This object registers its own
/// listener via [addOnSessionComplete] and is kept alive for the app
/// lifetime by a non-autoDispose provider, so a session that completes
/// while another tab is selected still records adherence and checks
/// badges. The register/unregister functions are injected so this class
/// does not depend on the sessions feature that owns the timer service;
/// the focus-mode provider (already wired to that service) passes its
/// add/remove tear-offs.
///
/// Every completed session id is handled at most once, so a duplicate
/// completion notification (or re-mounting the screen) can never record the
/// same session twice.
class FocusCompletionEffects {
  static final Logger _logger = const Logger('FocusCompletionEffects');

  final void Function(void Function(Session) callback)
      _removeOnSessionComplete;
  final Future<void> Function(Session session) _recordAdherence;
  final Future<void> Function() _checkBadges;
  final Set<String> _handledSessionIds = {};

  FocusCompletionEffects({
    required void Function(void Function(Session) callback)
        addOnSessionComplete,
    required void Function(void Function(Session) callback)
        removeOnSessionComplete,
    required Future<void> Function(Session session) recordAdherence,
    required Future<void> Function() checkBadges,
  })  : _removeOnSessionComplete = removeOnSessionComplete,
        _recordAdherence = recordAdherence,
        _checkBadges = checkBadges {
    addOnSessionComplete(_onSessionComplete);
  }

  void _onSessionComplete(Session session) {
    if (!_handledSessionIds.add(session.id)) return;
    unawaited(_runGuarded('plan adherence', () => _recordAdherence(session)));
    unawaited(_runGuarded('badge check', _checkBadges));
  }

  Future<void> _runGuarded(String what, Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      _logger.w('Focus completion side effect failed ($what)', e);
    }
  }

  /// Stops listening; called when the owning provider container is disposed
  /// (app shutdown or a test's ProviderScope teardown).
  void dispose() {
    _removeOnSessionComplete(_onSessionComplete);
  }
}
