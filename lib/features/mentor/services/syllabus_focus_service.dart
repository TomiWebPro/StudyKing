import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';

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
class SyllabusFocusService {
  static final Logger _logger = const Logger('SyllabusFocusService');

  /// Sane upper bound for a temporary focus duration, matching the
  /// planner's plan-duration cap (`clamp(1, 365)`). LLM-supplied `days`
  /// are untrusted and must never produce an absurd expiry.
  static const int maxFocusDays = 365;

  final Clock _clock;

  SyllabusFocusService({Clock? clock}) : _clock = clock ?? SystemClock();

  String? _subjectId;
  String? _subjectTitle;
  int? _days;
  DateTime? _expiresAt;

  /// Treat an expired focus as cleared (#1048): a focus set "for N days"
  /// must stop applying after N days instead of becoming permanent for
  /// the session. Clearing is lazy — it runs on every read so callers
  /// ([MentorContextBuilder], review tools) never see a stale focus.
  void _clearIfExpired() {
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
  }

  /// Clear the explicit focus, returning to implicit resolution.
  void clearFocus() {
    _subjectId = null;
    _subjectTitle = null;
    _days = null;
    _expiresAt = null;
  }
}
