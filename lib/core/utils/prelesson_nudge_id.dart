/// Canonical identity for pre-lesson reminder nudges (#3753).
///
/// The nudge id is the only lesson-specific field that travels from the
/// trigger service through the scheduler into persistence, so the lesson
/// discriminator is encoded here once and parsed by every consumer instead
/// of each site re-deriving it from an ad-hoc string layout.
class PreLessonNudgeId {
  PreLessonNudgeId._();

  static const String prefix = 'proactive_prelesson_';

  /// Mints the id of the pre-lesson nudge for [lessonId] at [at].
  static String build(String lessonId, DateTime at) =>
      '$prefix${lessonId}_${at.millisecondsSinceEpoch}';

  /// The lesson id encoded in [nudgeId], or null when [nudgeId] is not a
  /// pre-lesson nudge id.
  ///
  /// Lesson ids may themselves contain underscores, so only the trailing
  /// millisecond stamp is stripped.
  static String? lessonIdOf(String nudgeId) {
    if (!nudgeId.startsWith(prefix)) return null;
    final rest = nudgeId.substring(prefix.length);
    final separator = rest.lastIndexOf('_');
    if (separator <= 0) return null;
    if (int.tryParse(rest.substring(separator + 1)) == null) return null;
    return rest.substring(0, separator);
  }
}
