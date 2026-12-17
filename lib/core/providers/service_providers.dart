import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/extraction/ocr_extractor.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show localeProvider;
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/ocr_provider.dart'
    show ocrModeProvider;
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
  final ocrExtractor = OcrExtractor(
    // Honor the student's OCR mode setting (fast = on-device only) just
    // like the ingestion path does, instead of always defaulting to
    // hybrid and potentially sending the image to the LLM (#1071).
    mode: ref.watch(ocrModeProvider),
    llmService: llmService,
    modelId: modelId,
    localeName: locale.languageCode,
  );
  return VisionInterpretationService(ocrExtractor: ocrExtractor);
});

final studentIdProvider = FutureProvider<String>((ref) async {
  final service = ref.read(studentIdServiceProvider);
  await service.init();
  final result = service.requireStudentId();
  if (result.isFailure) {
    // A missing identity must surface as an error, never as '' which
    // callers then treat as a valid owner (#2208).
    throw StateError('Student id unavailable: ${result.error}');
  }
  return result.data!;
});

/// Synchronous view of the student id.
///
/// Returns `''` only while [studentIdProvider] is loading (e.g. on the
/// very first read after a fresh launch), so async callbacks must not
/// trust a single synchronous read: read this first and, when empty,
/// await `ref.read(studentIdProvider.future)` (#765). A failed identity
/// load propagates as an error instead of masquerading as '' (#2208).
/// Synchronous `watch` consumers rebuild automatically once the future
/// resolves.
final studentIdValueProvider = Provider<String>((ref) {
  final id = ref.watch(studentIdProvider);
  return id.when(
    data: (value) => value,
    loading: () => '',
    error: (error, stackTrace) => Error.throwWithStackTrace(error, stackTrace),
  );
});

/// The analytics service is created lazily without touching Hive: every
/// consumer (tutor start/end, mentor context, dashboard insights) awaits
/// `init()` itself, so constructing the provider can never throw before
/// `HiveInitializer` has run.
final learningMethodAnalyticsServiceProvider =
    Provider<LearningMethodAnalyticsService>((ref) {
  return LearningMethodAnalyticsService();
});
