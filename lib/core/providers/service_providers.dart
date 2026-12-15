import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/data/extraction/ocr_extractor.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show localeProvider;
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/services/llm/model_router.dart' show LlmTaskType;
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/services/voice_service.dart';
import 'package:studyking/core/services/handwriting_recognition_service.dart';
import 'package:studyking/core/services/learning_method_analytics_service.dart';
import 'package:studyking/core/services/vision_interpretation_service.dart';

final voiceServiceProvider = Provider<VoiceService>((ref) {
  return VoiceService();
});

final studentIdServiceProvider = Provider<StudentIdService>((ref) {
  return StudentIdService.shared;
});

final handwritingRecognitionServiceProvider =
    Provider<HandwritingRecognitionService>((ref) {
  return HandwritingRecognitionService();
});

/// Creates the [http.Client] owned by each [OcrExtractor] built by
/// [visionInterpretationServiceProvider]. Overridable in tests with counting
/// fakes so a rebuild/container disposal can be verified to close the
/// previous client (#1070), mirroring `llmHttpClientFactoryProvider`.
final ocrHttpClientFactoryProvider = Provider<http.Client Function()>(
  (ref) => () => http.Client(),
);

final visionInterpretationServiceProvider =
    Provider<VisionInterpretationService>((ref) {
  final llmService = ref.watch(llmServiceProvider);
  final locale = ref.watch(localeProvider);
  // Image interpretation is multimodal work: resolve a model that is
  // guaranteed to accept images so a text-only selected model can never
  // silently receive student work.
  final router = ref.watch(modelRouterProvider);
  final modelId = router.resolveMultimodal(
    preferredModelId: router.resolve(LlmTaskType.transcription),
  );
  final httpClientFactory = ref.watch(ocrHttpClientFactoryProvider);
  final ocrExtractor = OcrExtractor(
    llmService: llmService,
    modelId: modelId,
    localeName: locale.languageCode,
    httpClient: httpClientFactory(),
    // This provider created the client via the factory, so it owns it:
    // disposing the service must close it instead of leaking a client on
    // every API-key/model/locale rebuild (#1070).
    ownsHttpClient: true,
  );
  final service = VisionInterpretationService(ocrExtractor: ocrExtractor);
  ref.onDispose(service.dispose);
  return service;
});

final studentIdProvider = FutureProvider<String>((ref) async {
  final service = ref.read(studentIdServiceProvider);
  await service.init();
  return service.getStudentId().data ?? '';
});

/// Synchronous view of the student id. Returns `''` until
/// [studentIdProvider]'s future resolves (e.g. on the very first read
/// after a fresh launch), so async callbacks must not trust a single
/// synchronous read: read this first and, when empty, await
/// `ref.read(studentIdProvider.future)` (#765). Synchronous `watch`
/// consumers rebuild automatically once the future resolves.
final studentIdValueProvider = Provider<String>((ref) {
  return ref.watch(studentIdProvider).valueOrNull ?? '';
});

/// The analytics service is created lazily without touching Hive: every
/// consumer (tutor start/end, mentor context, dashboard insights) awaits
/// `init()` itself, so constructing the provider can never throw before
/// `HiveInitializer` has run.
final learningMethodAnalyticsServiceProvider =
    Provider<LearningMethodAnalyticsService>((ref) {
  return LearningMethodAnalyticsService();
});
