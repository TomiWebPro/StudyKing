import '../services/llm/llm_provider_profile.dart';
export '../services/llm/llm_provider_profile.dart' show openCodeGoCuratedModels;
import '../../l10n/generated/app_localizations.dart';

String defaultModelForProvider(LlmProvider provider) =>
    provider.profile.defaultModel;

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
