import 'package:studyking/l10n/generated/app_localizations.dart';

/// Feature ids written into LLM usage records by production call sites (the
/// `feature:` argument passed to the LLM service / usage meter).
///
/// Kept next to [tokenUsageFeatureLabel] so the token-usage summary test can
/// enumerate every recorded feature and assert none renders as "Unknown"
/// (#1875/#2437). When a call site starts recording a new id, add it here.
const List<String> kRecordedLlmFeatureIds = [
  'agent',
  'background',
  'chart_reconstruction',
  'concept_map_generation',
  'content_classification',
  'content_summarization',
  'conversation_memory_compression',
  'embeddings',
  'evaluation',
  'flashcard_generation',
  'general',
  'lesson_agent',
  'lesson_prep',
  'long_term_memory_summary',
  'mastery_refresh',
  'mentor',
  'mentor_planning_intent',
  'ocr_extraction',
  'pdf_ingestion',
  'planner_advisor_plan_adaptation',
  'planner_advisor_plan_generation',
  'question_generation',
  'question_variants',
  'slide_deck_chapter',
  'slide_deck_structure',
  'study_guide_generation',
  'teaching',
  'teaching_evaluation',
  'teaching_explanation',
  'teaching_image_analysis',
  'teaching_lesson_plan',
  'teaching_lesson_recap',
  'teaching_summary',
  'transcription',
  'tutor_quick_guide',
];

/// Student-facing label for an LLM usage `feature` id.
///
/// Known groups keep their localized names. Every other id falls back to the
/// raw id: production records many feature ids and merging them all into one
/// "Unknown" row hides where the student's tokens went (#1875/#2437).
String tokenUsageFeatureLabel(String feature, AppLocalizations l10n) {
  switch (feature) {
    case 'ocr_extraction':
    case 'transcription':
    case 'content_classification':
    case 'content_summarization':
    case 'question_generation':
      return l10n.featureLabelIngestion;
    case 'general':
      return l10n.featureLabelGeneral;
    case 'mentor':
      return l10n.mentor;
    case 'flashcard_generation':
      return l10n.flashcards;
    // Preparation features already have localized category names.
    case 'pdf_ingestion':
      return l10n.prepCategoryPdfIngestion;
    case 'question_variants':
      return l10n.prepCategoryQuestionVariants;
    case 'lesson_prep':
      return l10n.prepCategoryLessonPrep;
    case 'embeddings':
      return l10n.prepCategoryEmbeddings;
    case 'background':
      return l10n.prepCategoryBackground;
    default:
      return feature;
  }
}
