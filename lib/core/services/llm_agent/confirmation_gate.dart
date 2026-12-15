import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';

/// Single-use, argument-bound confirmation tokens for agent tools that mutate a
/// student's commitments.
///
/// Vision contract (`agent_must_read.md` §Mentor):
/// > "This mode should NOT silently alter schedules or commitments without
/// > explicit user confirmation when important changes are involved."
///
/// A tool that changes an existing plan must not commit on the first call. The
/// flow is:
///
/// 1. [propose] records the exact request and returns a one-time token.
/// 2. The model shows the proposal to the student and asks them to confirm.
/// 3. The student taps Confirm in the app UI, which calls [confirm].
/// 4. [consume] is called with the student-confirmed arguments and the token;
///    it returns `true` only when the token is known, unexpired, unused,
///    bound to the same arguments AND previously confirmed via [confirm].
///
/// Step 3 is the enforcement point: a token echoed back by the model in the
/// same agent turn was never confirmed by the student, so [consume] refuses
/// it and nothing is committed. Model tool calls must never invoke [confirm];
/// only the presentation layer calls it in response to a real user gesture.
///
/// Tokens are bounded and short-lived so a chatty model cannot grow the store
/// without limit. This mirrors the flow implemented by `ScheduleLessonTool`.
class ConfirmationGate {
  static final Logger _logger = const Logger('ConfirmationGate');

  /// Pending proposals older than this are rejected.
  final Duration ttl;

  /// Upper bound on pending proposals; the oldest is evicted first.
  final int maxPending;

  final Clock _clock;
  final Uuid _uuid;
  final Map<String, _PendingConfirmation> _pending = {};

  /// Tokens the student explicitly confirmed through the app UI (see
  /// [confirm]). A token echoed by the model alone is never in this set, so
  /// the same-turn self-confirmation bypass cannot commit anything.
  final Set<String> _userConfirmed = {};

  ConfirmationGate({
    this.ttl = const Duration(minutes: 15),
    this.maxPending = 32,
    Clock? clock,
    Uuid? uuid,
  })  : _clock = clock ?? SystemClock(),
        _uuid = uuid ?? const Uuid();

  /// Records [args] as the exact proposal the student must confirm and returns
  /// a one-time token.
  String propose(Map<String, dynamic> args) {
    final token = _uuid.v4();
    _pending[token] = _PendingConfirmation(
      fingerprint: fingerprint(args),
      createdAt: _clock.now(),
    );
    _prune();
    return token;
  }

  /// Records an explicit student confirmation performed OUTSIDE the agent
  /// loop (a UI tap on the proposal card). Returns `true` when [token] names
  /// a live pending proposal and marks it as student-confirmed. Model tool
  /// calls must never invoke this; only the presentation layer calls it in
  /// response to a real user gesture.
  bool confirm(String token) {
    if (!_pending.containsKey(token)) {
      _logger.w('Confirmation attempt for unknown or expired token');
      return false;
    }
    _userConfirmed.add(token);
    return true;
  }

  /// Whether [token] has been confirmed by the student through the UI.
  bool isUserConfirmed(String token) => _userConfirmed.contains(token);

  /// Consumes [token] if it matches [args] exactly, has not expired, has not
  /// been used before AND was confirmed by the student via [confirm]. A token
  /// is single-use; a mismatched token is discarded so an edited proposal can
  /// never be applied with an earlier token. An unconfirmed token is kept so
  /// a later UI confirmation plus retry can still proceed.
  bool consume(String token, Map<String, dynamic> args) {
    final pending = _pending[token];
    if (pending == null) {
      _logger.w('Confirmation token is unknown or already used');
      return false;
    }
    if (_clock.now().difference(pending.createdAt) > ttl) {
      _pending.remove(token);
      _userConfirmed.remove(token);
      _logger.w('Confirmation token expired');
      return false;
    }
    if (pending.fingerprint != fingerprint(args)) {
      _logger.w(
        'Confirmation token does not match the proposed arguments; '
        'refusing to apply the edited request',
      );
      _pending.remove(token);
      _userConfirmed.remove(token);
      return false;
    }
    if (!_userConfirmed.contains(token)) {
      _logger.w(
        'Confirmation token was never confirmed by the student in the UI; '
        'refusing to apply the model-echoed token',
      );
      return false;
    }
    _pending.remove(token);
    _userConfirmed.remove(token);
    return true;
  }

  /// Canonical, order-independent fingerprint of [args] with
  /// `confirmationToken` removed (the token is never part of the proposal).
  static String fingerprint(Map<String, dynamic> args) {
    final withoutToken = Map<String, dynamic>.from(args)
      ..remove('confirmationToken');
    return jsonEncode(_canonical(withoutToken));
  }

  static Object? _canonical(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((k) => k.toString()).toList()..sort();
      return {
        for (final key in keys) key: _canonical(value[key]),
      };
    }
    if (value is List) {
      return value.map(_canonical).toList();
    }
    if (value is String) {
      final trimmed = value.trim();
      // Models routinely emit numbers as strings ("40" instead of 40; see
      // agent_tool.dart). Treat a numeric string as the number it denotes,
      // with the same tolerance granted to 40 vs 40.0 below, so re-sending
      // the displayed proposal with string-encoded numbers still confirms.
      final numeric = num.tryParse(trimmed);
      if (numeric != null) {
        return numeric % 1 == 0 ? numeric.toInt() : numeric.toDouble();
      }
      return trimmed;
    }
    // Treat 40 and 40.0 as the same proposal: models routinely switch between
    // integer and decimal JSON representations of the same number.
    if (value is num) {
      return value % 1 == 0 ? value.toInt() : value.toDouble();
    }
    return value;
  }

  void _prune() {
    final now = _clock.now();
    _pending.removeWhere(
      (_, pending) => now.difference(pending.createdAt) > ttl,
    );
    _userConfirmed.removeWhere((token) => !_pending.containsKey(token));
    while (_pending.length > maxPending) {
      final evicted = _pending.keys.first;
      _pending.remove(evicted);
      _userConfirmed.remove(evicted);
    }
  }
}

class _PendingConfirmation {
  final String fingerprint;
  final DateTime createdAt;

  const _PendingConfirmation({
    required this.fingerprint,
    required this.createdAt,
  });
}
