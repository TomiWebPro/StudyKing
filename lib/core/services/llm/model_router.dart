import 'package:flutter/foundation.dart';
import 'package:studyking/core/constants/llm_defaults.dart' show defaultModelForProvider;
import 'package:studyking/core/services/llm/llm_chat_service.dart' show LlmProvider;
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// The distinct kinds of AI work StudyKing performs. Each maps to a model
/// selection strategy via [ModelRouter].
enum LlmTaskType {
  tutor,
  mentor,
  classification,
  generation,
  summarization,
  evaluation,
  transcription,
  background;

  /// A representative feature string emitted by the corresponding consumer.
  /// Used by [LlmTaskType.fromFeature] to map usage records to a task type.
  String get featureHint {
    switch (this) {
      case LlmTaskType.tutor:
        return 'tutor';
      case LlmTaskType.mentor:
        return 'mentor';
      case LlmTaskType.classification:
        return 'content_classification';
      case LlmTaskType.generation:
        return 'question_generation';
      case LlmTaskType.summarization:
        return 'content_summarization';
      case LlmTaskType.evaluation:
        return 'teaching_evaluation';
      case LlmTaskType.transcription:
        return 'transcription';
      case LlmTaskType.background:
        return 'background';
    }
  }

  /// Exact-match registry from declared `feature` ids to task types (#1968).
  ///
  /// Routing must never branch on substrings of a feature string: `'ocr'`
  /// also appears inside unrelated ids, `'teaching'` inside strings that
  /// merely mention teaching, and so on. Instead every feature id emitted
  /// by a call site is declared here explicitly (the [featureHint] values
  /// plus the literal ids used across `lib/`); a call site that needs a new
  /// id registers it in this map rather than relying on a keyword. Lookup
  /// is exact equality after normalization, so an unregistered id can never
  /// be misclassified by accident.
  static const Map<String, LlmTaskType> _featureTasks = {
    // Live tutoring (ConversationManager / QuickGuide).
    'tutor': LlmTaskType.tutor,
    'teaching': LlmTaskType.tutor,
    'teaching_lesson_plan': LlmTaskType.tutor,
    'teaching_lesson_recap': LlmTaskType.tutor,
    'teaching_image_analysis': LlmTaskType.tutor,
    'teaching_explanation': LlmTaskType.tutor,
    'tutor_quick_guide': LlmTaskType.tutor,
    // Mentor mode and the planner advisor it invokes.
    'mentor': LlmTaskType.mentor,
    'planner_advisor_plan_generation': LlmTaskType.mentor,
    'planner_advisor_plan_adaptation': LlmTaskType.mentor,
    // Content classification / syllabus topic extraction (ContentPipeline
    // uses the classification model for this), kept attributable instead of
    // leaking into the 'unknown' bucket (Vision §0 token principle).
    'classification': LlmTaskType.classification,
    'content_classification': LlmTaskType.classification,
    'syllabus_topic_extraction': LlmTaskType.classification,
    'topic_extraction': LlmTaskType.classification,
    // Live content generation.
    'generation': LlmTaskType.generation,
    'question_generation': LlmTaskType.generation,
    'flashcard_generation': LlmTaskType.generation,
    'study_guide': LlmTaskType.generation,
    'study_guide_generation': LlmTaskType.generation,
    'concept_map': LlmTaskType.generation,
    'concept_map_generation': LlmTaskType.generation,
    'slide_deck': LlmTaskType.generation,
    'slide_deck_structure': LlmTaskType.generation,
    'slide_deck_chapter': LlmTaskType.generation,
    'lesson_agent': LlmTaskType.generation,
    // Live summarization, incl. conversation-memory compression.
    'summarization': LlmTaskType.summarization,
    'content_summarization': LlmTaskType.summarization,
    'teaching_summary': LlmTaskType.summarization,
    'long_term_memory_summary': LlmTaskType.summarization,
    'conversation_memory_compression': LlmTaskType.summarization,
    // Grading / answer evaluation.
    'evaluation': LlmTaskType.evaluation,
    'teaching_evaluation': LlmTaskType.evaluation,
    // OCR / speech transcription.
    'transcription': LlmTaskType.transcription,
    'ocr': LlmTaskType.transcription,
    'ocr_extraction': LlmTaskType.transcription,
    // Vision Next-Term §4.1 prep features: recorded as background so the
    // LlmUsageMeter keeps them attributable to PrepBudgetService categories
    // and never counts prep tokens as live. 'question_variant_generation'
    // is registered (not caught by generation) for backwards-compatibility
    // with the older QuestionVariantService feature string.
    'background': LlmTaskType.background,
    'pdf_ingestion': LlmTaskType.background,
    'question_variants': LlmTaskType.background,
    'question_variant_generation': LlmTaskType.background,
    'lesson_prep': LlmTaskType.background,
    'embeddings': LlmTaskType.background,
    'mastery_refresh': LlmTaskType.background,
    'idle': LlmTaskType.background,
    'idle_executor': LlmTaskType.background,
  };

  /// Suffix appended by the LLM service's fallback path to the feature id
  /// (`'$feature (fallback)'` in `llm_chat_service.dart`). Pure formatting,
  /// stripped before the exact registry lookup.
  static const String _fallbackSuffix = ' (fallback)';

  /// Maps a declared `feature` id passed to the LLM service to a
  /// [LlmTaskType] via the exact-match [_featureTasks] registry.
  ///
  /// Documented fallback: an unregistered feature id returns `null`
  /// (callers record a null task type, i.e. the 'unknown' bucket) — it is
  /// never guessed from substrings. Register new ids explicitly in
  /// [_featureTasks] (or pass an explicit `taskType` at the call site).
  static LlmTaskType? fromFeature(String feature) {
    var f = feature.normalized;
    if (f.endsWith(_fallbackSuffix)) {
      f = f.substring(0, f.length - _fallbackSuffix.length).normalized;
    }
    return _featureTasks[f];
  }
}

/// Per-task model configuration. Any field left empty falls back to the
/// router's sensible default for that task.
@immutable
class TaskModelConfig {
  final String tutorModelId;
  final String mentorModelId;
  final String classificationModelId;
  final String generationModelId;
  final String summarizationModelId;
  final String evaluationModelId;
  final String transcriptionModelId;
  final bool useLocalForBackground;

  const TaskModelConfig({
    this.tutorModelId = '',
    this.mentorModelId = '',
    this.classificationModelId = '',
    this.generationModelId = '',
    this.summarizationModelId = '',
    this.evaluationModelId = '',
    this.transcriptionModelId = '',
    this.useLocalForBackground = false,
  });

  factory TaskModelConfig.fromJson(Map<String, dynamic> json) {
    String asString(dynamic value) => value?.toString() ?? '';
    return TaskModelConfig(
      tutorModelId: asString(json['tutorModelId']),
      mentorModelId: asString(json['mentorModelId']),
      classificationModelId: asString(json['classificationModelId']),
      generationModelId: asString(json['generationModelId']),
      summarizationModelId: asString(json['summarizationModelId']),
      evaluationModelId: asString(json['evaluationModelId']),
      transcriptionModelId: asString(json['transcriptionModelId']),
      useLocalForBackground: json['useLocalForBackground'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'tutorModelId': tutorModelId,
        'mentorModelId': mentorModelId,
        'classificationModelId': classificationModelId,
        'generationModelId': generationModelId,
        'summarizationModelId': summarizationModelId,
        'evaluationModelId': evaluationModelId,
        'transcriptionModelId': transcriptionModelId,
        'useLocalForBackground': useLocalForBackground,
      };

  TaskModelConfig copyWith({
    String? tutorModelId,
    String? mentorModelId,
    String? classificationModelId,
    String? generationModelId,
    String? summarizationModelId,
    String? evaluationModelId,
    String? transcriptionModelId,
    bool? useLocalForBackground,
  }) {
    return TaskModelConfig(
      tutorModelId: tutorModelId ?? this.tutorModelId,
      mentorModelId: mentorModelId ?? this.mentorModelId,
      classificationModelId: classificationModelId ?? this.classificationModelId,
      generationModelId: generationModelId ?? this.generationModelId,
      summarizationModelId: summarizationModelId ?? this.summarizationModelId,
      evaluationModelId: evaluationModelId ?? this.evaluationModelId,
      transcriptionModelId: transcriptionModelId ?? this.transcriptionModelId,
      useLocalForBackground: useLocalForBackground ?? this.useLocalForBackground,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TaskModelConfig &&
          runtimeType == other.runtimeType &&
          tutorModelId == other.tutorModelId &&
          mentorModelId == other.mentorModelId &&
          classificationModelId == other.classificationModelId &&
          generationModelId == other.generationModelId &&
          summarizationModelId == other.summarizationModelId &&
          evaluationModelId == other.evaluationModelId &&
          transcriptionModelId == other.transcriptionModelId &&
          useLocalForBackground == other.useLocalForBackground;

  @override
  int get hashCode => Object.hash(
        tutorModelId,
        mentorModelId,
        classificationModelId,
        generationModelId,
        summarizationModelId,
        evaluationModelId,
        transcriptionModelId,
        useLocalForBackground,
      );
}

/// Resolves the model ID to use for a given [LlmTaskType], honoring explicit
/// per-task configuration when present and applying capability-based fallback
/// (e.g. transcription requires a multimodal-capable model) with a warning.
class ModelRouter {
  static final Logger _logger = const Logger('ModelRouter');

  final TaskModelConfig config;
  final String fallbackModelId;
  final LlmProvider provider;

  /// Catalogue of model ids declared multimodal-capable (vision/OCR) (#1968).
  ///
  /// Capability comes from this explicit metadata, never from substrings of
  /// a model name: a text-only model whose name happens to contain
  /// 'vision' or 'gemini' must not be treated as image-capable (#1671), and
  /// a multimodal model with an unlisted id falls back safely (see
  /// [resolveMultimodal]) instead of being sent image content it may reject.
  /// Entries are bare model ids, matched exactly (after normalization) or
  /// by exact final path segment, so vendor-prefixed ids such as
  /// 'openai/gpt-4o-mini' resolve by their bare id 'gpt-4o-mini'. Providers
  /// or deployments serving additional vision models inject their own ids
  /// via [ModelRouter.multimodalModelIds].
  static const Set<String> defaultMultimodalModelIds = {
    'gpt-4o',
    'gpt-4o-mini',
    'gpt-4-vision',
    'gemini-1.5-flash',
    'gemini-1.5-pro',
    'gemini-2.0-flash',
    'gemini-2.0-flash-001',
    'gemini-2.5-flash',
    'gemini-2.5-pro',
    'llava',
    'llava:latest',
    'llava:7b',
    'llava:13b',
    'claude-3-opus-20240229',
    'claude-3-sonnet-20240229',
    'claude-3-haiku-20240307',
    'claude-3-5-sonnet-20241022',
    'claude-3-5-sonnet-latest',
    'claude-3-5-haiku-20241022',
  };

  /// Model ids declared multimodal-capable by this router's catalogue.
  /// Entries should be normalized (trimmed, lower-case) bare ids; unknown
  /// ids are treated as text-only (the documented fallback).
  final Set<String> multimodalModelIds;

  const ModelRouter({
    required this.config,
    required this.fallbackModelId,
    required this.provider,
    this.multimodalModelIds = defaultMultimodalModelIds,
  });

  /// Returns the model ID to use for [taskType].
  String resolve(LlmTaskType taskType) {
    final configured = _configuredFor(taskType);
    final candidate = configured.isNotEmpty ? configured : _defaultFor(taskType);

    if (taskType == LlmTaskType.background && config.useLocalForBackground) {
      if (provider == LlmProvider.ollama) {
        return configured.isNotEmpty ? configured : 'llama3';
      }
      _logger.w(
        'useLocalForBackground enabled but provider is not ollama; '
        'cannot run a local model, falling back to main model',
      );
      return fallbackModelId.isNotEmpty
          ? fallbackModelId
          : defaultModelForProvider(provider);
    }

    if (taskType == LlmTaskType.transcription && !_isMultimodal(candidate)) {
      _logger.w(
        'Configured transcription model "$candidate" is not known to be '
        'multimodal; falling back to a multimodal-capable model',
      );
      return fallbackModelId.isNotEmpty
          ? fallbackModelId
          : _multimodalDefault();
    }

    return candidate;
  }

  /// Resolves a model that is known to accept image content.
  ///
  /// Used by multimodal clients (image OCR, rich-answer grading) where a
  /// text-only model would silently fail. Prefers [preferredModelId] when it
  /// is multimodal, then the globally selected fallback model when that is
  /// multimodal, and finally the provider's multimodal default. Unlike
  /// [resolve], this never returns a text-only model.
  String resolveMultimodal({String? preferredModelId}) {
    final preferred = preferredModelId ?? '';
    if (preferred.isNotEmpty && _isMultimodal(preferred)) {
      return preferred;
    }
    if (fallbackModelId.isNotEmpty && _isMultimodal(fallbackModelId)) {
      return fallbackModelId;
    }
    // Custom OpenAI-compatible endpoints are only known to serve the model
    // the user selected (#892): a hardcoded id would 404 there, so prefer
    // an explicit/preferred or selected model even when its id is not in
    // the multimodal catalogue.
    if (provider == LlmProvider.custom) {
      if (preferred.isNotEmpty) return preferred;
      if (fallbackModelId.isNotEmpty) return fallbackModelId;
    }
    return _multimodalDefault();
  }

  String _configuredFor(LlmTaskType taskType) {
    switch (taskType) {
      case LlmTaskType.tutor:
        return config.tutorModelId;
      case LlmTaskType.mentor:
        return config.mentorModelId;
      case LlmTaskType.classification:
        return config.classificationModelId;
      case LlmTaskType.generation:
        return config.generationModelId;
      case LlmTaskType.summarization:
        return config.summarizationModelId;
      case LlmTaskType.evaluation:
        return config.evaluationModelId;
      case LlmTaskType.transcription:
        return config.transcriptionModelId;
      case LlmTaskType.background:
        return '';
    }
  }

  String _defaultFor(LlmTaskType taskType) {
    switch (taskType) {
      case LlmTaskType.tutor:
      case LlmTaskType.mentor:
      case LlmTaskType.generation:
      case LlmTaskType.summarization:
      case LlmTaskType.evaluation:
        return fallbackModelId.isNotEmpty
            ? fallbackModelId
            : defaultModelForProvider(provider);
      case LlmTaskType.classification:
        return _cheapDefault();
      case LlmTaskType.background:
        return _cheapDefault();
      case LlmTaskType.transcription:
        return _multimodalDefault();
    }
  }

  String _cheapDefault() {
    switch (provider) {
      case LlmProvider.openRouter:
        return 'google/gemma-2-2b-it';
      case LlmProvider.ollama:
        return 'llama3.2';
      case LlmProvider.openAI:
        return 'gpt-4o-mini';
      case LlmProvider.custom:
        // A custom endpoint only serves the selected model (#892); never
        // send classification/background work to a hardcoded id there.
        return fallbackModelId.isNotEmpty
            ? fallbackModelId
            : 'gpt-4o-mini';
    }
  }

  String _multimodalDefault() {
    switch (provider) {
      case LlmProvider.openRouter:
        return 'google/gemini-2.0-flash-001';
      case LlmProvider.ollama:
        return 'llava';
      case LlmProvider.openAI:
        return 'gpt-4o-mini';
      case LlmProvider.custom:
        return fallbackModelId.isNotEmpty
            ? fallbackModelId
            : 'gpt-4o-mini';
    }
  }

  /// Whether [modelId] is declared multimodal-capable in this router's
  /// catalogue ([multimodalModelIds]). Exact match on the normalized id or
  /// its final path segment — never substring matching. Unknown ids return
  /// `false` (text-only), which is the safe documented fallback: callers
  /// then use the provider's multimodal default instead.
  bool _isMultimodal(String modelId) {
    final m = modelId.normalized;
    if (m.isEmpty) return false;
    if (multimodalModelIds.contains(m)) return true;
    final slash = m.lastIndexOf('/');
    if (slash >= 0 && slash < m.length - 1) {
      return multimodalModelIds.contains(m.substring(slash + 1));
    }
    return false;
  }
}
