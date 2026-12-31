import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:studyking/core/constants/llm_defaults.dart'
    show defaultModelForProvider;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_model_service.dart' show AiModel;
import 'package:studyking/core/services/llm/llm_provider_profile.dart';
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

  /// Name of the [LlmProvider] these ids belong to, or empty for any. Another
  /// provider does not know them, so [forProvider] leaves them out there.
  final String providerName;

  static final Logger _logger = const Logger('TaskModelConfig');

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
    this.providerName = '',
  });

  /// Reads what [encode] stored. Nothing stored and unreadable text both give
  /// the defaults, so a damaged setting never stops the app (#1072).
  factory TaskModelConfig.decode(String stored) {
    if (stored.isEmpty) return const TaskModelConfig();
    try {
      final json = jsonDecode(stored);
      if (json is Map<String, dynamic>) return TaskModelConfig.fromJson(json);
      _logger.w('Stored task models are not an object; using the defaults');
    } catch (e) {
      _logger.w('Stored task models are unreadable; using the defaults', e);
    }
    return const TaskModelConfig();
  }

  /// Text for the settings; empty when nothing differs from the defaults.
  String encode() => copyWith(providerName: '') == const TaskModelConfig()
      ? ''
      : jsonEncode(toJson());

  /// This configuration as far as [provider] can use it.
  TaskModelConfig forProvider(LlmProvider provider) =>
      providerName.isEmpty || providerName == provider.name
          ? this
          : const TaskModelConfig();

  /// The model chosen for [task], or empty for the default.
  String modelFor(LlmTaskType task) => switch (task) {
    LlmTaskType.tutor => tutorModelId,
    LlmTaskType.mentor => mentorModelId,
    LlmTaskType.classification => classificationModelId,
    LlmTaskType.generation => generationModelId,
    LlmTaskType.summarization => summarizationModelId,
    LlmTaskType.evaluation => evaluationModelId,
    LlmTaskType.transcription => transcriptionModelId,
    LlmTaskType.background => backgroundModelId,
  };

  /// A copy with [modelId] for [task]; an empty id restores the default.
  TaskModelConfig withModel(LlmTaskType task, String modelId) => switch (task) {
    LlmTaskType.tutor => copyWith(tutorModelId: modelId),
    LlmTaskType.mentor => copyWith(mentorModelId: modelId),
    LlmTaskType.classification => copyWith(classificationModelId: modelId),
    LlmTaskType.generation => copyWith(generationModelId: modelId),
    LlmTaskType.summarization => copyWith(summarizationModelId: modelId),
    LlmTaskType.evaluation => copyWith(evaluationModelId: modelId),
    LlmTaskType.transcription => copyWith(transcriptionModelId: modelId),
    LlmTaskType.background => copyWith(backgroundModelId: modelId),
  };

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
      providerName: asString(json['providerName']),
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
        'providerName': providerName,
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
    String? providerName,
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
      providerName: providerName ?? this.providerName,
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
          useLocalForBackground == other.useLocalForBackground &&
          providerName == other.providerName;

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
        providerName,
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
  final Map<String, AiModel> modelMetadata;

  /// Legacy heuristic substrings when provider model metadata is unavailable.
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
    this.modelMetadata = const {},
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
    final configured = config.modelFor(taskType);
    final candidate = configured.isNotEmpty ? configured : _defaultFor(taskType);

    final profile = provider.profile;
    if (taskType == LlmTaskType.background && config.useLocalForBackground) {
      if (profile.allowsLocalHttp) {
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

    if (taskType == LlmTaskType.transcription && !_supportsVision(candidate)) {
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
  /// text-only model would silently fail. Prefers [preferredModelId] when
  /// provider metadata (or fallback heuristic) indicates vision support, then
  /// the globally selected fallback model, then a vision model from metadata,
  /// and finally the provider's multimodal default.
  String resolveMultimodal({String? preferredModelId}) {
    final profile = provider.profile;
    final preferred = preferredModelId ?? '';
    if (preferred.isNotEmpty && _supportsVision(preferred)) {
      return preferred;
    }
    if (fallbackModelId.isNotEmpty && _supportsVision(fallbackModelId)) {
      return fallbackModelId;
    }
    final metadataVision = _firstVisionModelFromMetadata();
    if (metadataVision != null) {
      return metadataVision;
    }
    // Providers that serve arbitrary or curated model IDs without a fixed
    // OpenRouter/OpenAI slug should keep the user's selected model when
    // metadata is unavailable (unless metadata explicitly marked it text-only).
    if (profile.prefersSelectedModelForAllTasks) {
      if (preferred.isNotEmpty &&
          modelMetadata[preferred]?.supportsVision != false) {
        return preferred;
      }
      if (fallbackModelId.isNotEmpty &&
          modelMetadata[fallbackModelId]?.supportsVision != false) {
        return fallbackModelId;
      }
    }
    return _multimodalDefault();
  }

  String? _firstVisionModelFromMetadata() {
    for (final entry in modelMetadata.values) {
      if (entry.supportsVision == true) return entry.id;
    }
    return null;
  }

  bool _supportsVision(String modelId) {
    final metadataSupport = modelMetadata[modelId]?.supportsVision;
    if (metadataSupport != null) return metadataSupport;
    return _isMultimodal(modelId);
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
    final profile = provider.profile;
    // A local server only serves what the student pulled, so a fixed small
    // model would 404; use the selected one (#4229).
    if ((profile.prefersSelectedModelForAllTasks ||
            provider == LlmProvider.ollama) &&
        fallbackModelId.isNotEmpty) {
      return fallbackModelId;
    }
    return profile.cheapDefaultModel;
  }

  String _multimodalDefault() {
    final profile = provider.profile;
    if (profile.prefersSelectedModelForAllTasks && fallbackModelId.isNotEmpty) {
      return fallbackModelId;
    }
    // Same for Ollama once its catalog shows the default vision model is not
    // installed (#4229).
    final vision = profile.multimodalDefaultModel;
    if (provider == LlmProvider.ollama &&
        modelMetadata.isNotEmpty &&
        fallbackModelId.isNotEmpty &&
        !modelMetadata.containsKey(vision) &&
        !modelMetadata.containsKey('$vision:latest')) {
      return fallbackModelId;
    }
    return profile.multimodalDefaultModel;
  }

  static bool _isMultimodal(String modelId) {
    final m = modelId.toLowerCase();
    return _multimodalKeywords.any((keyword) => m.contains(keyword)) ||
        _multimodalFamilies.hasMatch(m);
  }
}
