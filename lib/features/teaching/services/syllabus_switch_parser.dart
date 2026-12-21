import 'package:studyking/core/utils/string_extensions.dart';

/// Result of attempting to parse a syllabus-switch intent from a user message.
class SyllabusSwitchResult {
  final bool matched;

  /// The requested syllabus title, or `null` when the student asked to view
  /// all syllabi (e.g. `/syllabus all`).
  final String? syllabusTitle;

  const SyllabusSwitchResult({required this.matched, this.syllabusTitle});
}

/// Only explicit UI commands have a local grammar. Free-form requests go
/// through the same structured model decision as all other tutor intents.
class SyllabusSwitchParser {
  SyllabusSwitchParser._();

  static SyllabusSwitchResult parse(
    String message, {
    required List<String> availableTitles,
  }) {
    final command = RegExp(
      r'^/(?:switchsyllabus|syllabus)(?:[\s:]+(.*))?$',
    ).firstMatch(message.normalized);
    if (command == null) return const SyllabusSwitchResult(matched: false);
    final target = command.group(1)?.trim() ?? '';
    if (const {'', 'all', 'all syllabi', '*'}.contains(target)) {
      return const SyllabusSwitchResult(matched: true);
    }
    final matches = availableTitles.where((name) => name.normalized == target);
    if (matches.length != 1) return const SyllabusSwitchResult(matched: false);
    return SyllabusSwitchResult(matched: true, syllabusTitle: matches.single);
  }
}
