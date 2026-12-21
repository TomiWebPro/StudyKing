import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/teaching/services/syllabus_switch_parser.dart';

void main() {
  group('SyllabusSwitchParser', () {
    const available = ['Math', 'Science', 'English Literature'];

    test('matches explicit /syllabus command with a known title', () {
      final result = SyllabusSwitchParser.parse(
        '/syllabus Math',
        availableTitles: available,
      );
      expect(result.matched, isTrue);
      expect(result.syllabusTitle, 'Math');
    });

    test('matches /switchsyllabus command variant', () {
      final result = SyllabusSwitchParser.parse(
        '/switchsyllabus Science',
        availableTitles: available,
      );
      expect(result.matched, isTrue);
      expect(result.syllabusTitle, 'Science');
    });

    test('clears selection for /syllabus all', () {
      final result = SyllabusSwitchParser.parse(
        '/syllabus all',
        availableTitles: available,
      );
      expect(result.matched, isTrue);
      expect(result.syllabusTitle, isNull);
    });

    test('clears selection for bare /syllabus command', () {
      final result = SyllabusSwitchParser.parse(
        '/syllabus',
        availableTitles: available,
      );
      expect(result.matched, isTrue);
      expect(result.syllabusTitle, isNull);
    });

    test('does not match /syllabus with unknown title', () {
      final result = SyllabusSwitchParser.parse(
        '/syllabus Physics',
        availableTitles: available,
      );
      expect(result.matched, isFalse);
    });

    test('only commands may change focus without a model', () {
      for (final message in ['switch to Math', 'Math please', 'do not switch to Math',
        '/syllabus Math homework', '/syllabusMath']) {
        expect(SyllabusSwitchParser.parse(message, availableTitles: available).matched, isFalse);
      }
    });
  });
}
