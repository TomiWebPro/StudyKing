import '../services/llm/llm_chat_service.dart' show LlmProvider;
import '../../l10n/generated/app_localizations.dart';

/// OpenRouter default model ids, kept in one place so a retired upstream id
/// is fixed once instead of per call site (#1670). These must exist in the
/// live OpenRouter catalogue (https://openrouter.ai/api/v1/models).
const String openRouterDefaultModel = 'google/gemini-3.5-flash';

/// Cheap OpenRouter model for classification/background work.
const String openRouterCheapModel = 'google/gemma-3-4b-it';

/// Image-capable OpenRouter model used as the multimodal fallback
/// (transcription/OCR, rich-answer grading).
const String openRouterMultimodalModel = 'google/gemini-2.5-flash-lite';

String defaultModelForProvider(LlmProvider provider) {
  switch (provider) {
    case LlmProvider.openRouter:
      // OpenRouter only serves namespaced `author/model` ids (#581).
      return openRouterDefaultModel;
    case LlmProvider.ollama:
      return 'llama3';
    case LlmProvider.openAI:
      return 'gpt-4o-mini';
    case LlmProvider.custom:
      return 'gpt-4o-mini';
  }
}

String evaluationPromptTemplate({
  required AppLocalizations l10n,
  required String subjectId,
  required String topicTitle,
  required String question,
  required String studentAnswer,
  String explanationKey = 'explanation',
  String partialCreditKey = 'partialCredit',
  String conceptBreakdownKey = 'conceptBreakdown',
}) {
  final intro = l10n.evaluateStudentAnswerIntro(
    subjectId, topicTitle, question, studentAnswer,
  );
  return '$intro\n'
      '{\n'
      '  "score": ${l10n.evalScoreDesc},\n'
      '  "$explanationKey": "${l10n.evalExplanationDesc}",\n'
      '  "$partialCreditKey": ${l10n.evalPartialCreditDesc},\n'
      '  "$conceptBreakdownKey": {${l10n.evalConceptBreakdownDesc}},\n'
      '  "correctAnswer": "${l10n.evalCorrectAnswerDesc}",\n'
      '  "type": "${l10n.evalTypeDesc}",\n'
      '  "options": [${l10n.evalOptionsDesc}]\n'
      '}';
}
