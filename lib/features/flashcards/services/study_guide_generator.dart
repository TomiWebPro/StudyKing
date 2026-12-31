import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/untrusted_content.dart';
import 'package:studyking/core/utils/text_chunker.dart';
import 'package:studyking/features/flashcards/data/models/study_guide_model.dart';
import 'package:studyking/features/flashcards/data/repositories/study_guide_repository.dart';

class StudyGuideGenerator {
  static final Logger _logger = const Logger('StudyGuideGenerator');
  final LlmService _llmService;
  final StudyGuideRepository _repository;

  StudyGuideGenerator({
    required LlmService llmService,
    required StudyGuideRepository repository,
  })  : _llmService = llmService,
        _repository = repository;

  Future<Result<StudyGuide>> generateStudyGuide({
    required String content,
    required String sourceId,
    required String topicId,
    required String subjectId,
    required String topicTitle,
    required String modelId,
    String localeName = 'en',
    int maxContentChars = 8000,
  }) async {
    try {
      final chunks = chunkText(content, maxChars: maxContentChars);
      final windows = chunks.isEmpty ? const [''] : chunks;
      final systemPrompt = _buildSystemPrompt(localeName);

      // One LLM call per window so a long source is fully covered instead of
      // being truncated at its first [maxContentChars] characters.
      final parts = <String>[];
      for (var i = 0; i < windows.length; i++) {
        final prompt = _buildPrompt(
          windows[i],
          topicTitle,
          part: windows.length > 1 ? i + 1 : null,
          totalParts: windows.length,
        );

        final result = await _llmService.chat(
          message: prompt,
          modelId: modelId,
          systemPrompt: systemPrompt,
          feature: 'study_guide_generation',
        );

        if (result.isFailure) {
          _logger.w(
            'Study guide generation failed '
            '(part ${i + 1}/${windows.length}): ${result.error}',
          );
          return Result.failure(result.error ?? 'Failed to generate the study guide');
        }

        final partContent = result.data!.trim();
        if (partContent.isEmpty) {
          return Result.failure('Empty study guide response');
        }
        parts.add(partContent);
      }

      final guideContent = parts.join('\n\n---\n\n');

      final guide = StudyGuide(
        id: IdGenerator.generate('sg'),
        sourceId: sourceId,
        topicId: topicId,
        subjectId: subjectId,
        // Data-only title: the UI renders it under a localized section header.
        title: topicTitle,
        content: guideContent,
        createdAt: DateTime.now(),
        // #2529: mark LLM-created guides as AI-generated and unvalidated
        // until a human/validator reviews them (vision_next_term.md §4.3).
        generatedBy: GeneratedBy.ai,
      );

      final saveResult = await _repository.create(guide);
      if (saveResult.isFailure) {
        _logger.w('Failed to save study guide: ${saveResult.error}');
        return Result.failure(saveResult.error ?? 'Failed to save the study guide');
      }

      _logger.d('Generated study guide for source $sourceId');
      return Result.success(guide);
    } catch (e) {
      _logger.w('Study guide generation failed', e);
      return Result.failure(e.toString());
    }
  }

  String _buildPrompt(
    String content,
    String topicTitle, {
    int? part,
    int totalParts = 1,
  }) {
    final partLabel = part == null
        ? ''
        : '\nThis is part $part of $totalParts of a longer document; cover only this part.\n';

    return 'Create a condensed study guide for the following content on "$topicTitle".\n'
        '$partLabel\n'
        'Content:\n${untrustedContentBlock('source material', content)}\n\n'
        'The study guide should include:\n'
        '1. Key Concepts - bullet-point summary of the most important ideas\n'
        '2. Key Formulas/Equations - if applicable, list important formulas\n'
        '3. Key Terms & Definitions - important vocabulary\n'
        '4. Key Dates/Events - if applicable\n'
        '5. Common Mistakes to Avoid\n'
        '6. Quick Practice Questions - 3-5 self-test questions with answers\n\n'
        'Format as clean markdown. Be concise but comprehensive.';
  }

  String _buildSystemPrompt(String localeName) {
    return withUntrustedContentDirective(
        'You are an expert educator creating condensed study guides for exam preparation. '
        'Focus on the most testable, high-yield content. '
        'Return well-structured markdown. Respond in $localeName when possible.');
  }
}
