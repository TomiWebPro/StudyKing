import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/llm/llm_model_service.dart' show AiModel;
import 'package:studyking/core/services/llm/model_router.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';

void main() {
  group('TaskModelConfig', () {
    test('every task keeps its own model through storage (#1072)', () {
      var config = const TaskModelConfig(providerName: 'openRouter');
      for (final task in LlmTaskType.values) {
        config = config.withModel(task, 'model-${task.name}');
      }
      final restored = TaskModelConfig.decode(config.encode());
      expect(restored, config);
      for (final task in LlmTaskType.values) {
        expect(restored.modelFor(task), 'model-${task.name}');
      }
    });

    test('defaults are stored as nothing, damage reads as defaults', () {
      expect(const TaskModelConfig(providerName: 'openAI').encode(), isEmpty);
      for (final stored in ['', '{', '[]', '7']) {
        expect(TaskModelConfig.decode(stored), const TaskModelConfig());
      }
    });

    test('defaults are all empty with local background disabled', () {
      const config = TaskModelConfig();
      expect(config.tutorModelId, isEmpty);
      expect(config.mentorModelId, isEmpty);
      expect(config.classificationModelId, isEmpty);
      expect(config.generationModelId, isEmpty);
      expect(config.summarizationModelId, isEmpty);
      expect(config.evaluationModelId, isEmpty);
      expect(config.transcriptionModelId, isEmpty);
      expect(config.backgroundModelId, isEmpty);
      expect(config.useLocalForBackground, isFalse);
    });

    test('copyWith overrides only provided fields', () {
      const config = TaskModelConfig(mentorModelId: 'm1');
      final updated = config.copyWith(evaluationModelId: 'e1');
      expect(updated.mentorModelId, equals('m1'));
      expect(updated.evaluationModelId, equals('e1'));
      expect(updated.tutorModelId, isEmpty);
    });

    test('round-trips through json', () {
      const config = TaskModelConfig(
        tutorModelId: 't',
        mentorModelId: 'm',
        classificationModelId: 'c',
        generationModelId: 'g',
        summarizationModelId: 's',
        evaluationModelId: 'e',
        transcriptionModelId: 'tr',
        backgroundModelId: 'bg',
        useLocalForBackground: true,
      );
      final json = config.toJson();
      final restored = TaskModelConfig.fromJson(json);
      expect(restored, equals(config));
      expect(restored.useLocalForBackground, isTrue);
    });

    test('fromJson tolerates missing/extra keys', () {
      final restored = TaskModelConfig.fromJson(<String, dynamic>{
        'tutorModelId': 'only-tutor',
      });
      expect(restored.tutorModelId, equals('only-tutor'));
      expect(restored.mentorModelId, isEmpty);
      expect(restored.useLocalForBackground, isFalse);
    });
  });

  group('ModelRouter defaults', () {
    test('uses fallback model for tutor/mentor/generation/summarization/evaluation', () {
      const router = ModelRouter(
        config: TaskModelConfig(),
        fallbackModelId: 'main-model',
        provider: LlmProvider.openRouter,
      );
      expect(router.resolve(LlmTaskType.tutor), equals('main-model'));
      expect(router.resolve(LlmTaskType.mentor), equals('main-model'));
      expect(router.resolve(LlmTaskType.generation), equals('main-model'));
      expect(router.resolve(LlmTaskType.summarization), equals('main-model'));
      expect(router.resolve(LlmTaskType.evaluation), equals('main-model'));
    });

    test('classification and background use cheap defaults', () {
      const router = ModelRouter(
        config: TaskModelConfig(),
        fallbackModelId: 'main-model',
        provider: LlmProvider.openRouter,
      );
      expect(router.resolve(LlmTaskType.classification), equals('google/gemma-3-4b-it'));
      expect(router.resolve(LlmTaskType.background), equals('google/gemma-3-4b-it'));
    });

    test('transcription uses a multimodal default', () {
      const router = ModelRouter(
        config: TaskModelConfig(),
        fallbackModelId: 'main-model',
        provider: LlmProvider.openRouter,
      );
      expect(router.resolve(LlmTaskType.transcription), equals('google/gemini-2.5-flash-lite'));
    });

    test('falls back to provider default when fallback model is empty', () {
      const router = ModelRouter(
        config: TaskModelConfig(),
        fallbackModelId: '',
        provider: LlmProvider.ollama,
      );
      expect(router.resolve(LlmTaskType.tutor), equals('llama3'));
    });
  });

  group('ModelRouter explicit configuration', () {
    test('uses configured model id when present', () {
      const router = ModelRouter(
        config: TaskModelConfig(generationModelId: 'big-reasoner'),
        fallbackModelId: 'main-model',
        provider: LlmProvider.openRouter,
      );
      expect(router.resolve(LlmTaskType.generation), equals('big-reasoner'));
    });
  });

  group('ModelRouter capability fallback', () {
    test('transcription falls back when configured model is not multimodal', () {
      const router = ModelRouter(
        config: TaskModelConfig(transcriptionModelId: 'some-text-only-model'),
        fallbackModelId: 'main-model',
        provider: LlmProvider.openRouter,
      );
      // Neither the configured model nor the global fallback is multimodal
      // (#1894); the main model is text-only too, so it cannot take over
      // (#390): resolve must return the provider's multimodal default,
      // never the text-only fallback.
      expect(router.resolve(LlmTaskType.transcription),
          equals('google/gemini-2.5-flash-lite'));
    });

    test('transcription never returns a text-only fallback model (#1894)', () {
      const openAiRouter = ModelRouter(
        config: TaskModelConfig(transcriptionModelId: 'deepseek-chat'),
        fallbackModelId: 'deepseek-chat',
        provider: LlmProvider.openAI,
      );
      expect(
        openAiRouter.resolve(LlmTaskType.transcription),
        equals('gpt-4o-mini'),
      );

      const ollamaRouter = ModelRouter(
        config: TaskModelConfig(transcriptionModelId: 'some-text-only-model'),
        fallbackModelId: 'some-text-only-model',
        provider: LlmProvider.ollama,
      );
      expect(ollamaRouter.resolve(LlmTaskType.transcription), equals('llava'));
    });

    test('transcription keeps a multimodal global fallback (#1894)', () {
      const router = ModelRouter(
        config: TaskModelConfig(transcriptionModelId: 'some-text-only-model'),
        fallbackModelId: 'openai/gpt-4o-mini',
        provider: LlmProvider.openRouter,
      );
      expect(
        router.resolve(LlmTaskType.transcription),
        equals('openai/gpt-4o-mini'),
      );
    });

    test('transcription falls back to a multimodal selected model', () {
      const router = ModelRouter(
        config: TaskModelConfig(transcriptionModelId: 'some-text-only-model'),
        fallbackModelId: 'openai/gpt-4o',
        provider: LlmProvider.openRouter,
      );
      expect(router.resolve(LlmTaskType.transcription), 'openai/gpt-4o');
    });

    test('current vision model ids are recognised (#1671)', () {
      const router = ModelRouter(
        config: TaskModelConfig(),
        fallbackModelId: 'main-model',
        provider: LlmProvider.openRouter,
      );
      for (final id in [
        'qwen/qwen3-vl-8b-instruct',
        'qwen2.5vl:7b',
        'meta-llama/llama-4-maverick',
        'openai/gpt-5',
      ]) {
        expect(router.resolveMultimodal(preferredModelId: id), id);
      }
      expect(router.resolveMultimodal(preferredModelId: 'google/gemma-2-2b-it'),
          isNot('google/gemma-2-2b-it'));
    });

    test('transcription keeps a multimodal-configured model', () {
      const router = ModelRouter(
        config: TaskModelConfig(transcriptionModelId: 'openai/gpt-4o-mini'),
        fallbackModelId: 'main-model',
        provider: LlmProvider.openRouter,
      );
      expect(router.resolve(LlmTaskType.transcription), equals('openai/gpt-4o-mini'));
    });

    test('transcription without a usable fallback uses the multimodal default',
        () {
      const router = ModelRouter(
        config: TaskModelConfig(transcriptionModelId: 'some-text-only-model'),
        fallbackModelId: '',
        provider: LlmProvider.openRouter,
      );
      expect(
        router.resolve(LlmTaskType.transcription),
        equals('google/gemini-2.5-flash-lite'),
      );
    });

    test('background uses the selected local model, not a literal (#2123)', () {
      const localRouter = ModelRouter(
        config: TaskModelConfig(useLocalForBackground: true),
        fallbackModelId: 'llama3.2',
        provider: LlmProvider.ollama,
      );
      expect(localRouter.resolve(LlmTaskType.background), equals('llama3.2'));

      const cloudRouter = ModelRouter(
        config: TaskModelConfig(useLocalForBackground: true),
        fallbackModelId: 'main-model',
        provider: LlmProvider.openRouter,
      );
      expect(cloudRouter.resolve(LlmTaskType.background), equals('main-model'));
    });

    test('a configured background model wins over the selected model (#2123)',
        () {
      const router = ModelRouter(
        config: TaskModelConfig(
          useLocalForBackground: true,
          backgroundModelId: 'local-cheap',
        ),
        fallbackModelId: 'llama3.2',
        provider: LlmProvider.ollama,
      );
      expect(router.resolve(LlmTaskType.background), equals('local-cheap'));
    });

    test('no configured or selected background model is a surfaced failure '
        '(#2123)', () {
      const router = ModelRouter(
        config: TaskModelConfig(useLocalForBackground: true),
        fallbackModelId: '',
        provider: LlmProvider.ollama,
      );
      final result = router.tryResolve(LlmTaskType.background);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('No local background model'));
      expect(
        () => router.resolve(LlmTaskType.background),
        throwsA(isA<ModelResolutionException>()),
      );
    });

    test('resolveMultimodal prefers a multimodal configured model', () {
      const router = ModelRouter(
        config: TaskModelConfig(),
        fallbackModelId: 'main-model',
        provider: LlmProvider.openRouter,
      );
      expect(
        router.resolveMultimodal(preferredModelId: 'openai/gpt-4o-mini'),
        equals('openai/gpt-4o-mini'),
      );
    });

    test('resolveMultimodal never returns a text-only model', () {
      const router = ModelRouter(
        config: TaskModelConfig(),
        fallbackModelId: 'some-text-only-model',
        provider: LlmProvider.openRouter,
      );
      // Behavioral assertion: both a text-only preferred model and a
      // text-only fallback are rejected in favour of the vision default.
      expect(
        router.resolveMultimodal(preferredModelId: 'some-text-only-model'),
        equals('google/gemini-2.5-flash-lite'),
      );
    });
  });

  group('ModelRouter custom provider (#892)', () {
    test('classification, background and transcription use the selected model', () {
      const router = ModelRouter(
        config: TaskModelConfig(),
        fallbackModelId: 'my-selected-model',
        provider: LlmProvider.custom,
      );
      expect(router.resolve(LlmTaskType.classification),
          equals('my-selected-model'));
      expect(router.resolve(LlmTaskType.background),
          equals('my-selected-model'));
      expect(router.resolve(LlmTaskType.transcription),
          equals('my-selected-model'));
      expect(router.resolveMultimodal(), equals('my-selected-model'));
    });

    test('resolveMultimodal prefers an explicitly selected custom model', () {
      const router = ModelRouter(
        config: TaskModelConfig(),
        fallbackModelId: 'my-selected-model',
        provider: LlmProvider.custom,
      );
      expect(
        router.resolveMultimodal(preferredModelId: 'pref-model'),
        equals('pref-model'),
      );
    });

    test('custom provider with no selected model keeps prior hardcoded default', () {
      const router = ModelRouter(
        config: TaskModelConfig(),
        fallbackModelId: '',
        provider: LlmProvider.custom,
      );
      expect(router.resolve(LlmTaskType.classification),
          equals('gpt-4o-mini'));
      expect(router.resolve(LlmTaskType.transcription),
          equals('gpt-4o-mini'));
      expect(router.resolveMultimodal(), equals('gpt-4o-mini'));
    });

    test('existing provider defaults are unchanged', () {
      const router = ModelRouter(
        config: TaskModelConfig(),
        fallbackModelId: 'main-model',
        provider: LlmProvider.openAI,
      );
      expect(router.resolve(LlmTaskType.classification),
          equals('gpt-4o-mini'));
      expect(router.resolve(LlmTaskType.background), equals('gpt-4o-mini'));
      expect(router.resolve(LlmTaskType.transcription),
          equals('gpt-4o-mini'));
    });
  });

  group('Ollama with only the selected model pulled (#4229)', () {
    const router = ModelRouter(
      config: TaskModelConfig(),
      fallbackModelId: 'qwen3:8b',
      provider: LlmProvider.ollama,
      modelMetadata: {
        'qwen3:8b': AiModel(id: 'qwen3:8b', name: 'qwen3', provider: 'ollama'),
      },
    );

    test('no task targets a model that is not installed', () {
      for (final task in LlmTaskType.values) {
        expect(router.resolve(task), 'qwen3:8b', reason: task.name);
      }
      expect(router.resolveMultimodal(), 'qwen3:8b');
    });
  });

  group('LlmTaskType.fromFeature', () {
    test('maps known feature strings', () {
      expect(
        LlmTaskType.fromFeature('conversation_intent'),
        equals(LlmTaskType.classification),
      );
      expect(LlmTaskType.fromFeature('mentor'), equals(LlmTaskType.mentor));
      expect(LlmTaskType.fromFeature('tutor'), equals(LlmTaskType.tutor));
      // Syllabus topic-extraction is a classification task (ContentPipeline
      // uses the classification model); it must NOT fall into 'unknown'.
      expect(
        LlmTaskType.fromFeature('syllabus_topic_extraction'),
        equals(LlmTaskType.classification),
      );
      // 'teaching' is the live tutoring feature passed by ConversationManager;
      // it must classify as tutor, not fall into 'unknown'.
      expect(LlmTaskType.fromFeature('teaching'), equals(LlmTaskType.tutor));
      // Planner advisor (plan generation / adaptation) is invoked from mentor
      // agent tools (CreatePlanTool) during Mentor Mode planning journeys
      // (agent_must_read.md §54-67). Its tokens must attribute to the 'mentor'
      // task type so they are visible in the task-manager portal (Vision §0:
      // students must see and steer where tokens go), never 'unknown'.
      expect(
        LlmTaskType.fromFeature('planner_advisor_plan_generation'),
        equals(LlmTaskType.mentor),
      );
      expect(
        LlmTaskType.fromFeature('planner_advisor_plan_adaptation'),
        equals(LlmTaskType.mentor),
      );
      // The fallback path appends ' (fallback)'; it must still classify.
      expect(
        LlmTaskType.fromFeature('planner_advisor_plan_generation (fallback)'),
        equals(LlmTaskType.mentor),
      );
      // Image analysis during tutoring is a live visual-tutoring modality
      // (ConversationManager.processImage). Its tokens must attribute to the
      // tutor task type instead of leaking into the 'unknown' bucket, so the
      // prep-vs-live ratio and the task-manager portal stay accurate.
      expect(
        LlmTaskType.fromFeature('teaching_image_analysis'),
        equals(LlmTaskType.tutor),
      );
      // Conversation-memory compression is live summarization work, not an
      // unclassified 'general' chat turn.
      expect(
        LlmTaskType.fromFeature('conversation_memory_compression'),
        equals(LlmTaskType.summarization),
      );
      // Quick Guide is a teaching aid (just-in-time reference during a lesson),
      // so its tokens must attribute to the 'tutor' task type, not 'unknown'.
      expect(
        LlmTaskType.fromFeature('tutor_quick_guide'),
        equals(LlmTaskType.tutor),
      );
      expect(
        LlmTaskType.fromFeature('content_classification'),
        equals(LlmTaskType.classification),
      );
      expect(
        LlmTaskType.fromFeature('question_generation'),
        equals(LlmTaskType.generation),
      );
      expect(
        LlmTaskType.fromFeature('content_summarization'),
        equals(LlmTaskType.summarization),
      );
      expect(
        LlmTaskType.fromFeature('teaching_evaluation'),
        equals(LlmTaskType.evaluation),
      );
      expect(
        LlmTaskType.fromFeature('transcription'),
        equals(LlmTaskType.transcription),
      );
    });

    test('maps off-period prep features to background', () {
      // Vision Next-Term §4.1: prep tasks (PDF ingestion, question variants,
      // lesson pre-generation, embeddings, mastery refresh) are all off-period
      // background work. Mapping them to background ensures LlmUsageMeter
      // records them with a prep-category taskType, not null — so
      // PrepBudgetService.totalLiveTokens() does not mistakenly count prep
      // tokens as live.
      expect(LlmTaskType.fromFeature('pdf_ingestion'), equals(LlmTaskType.background));
      expect(LlmTaskType.fromFeature('question_variants'), equals(LlmTaskType.background));
      expect(LlmTaskType.fromFeature('lesson_prep'), equals(LlmTaskType.background));
      expect(LlmTaskType.fromFeature('embeddings'), equals(LlmTaskType.background));
      expect(LlmTaskType.fromFeature('mastery_refresh'), equals(LlmTaskType.background));
    });

    test('maps question_variant_generation to background (not generation)', () {
      // Regression guard: QuestionVariantService previously used the feature
      // string 'question_variant_generation', which fromFeature misclassified
      // as LlmTaskType.generation (live) because 'variant_generation' matched
      // the generation block before the prep-category block. The prep
      // features now check first, so even the older feature string maps to
      // background — actual prep tokens are never counted as live generation
      // (Vision Next-Term §0 token principle, §4.4 ratio).
      expect(
        LlmTaskType.fromFeature('question_variant_generation'),
        equals(LlmTaskType.background),
      );
      expect(
        LlmTaskType.fromFeature('question_variants'),
        equals(LlmTaskType.background),
      );
      // Sanity: genuine live generation features still map to generation.
      expect(
        LlmTaskType.fromFeature('question_generation'),
        equals(LlmTaskType.generation),
      );
    });

    test('returns null for unrecognized features', () {
      expect(LlmTaskType.fromFeature('weather_lookup'), isNull);
    });
  });

  group('ModelRouter OpenCode Go provider', () {
    test('uses selected model for classification, background, and multimodal', () {
      const router = ModelRouter(
        config: TaskModelConfig(),
        fallbackModelId: 'kimi-k3',
        provider: LlmProvider.openCodeGo,
      );
      expect(router.resolve(LlmTaskType.classification), equals('kimi-k3'));
      expect(router.resolve(LlmTaskType.background), equals('kimi-k3'));
      expect(router.resolve(LlmTaskType.transcription), equals('kimi-k3'));
      expect(router.resolveMultimodal(), equals('kimi-k3'));
    });

    test('falls back to kimi-k3 when no model is selected', () {
      const router = ModelRouter(
        config: TaskModelConfig(),
        fallbackModelId: '',
        provider: LlmProvider.openCodeGo,
      );
      expect(router.resolve(LlmTaskType.tutor), equals('kimi-k3'));
      expect(router.resolve(LlmTaskType.classification), equals('kimi-k3'));
      expect(router.resolveMultimodal(), equals('kimi-k3'));
    });

    test('uses provider model metadata for vision instead of keyword guessing', () {
      const router = ModelRouter(
        config: TaskModelConfig(transcriptionModelId: 'glm-5.3'),
        fallbackModelId: 'glm-5.3',
        provider: LlmProvider.openCodeGo,
        modelMetadata: {
          'glm-5.3': AiModel(
            id: 'glm-5.3',
            name: 'GLM-5.3',
            provider: 'OpenCode Go',
            supportsVision: false,
          ),
          'hy4-flash': AiModel(
            id: 'hy4-flash',
            name: 'Hy4 flash',
            provider: 'OpenCode Go',
            supportsVision: true,
          ),
        },
      );
      expect(router.resolve(LlmTaskType.transcription), equals('hy4-flash'));
      expect(router.resolveMultimodal(preferredModelId: 'glm-5.3'), equals('hy4-flash'));
      expect(router.resolveMultimodal(preferredModelId: 'hy4-flash'), equals('hy4-flash'));
    });
  });
}
