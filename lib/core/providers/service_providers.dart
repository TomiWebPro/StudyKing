import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/data/extraction/ocr_extractor.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show localeProvider;
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/ocr_provider.dart'
    show ocrModeProvider;
import 'package:studyking/core/services/instrumentation_service.dart';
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

/// Creates the HTTP client owned by [visionInterpretationServiceProvider]'s
/// OCR extractor. Overridable so tests can observe the client lifecycle: a
/// provider rebuild must close the client it created (#1603).
final ocrHttpClientFactoryProvider = Provider<http.Client Function()>(
  (ref) => http.Client.new,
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
  final ocrExtractor = OcrExtractor(
    // Honor the student's OCR mode setting (fast = on-device first) just
    // like the ingestion path does, instead of always defaulting to
    // hybrid and potentially sending the image to the LLM (#1071).
    mode: ref.watch(ocrModeProvider),
    llmService: llmService,
    modelId: modelId,
    localeName: locale.languageCode,
    httpClientFactory: ref.watch(ocrHttpClientFactoryProvider),
  );
  // The extractor owns the HTTP client it creates; close it whenever this
  // provider is rebuilt (llm/locale/model changes) or disposed (#1603).
  ref.onDispose(ocrExtractor.dispose);
  return VisionInterpretationService(ocrExtractor: ocrExtractor);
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

/// One long-lived mastery-improvement tracker for the whole app run.
///
/// The tracker remembers the previous mastery state per student/topic in
/// memory and only writes an improvement metric when a later state differs.
/// A fresh tracker per session discards that memory, so every metric is
/// silently dropped (#2448). Consumers that instrument mastery must share
/// this instance instead of constructing their own.
final masteryImprovementTrackerProvider =
    Provider<MasteryImprovementTracker>((ref) {
  return MasteryImprovementTracker();
});

/// The shared instrumentation service for mastery tracking. The dashboard
/// and the manual session tracker both read this provider, so they compare
/// against the same previous-state memory (#2448).
final instrumentationServiceProvider = Provider<InstrumentationService>((ref) {
  return InstrumentationService(
    improvementTracker: ref.watch(masteryImprovementTrackerProvider),
  );
});
