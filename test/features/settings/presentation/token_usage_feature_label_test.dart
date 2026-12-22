import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/settings/presentation/token_usage_feature_label.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final es = lookupAppLocalizations(const Locale('es'));

  group('tokenUsageFeatureLabel', () {
    test('no recorded production feature renders as Unknown', () {
      for (final feature in kRecordedLlmFeatureIds) {
        final label = tokenUsageFeatureLabel(feature, en);
        expect(label, isNotEmpty, reason: feature);
        expect(label, isNot(en.unknown), reason: feature);
      }
    });

    test('the features listed in #1875 get distinct labels', () {
      const listed = [
        'mentor',
        'evaluation',
        'pdf_ingestion',
        'flashcard_generation',
        'concept_map_generation',
        'planner_advisor_plan_generation',
      ];
      final labels = listed.map((f) => tokenUsageFeatureLabel(f, en)).toList();
      expect(labels.toSet(), hasLength(listed.length));
    });

    test('unknown future feature falls back to the raw id', () {
      expect(
        tokenUsageFeatureLabel('brand_new_feature', en),
        'brand_new_feature',
      );
    });

    test('fallback-suffixed id stays identifiable', () {
      expect(
        tokenUsageFeatureLabel('teaching (fallback)', en),
        'teaching (fallback)',
      );
    });

    test('known groups keep their localized labels', () {
      expect(tokenUsageFeatureLabel('transcription', en), en.featureLabelIngestion);
      expect(tokenUsageFeatureLabel('general', en), en.featureLabelGeneral);
      expect(tokenUsageFeatureLabel('mentor', en), en.mentor);
      expect(tokenUsageFeatureLabel('flashcard_generation', en), en.flashcards);
      expect(tokenUsageFeatureLabel('pdf_ingestion', en), en.prepCategoryPdfIngestion);
      // Spanish locale is honoured for the mapped ids...
      expect(tokenUsageFeatureLabel('flashcard_generation', es), es.flashcards);
      expect(es.flashcards, isNot(en.flashcards));
      // ...while the raw fallback is locale-independent.
      expect(tokenUsageFeatureLabel('concept_map_generation', es), 'concept_map_generation');
    });
  });
}
