import '../services/llm/llm_chat_service.dart' show LlmProvider;
import '../../l10n/generated/app_localizations.dart';

/// Curated fallback list of OpenCode Go chat models when live discovery has not
/// loaded yet or is unavailable offline.
const List<String> openCodeGoCuratedModels = [
  'kimi-k3',
  'kimi-k3.1-pro',
  'glm-5.3',
  'glm-5.3-flash',
  'glm-5.4',
  'deepseek-v4.1-flash',
  'deepseek-v4-pro',
  'claude-haiku-5-5',
  'gpt-6-luna',
  'gpt-5.6-luna',
  'gemini-4-argon',
  'grok-4.7',
  'minimax-m4',
  'minimax-m3.1-flash',
  'qwen4-max',
  'qwen3.8-flash',
  'hy4',
  'hy4-flash',
  'step-5',
  'iceman-contributor-free',
  'subq-savant-1.4-free',
];

String defaultModelForProvider(LlmProvider provider) {
  switch (provider) {
    case LlmProvider.openRouter:
      return 'gemini-2.0-flash';
    case LlmProvider.ollama:
      return 'llama3';
    case LlmProvider.openAI:
      return 'gpt-4o-mini';
    case LlmProvider.openCodeGo:
      return 'kimi-k3';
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
