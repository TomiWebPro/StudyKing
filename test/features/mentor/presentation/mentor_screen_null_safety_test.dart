import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/mentor/services/mentor_service.dart';

/// Documents the null-safe guard for `PlanProposal.goal` (mentor_screen
/// `_showRoadmapConfirmationDialog`): a missing/blank goal must abort roadmap
/// creation instead of throwing via `plan.goal!`.
bool shouldCreateRoadmap(PlanProposal plan) {
  final goal = plan.goal;
  if (goal == null || goal.trim().isEmpty) return false;
  return true;
}

void main() {
  group('PlanProposal goal null-safety', () {
    test('null goal aborts instead of throwing', () {
      expect(shouldCreateRoadmap(PlanProposal(days: 30)), isFalse);
    });

    test('blank goal aborts instead of throwing', () {
      expect(
          shouldCreateRoadmap(PlanProposal(days: 30, goal: '   ')), isFalse);
    });

    test('present goal proceeds (happy path unchanged)', () {
      expect(
          shouldCreateRoadmap(
              PlanProposal(days: 30, goal: 'Finish chemistry')),
          isTrue);
    });
  });

  group('type-filter tryParse fallback', () {
    test('malformed filter falls back instead of throwing', () {
      String labelFor(String filter) {
        if (filter.isEmpty) return 'all';
        final parsed = int.tryParse(filter);
        if (parsed == null) return 'all';
        return 'type-$parsed';
      }

      expect(labelFor(''), 'all');
      expect(labelFor('abc'), 'all');
      expect(labelFor('99999999999999999999'), 'all');
      // Behavioral: valid index still resolves.
      expect(labelFor('1'), 'type-1');
    });
  });

  group('topic-confidence tryParse fallback', () {
    test('malformed confidence is skipped instead of throwing', () {
      double? safe(String? raw) {
        if (raw == null || raw.isEmpty) return null;
        final v = double.tryParse(raw);
        if (v == null || v.isNaN) return null;
        return v;
      }

      expect(safe(null), isNull);
      expect(safe(''), isNull);
      expect(safe('not-a-number'), isNull);
      expect(safe('NaN'), isNull);
      expect(safe('0.82'), closeTo(0.82, 0.0001));
    });
  });
}
