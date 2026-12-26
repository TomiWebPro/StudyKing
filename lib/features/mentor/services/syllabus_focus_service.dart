import 'dart:async';

import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';

/// Persistence boundary for the explicit syllabus focus.
///
/// The production implementation stores the focus in the Hive settings box,
/// so a focus the student set "for the next 2 weeks" survives a restart
/// (#4054); tests inject an in-memory store instead of depending on Hive.
abstract class SyllabusFocusStore {
  /// The last persisted record, or null when none is stored (or it is
  /// unreadable).
  Map<String, dynamic>? read();

  /// Persists [value]; returns false when the write failed.
  Future<bool> write(Map<String, dynamic> value);

  /// Removes the persisted record; returns false when the clear failed.
  Future<bool> clear();
}

/// [SyllabusFocusStore] backed by the Hive settings box.
class SettingsSyllabusFocusStore implements SyllabusFocusStore {
  const SettingsSyllabusFocusStore();

  @override
  Map<String, dynamic>? read() => SettingsService.getSyllabusFocus();

  @override
  Future<bool> write(Map<String, dynamic> value) =>
      SettingsService.setSyllabusFocus(value);

  @override
  Future<bool> clear() => SettingsService.clearSyllabusFocus();
}

/// Holds the student's explicitly-set active syllabus focus so that the
/// mentor agent can remember which syllabus the student last asked to
/// focus on — overriding the implicit resolution in
/// [MentorContextBuilder._buildSyllabusContext].
///
/// Vision Next-Term §3.1 (`scenario_multisubject_juggling` Step 3):
/// > "Student says 'Switch my focus to Math for the next 2 weeks' — the
/// > mentor should adjust the plan's pacing for Math."
///
/// The [SwitchSyllabusFocusTool] writes to this service; the
/// [MentorContextBuilder] reads it. Both receive the same instance via the
/// Riverpod [syllabusFocusServiceProvider], so a focus set mid-conversation
/// is visible to the next `buildContextPrompt()` call.
///
/// The focus is persisted through [SyllabusFocusStore] (the Hive settings box
/// in production) and lazily re-hydrated on first use, so it also survives an
/// app restart (#4054).
class SyllabusFocusService {
  static final Logger _logger = const Logger('SyllabusFocusService');

  /// Sane upper bound for a temporary focus duration, matching the
  /// planner's plan-duration cap (`clamp(1, 365)`). LLM-supplied `days`
  /// are untrusted and must never produce an absurd expiry.
  static const int maxFocusDays = 365;

  final Clock _clock;
  final SyllabusFocusStore _store;

  SyllabusFocusService({Clock? clock, SyllabusFocusStore? store})
      : _clock = clock ?? SystemClock(),
        _store = store ?? const SettingsSyllabusFocusStore();

  String? _subjectId;
  String? _subjectTitle;
  int? _days;
  DateTime? _expiresAt;

  /// Whether the persisted record has been read into the fields. Hydration is
  /// lazy (first use) and one-shot: a malformed record is logged and ignored
  /// instead of crashing the mentor, and a later [setFocus]/[clearFocus] is
  /// authoritative over the store.
  bool _hydrated = false;

  void _hydrateIfNeeded() {
    if (_hydrated) return;
    _hydrated = true;
    final raw = _store.read();
    if (raw == null) return;
    final subjectId = raw['subjectId'];
    if (subjectId is! String || subjectId.isEmpty) {
      _logger.w(
        'Ignoring persisted syllabus focus without a valid subjectId: $raw',
      );
      return;
    }
    _subjectId = subjectId;
    final subjectTitle = raw['subjectTitle'];
    _subjectTitle =
        subjectTitle is String && subjectTitle.isNotEmpty ? subjectTitle : null;
    final days = raw['days'];
    _days = days is int && days >= 1 ? days : null;
    final expiresAt = raw['expiresAt'];
    if (expiresAt is String) {
      _expiresAt = DateTime.tryParse(expiresAt);
      if (_expiresAt == null) {
        _logger.w('Unparsable persisted syllabus focus expiry: $expiresAt');
      }
    }
  }

  /// Treat an expired focus as cleared (#1048): a focus set "for N days"
  /// must stop applying after N days instead of becoming permanent for
  /// the session. Clearing is lazy — it runs on every read so callers
  /// ([MentorContextBuilder], review tools) never see a stale focus.
  void _clearIfExpired() {
    _hydrateIfNeeded();
    final expiresAt = _expiresAt;
    if (expiresAt == null) return;
    if (_clock.now().isBefore(expiresAt)) return;
    _logger.w(
      'Syllabus focus "$_subjectId" expired at $expiresAt; clearing it',
    );
    clearFocus();
  }

  /// The currently focused subjectId, or null when none has been set
  /// (or the set focus has expired).
  String? get subjectId {
    _clearIfExpired();
    return _subjectId;
  }

  /// The human-readable title of the focused subject, if provided.
  String? get subjectTitle {
    _clearIfExpired();
    return _subjectTitle;
  }

  /// Optional focus duration in days (e.g. 14 for "next 2 weeks"),
  /// clamped to [maxFocusDays]. Null means indefinite until the
  /// student changes it.
  int? get days {
    _clearIfExpired();
    return _days;
  }

  /// When the current focus expires, or null for an indefinite focus
  /// (or when no focus is set / it has expired).
  DateTime? get expiresAt {
    _clearIfExpired();
    return _expiresAt;
  }

  /// Whether a focus has been explicitly set and has not expired.
  bool get hasFocus {
    _clearIfExpired();
    return _subjectId != null && _subjectId!.isNotEmpty;
  }

  /// Set the active syllabus focus.
  ///
  /// [subjectId] must match a [SyllabusGoal.subjectId] from the student's
  /// plan so that [MentorContextBuilder] can resolve the matching goal.
  /// When [days] is given, the focus expires that many days from now
  /// (clamped to [maxFocusDays]); when omitted it is indefinite until
  /// the student changes it.
  void setFocus(String subjectId, {String? subjectTitle, int? days}) {
    _hydrateIfNeeded();
    if (subjectId.isEmpty) {
      _logger.w('setFocus called with empty subjectId');
      return;
    }
    final effectiveDays = days == null
        ? null
        : (days < 1
            ? 1
            : (days > maxFocusDays ? maxFocusDays : days));
    if (days != null && effectiveDays != days) {
      _logger.w(
        'setFocus clamped days $days to $effectiveDays (max $maxFocusDays)',
      );
    }
    _subjectId = subjectId;
    _subjectTitle = subjectTitle;
    _days = effectiveDays;
    _expiresAt = effectiveDays == null
        ? null
        : _clock.now().add(Duration(days: effectiveDays));
    _persist();
  }

  /// Clear the explicit focus, returning to implicit resolution.
  void clearFocus() {
    _hydrated = true;
    _subjectId = null;
    _subjectTitle = null;
    _days = null;
    _expiresAt = null;
    unawaited(_clearPersisted());
  }

  void _persist() {
    final subjectId = _subjectId;
    if (subjectId == null) return;
    final record = <String, dynamic>{
      'subjectId': subjectId,
      if (_subjectTitle != null) 'subjectTitle': _subjectTitle,
      if (_days != null) 'days': _days,
      if (_expiresAt != null) 'expiresAt': _expiresAt!.toIso8601String(),
    };
    unawaited(_store.write(record).then((saved) {
      if (!saved) {
        _logger.w('Failed to persist syllabus focus "$subjectId"');
      }
    }));
  }

  Future<void> _clearPersisted() async {
    if (!await _store.clear()) {
      _logger.w('Failed to clear persisted syllabus focus');
    }
  }
}
