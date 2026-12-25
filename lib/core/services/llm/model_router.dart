import 'package:flutter/foundation.dart';
import 'package:studyking/core/constants/llm_defaults.dart'
    show defaultModelForProvider, openRouterCheapModel, openRouterMultimodalModel;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart' show LlmProvider;
import 'package:studyking/core/utils/logger.dart';

/// Raised by [ModelRouter.resolve] when no model can be resolved for a task
/// without inventing one. Prefer [ModelRouter.tryResolve] to handle the
/// failure as a [Result] instead of catching this exception.
class ModelResolutionException implements Exception {
  final String message;

  const ModelResolutionException(this.message);

  @override
  String toString() => 'ModelResolutionException: $message';
}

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

  /// Best-effort mapping from an arbitrary `feature` string passed to the
  /// LLM service to a [LlmTaskType]. Returns `null` when the feature cannot
  /// be confidently classified.
  static LlmTaskType? fromFeature(String feature) {
    final f = feature.toLowerCase();
    if (f.contains('transcription') || f.contains('ocr')) {
      return LlmTaskType.transcription;
    }
    // 'classif' covers general content classification; 'topic_extraction'
    // covers syllabus/topic-list extraction (ContentPipeline uses the
    // classification model for this), keeping ingestion spend attributable
    // instead of leaking into the 'unknown' bucket (Vision §0 token principle).
    if (f.contains('classif') ||
        f.contains('topic_extraction') ||
        f == 'conversation_intent') {
      return LlmTaskType.classification;
    }
    // Vision Next-Term §4.1 prep features: all map to background so the
    // LlmUsageMeter records them with a prep-category taskType (not null),
    // keeping spend attributable to PrepBudgetService categories.
    //
    // This check runs BEFORE the 'generation' block below so that prep
    // feature strings containing 'variant_generation' (e.g.
    // 'question_variant_generation') are not caught by the generation
    // substring check and misclassified as live 'generation' tokens.
    // 'question_variant_generation' is included explicitly for backwards-
    // compatibility with any call site still using the older feature string.
    if (f.contains('pdf_ingestion') ||
        f.contains('question_variants') ||
        f.contains('question_variant_generation') ||
        f.contains('lesson_prep') ||
        f.contains('embeddings') ||
        f.contains('mastery_refresh')) {
      return LlmTaskType.background;
    }
    if (f.contains('question_generation') ||
        f.contains('flashcard_generation') ||
        f.contains('study_guide') ||
        f.contains('concept_map') ||
        f.contains('slide_deck') ||
        f.contains('lesson_agent')) {
      return LlmTaskType.generation;
    }
    if (f.contains('summar') ||
        f.contains('conversation_memory_compression')) {
      return LlmTaskType.summarization;
    }
    if (f.contains('evaluation') || f.contains('_eval')) {
      return LlmTaskType.evaluation;
    }
    if (f.contains('mentor') || f.contains('planner_advisor')) {
      return LlmTaskType.mentor;
    }
    if (f.contains('tutor') || f.contains('teaching')) {
      return LlmTaskType.tutor;
    }
    if (f.contains('background') || f.contains('idle')) {
      return LlmTaskType.background;
    }
    return null;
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
  final String backgroundModelId;
  final bool useLocalForBackground;

  const TaskModelConfig({
    this.tutorModelId = '',
    this.mentorModelId = '',
    this.classificationModelId = '',
    this.generationModelId = '',
    this.summarizationModelId = '',
    this.evaluationModelId = '',
    this.transcriptionModelId = '',
    this.backgroundModelId = '',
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
      backgroundModelId: asString(json['backgroundModelId']),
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
        'backgroundModelId': backgroundModelId,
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
    String? backgroundModelId,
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
      backgroundModelId: backgroundModelId ?? this.backgroundModelId,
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
          backgroundModelId == other.backgroundModelId &&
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
        backgroundModelId,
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

  /// Substrings that identify a model as multimodal-capable (vision/OCR).
  static const Set<String> _multimodalKeywords = {
    'vision',
    'gemini',
    'gpt-4o',
    'gpt-4-vision',
    'gpt-5',
    'claude',
    'llava',
    'pixtral',
    'molmo',
    'internvl',
  };

  /// Families whose ids carry the generation: qwen-vl, qwen2.5-vl, qwen3-vl,
  /// llama-4, llama4.
  static final RegExp _multimodalFamilies =
      RegExp(r'qwen[\d.]*-?vl|llama-?4');

  const ModelRouter({
    required this.config,
    required this.fallbackModelId,
    required this.provider,
  });

  /// Returns the model ID to use for [taskType].
  ///
  /// Throws [ModelResolutionException] when no model can be resolved without
  /// guessing one (see [tryResolve]); callers that can handle that as data
  /// should use [tryResolve] instead.
  String resolve(LlmTaskType taskType) {
    return tryResolve(taskType).when(
      success: (modelId) => modelId,
      failure: (error) => throw ModelResolutionException(error),
    );
  }

  /// Resolves the model for [taskType], surfacing a [Result] failure when no
  /// model is configured.
  ///
  /// Unlike the old background branch, which always returned the literal
  /// `'llama3'` and ignored the student's selected model (#2123), a local
  /// background model is now the configured [TaskModelConfig.backgroundModelId]
  /// or the student's selected model, and an empty configuration is a failure
  /// instead of an invented model id.
  Result<String> tryResolve(LlmTaskType taskType) {
    final configured = _configuredFor(taskType);
    final candidate = configured.isNotEmpty ? configured : _defaultFor(taskType);

    if (taskType == LlmTaskType.background && config.useLocalForBackground) {
      if (provider == LlmProvider.ollama) {
        if (configured.isNotEmpty) return Result.success(configured);
        if (fallbackModelId.isNotEmpty) return Result.success(fallbackModelId);
        _logger.w(
          'useLocalForBackground enabled but no background or selected '
          'local model is configured',
        );
        return Result.failure(
          'No local background model configured: set a background model '
          'or select a model in Settings',
        );
      }
      _logger.w(
        'useLocalForBackground enabled but provider is not ollama; '
        'cannot run a local model, falling back to main model',
      );
      return Result.success(
        fallbackModelId.isNotEmpty
            ? fallbackModelId
            : defaultModelForProvider(provider),
      );
    }

    if (taskType == LlmTaskType.transcription && !_isMultimodal(candidate)) {
      _logger.w(
        'Configured transcription model "$candidate" is not known to be '
        'multimodal; falling back to a multimodal-capable model',
      );
      // Capability-based fallback (#1894): resolveMultimodal only reuses the
      // configured or selected model when it is multimodal; for a custom
      // provider it still returns the selected model (a hardcoded id would
      // 404 there, #892). The selected model only qualifies when it is
      // multimodal too (#390).
      return Result.success(resolveMultimodal(preferredModelId: candidate));
    }

    return Result.success(candidate);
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
    // an explicit/preferred or selected model even when its name carries
    // no known multimodal keyword.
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
        return config.backgroundModelId;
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
        return openRouterCheapModel;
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
        return openRouterMultimodalModel;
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

  static bool _isMultimodal(String modelId) {
    final m = modelId.toLowerCase();
    return _multimodalKeywords.any((keyword) => m.contains(keyword)) ||
        _multimodalFamilies.hasMatch(m);
  }
}
