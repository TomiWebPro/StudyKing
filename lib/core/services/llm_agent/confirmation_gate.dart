import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';

import 'agent_tool.dart';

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
/// 3. [consume] is called with the student-confirmed arguments and the token;
///    it returns `true` only when the token is known, unexpired, unused and
///    bound to the same arguments.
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

  /// Consumes [token] if it matches [args] exactly, has not expired and has not
  /// been used before. A token is single-use; a mismatched token is discarded
  /// so an edited proposal can never be applied with an earlier token.
  bool consume(String token, Map<String, dynamic> args) {
    final pending = _pending.remove(token);
    if (pending == null) {
      _logger.w('Confirmation token is unknown or already used');
      return false;
    }
    if (_clock.now().difference(pending.createdAt) > ttl) {
      _logger.w('Confirmation token expired');
      return false;
    }
    if (pending.fingerprint != fingerprint(args)) {
      _logger.w(
        'Confirmation token does not match the proposed arguments; '
        'refusing to apply the edited request',
      );
      return false;
    }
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
      // agent_tool.dart). A numeric string that is already spelled
      // canonically denotes the number it spells, with the same tolerance
      // granted to 40 vs 40.0 below, so re-sending the displayed proposal
      // with string-encoded numbers still confirms. Non-canonical spellings
      // ("1.10", "007", "1e3") stay strings: collapsing them onto their
      // parsed value would make distinct argument sets fingerprint
      // identically and let a token proposed for one confirm the other
      // (#2218).
      final numeric = LlmNum.tryNum(trimmed);
      if (numeric != null && _canonicalSpelling(numeric) == trimmed) {
        return _canonicalNumber(numeric);
      }
      return trimmed;
    }
    if (value is num) {
      // JSON cannot encode NaN/Infinity, so fingerprint their spelling
      // instead of letting jsonEncode throw from propose() (#2218).
      if (!value.isFinite) return value.toString();
      return _canonicalNumber(value);
    }
    return value;
  }

  /// Treat 40 and 40.0 as the same proposal: models routinely switch between
  /// integer and decimal JSON representations of the same number.
  static num _canonicalNumber(num value) =>
      value % 1 == 0 ? value.toInt() : value.toDouble();

  /// The one string form a number is allowed to be coerced from.
  static String _canonicalSpelling(num value) =>
      _canonicalNumber(value).toString();

  void _prune() {
    final now = _clock.now();
    _pending.removeWhere(
      (_, pending) => now.difference(pending.createdAt) > ttl,
    );
    while (_pending.length > maxPending) {
      _pending.remove(_pending.keys.first);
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
