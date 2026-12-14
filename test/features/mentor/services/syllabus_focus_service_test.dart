import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/mentor/services/syllabus_focus_service.dart';

void main() {
  test(
    'changing focus replaces the title and duration of the prior subject',
    () {
      final service = SyllabusFocusService();
      expect(service.hasFocus, isFalse);
      service.setFocus('math', subjectTitle: 'Math', days: 14);
      expect(service.hasFocus, isTrue);
      expect(service.subjectTitle, 'Math');
      expect(service.days, 14);

      service.setFocus('history');
      expect(service.subjectId, 'history');
      expect(service.subjectTitle, isNull);
      expect(service.days, isNull);
    },
  );

  test(
    'empty subject preserves the current focus until explicitly cleared',
    () {
      final service = SyllabusFocusService()
        ..setFocus('math', subjectTitle: 'Math', days: 7)
        ..setFocus('', subjectTitle: 'Invalid', days: 1);
      expect(service.subjectId, 'math');
      expect(service.subjectTitle, 'Math');
      expect(service.days, 7);

      service.clearFocus();
      expect(service.hasFocus, isFalse);
      expect(service.subjectId, isNull);
      expect(service.subjectTitle, isNull);
      expect(service.days, isNull);
    },
  );
}
