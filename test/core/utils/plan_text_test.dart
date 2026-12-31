import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/plan_text.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'package:studyking/l10n/generated/app_localizations_es.dart';

void main() {
  final en = AppLocalizationsEn();
  final es = AppLocalizationsEs();

  /// Every token the plan/roadmap writers can persist.
  List<String> allTokens() => [
        PlanText.weekNumber(2),
        PlanText.milestoneForWeek(2),
        PlanText.syllabusTopics(3),
        PlanText.masteryRequirement(),
        PlanText.planRestAndReview(),
        PlanText.planFocusRestAndReview(),
        PlanText.planGeneralReview(),
        PlanText.planFocusWeakAreas(),
        PlanText.planPracticeAndReview(),
        PlanText.planHighMastery(),
        PlanText.planGoodProgress(),
        PlanText.planDeveloping(),
        PlanText.planAtRisk(),
        PlanText.planNeedsAttention(),
        PlanText.planAccuracyLow(),
        PlanText.planReviewOverdue(),
        PlanText.planStreakLow(),
        PlanText.planPrerequisite(),
        PlanText.planBlocksDownstream(2),
        PlanText.planNewSyllabusTopic(),
        PlanText.planPartOfSyllabusGoal(),
        PlanText.planRequiredForDependent(),
        PlanText.planWeakPerformance(),
        PlanText.planHighForgettingRisk(),
      ];

  group('PlanText', () {
    test('every token resolves under en and es without leaking the marker',
        () {
      final tokens = allTokens();
      expect(tokens.toSet().length, PlanTextKey.values.length,
          reason: 'one factory per PlanTextKey');
      for (final token in tokens) {
        expect(PlanText.containsDescriptor(token), isTrue);
        for (final l10n in [en, es]) {
          final resolved = PlanText.resolve(token, l10n);
          expect(resolved, isNotEmpty, reason: token);
          expect(resolved, isNot(contains(PlanText.marker)), reason: token);
        }
      }
    });

    test('the same token renders in the locale of the resolving l10n', () {
      final token = PlanText.weekNumber(1);
      expect(PlanText.resolve(token, en), en.weekNumber(1));
      expect(PlanText.resolve(token, es), es.weekNumber(1));
      expect(PlanText.resolve(token, es), contains('Semana'));

      final rest = PlanText.planRestAndReview();
      expect(PlanText.resolve(rest, en), 'Rest and review');
      expect(PlanText.resolve(rest, es), contains('repaso'));
    });

    test('legacy plain strings pass through unchanged', () {
      expect(PlanText.resolve('Week 1', en), 'Week 1');
      expect(PlanText.resolve('Semana 1', es), 'Semana 1');
      expect(PlanText.resolve('Study: Algebra', en), 'Study: Algebra');
      expect(PlanText.resolve(null, en), '');
      expect(PlanText.resolve('', es), '');
      expect(PlanText.containsDescriptor('Week 1'), isFalse);
      expect(PlanText.containsDescriptor(null), isFalse);
    });

    test('a token embedded in plain text keeps the surrounding text', () {
      final stored =
          'Math: ${PlanText.focusLabel(isEmpty: false, weakRatio: 0.8)}';
      expect(PlanText.resolve(stored, es), 'Math: ${es.planFocusWeakAreas}');
      expect(PlanText.resolve(stored, en), 'Math: ${en.planFocusWeakAreas}');
    });

    test('unknown keys and malformed tokens are left untouched', () {
      expect(PlanText.resolve('@plan:notAKey', en), '@plan:notAKey');
      expect(PlanText.resolve('@plan:', en), '@plan:');
      expect(PlanText.resolve('@plan:weekNumber:', en), '@plan:weekNumber:');
    });

    test('recommendationReason mirrors the old accuracy ladder', () {
      expect(PlanText.recommendationReason(accuracy: 0.95, reviewUrgency: 0),
          PlanText.planHighMastery());
      expect(PlanText.recommendationReason(accuracy: 0.85, reviewUrgency: 0),
          PlanText.planGoodProgress());
      expect(PlanText.recommendationReason(accuracy: 0.7, reviewUrgency: 0),
          PlanText.planDeveloping());
      expect(PlanText.recommendationReason(accuracy: 0.5, reviewUrgency: 0.8),
          PlanText.planAtRisk());
      expect(PlanText.recommendationReason(accuracy: 0.5, reviewUrgency: 0.5),
          PlanText.planNeedsAttention());
    });

    test('recommendationReason puts an overdue review first (#1703)', () {
      expect(PlanText.recommendationReason(accuracy: 0.85, reviewUrgency: 0.9),
          PlanText.planAtRisk());
      expect(PlanText.recommendationReason(accuracy: 0.95, reviewUrgency: 0.9),
          PlanText.planAtRisk());
    });

    test('focusLabel mirrors the old weak-ratio ladder', () {
      expect(PlanText.focusLabel(isEmpty: true, weakRatio: 0),
          PlanText.planGeneralReview());
      expect(PlanText.focusLabel(isEmpty: false, weakRatio: 0.8),
          PlanText.planFocusWeakAreas());
      expect(PlanText.focusLabel(isEmpty: false, weakRatio: 0.3),
          PlanText.planPracticeAndReview());
    });
  });
}
