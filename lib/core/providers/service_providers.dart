import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/extraction/ocr_extractor.dart';
import 'package:studyking/core/data/hive_box_names.dart';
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
  final service = VoiceService();
  // The service owns broadcast StreamControllers (and possibly a speaking
  // TTS engine); close them whenever this container is torn down (#2019).
  ref.onDispose(service.dispose);
  return service;
});

final studentIdServiceProvider = Provider<StudentIdService>((ref) {
  return StudentIdService.shared;
});

final handwritingRecognitionServiceProvider =
    Provider<HandwritingRecognitionService>((ref) {
  final service = HandwritingRecognitionService();
  // The service owns broadcast StreamControllers; close them whenever this
  // container is torn down (#2019).
  ref.onDispose(service.dispose);
  return service;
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
    // Honor the student's OCR mode setting (fast = on-device first) just
    // like the ingestion path does, instead of always defaulting to
    // hybrid and potentially sending the image to the LLM (#1071).
    mode: ref.watch(ocrModeProvider),
    llmService: llmService,
    modelId: modelId,
    localeName: locale.languageCode,
  );
  // OcrExtractor.dispose() closes only a factory-created client it owns;
  // in production there is none (guarded downloads close their per-request
  // client), so this registers uniform cleanup rather than closing a
  // connection pool (#2636, #1603).
  ref.onDispose(ocrExtractor.dispose);
  return VisionInterpretationService(ocrExtractor: ocrExtractor);
});

final studentIdProvider = FutureProvider<String>((ref) async {
  final service = ref.read(studentIdServiceProvider);
  await service.init();
  final result = service.requireStudentId();
  if (result.isFailure) {
    // A missing identity must surface as an error, never as '' which
    // callers then treat as a valid owner (#2208).
    throw ResultReadError('Student id unavailable: ${result.error}',
        errorKind: result.errorKind);
  }
  return result.data!;
});

/// Synchronous view of the student id.
///
/// Startup opens the student-id box before the first frame (`main.dart`
/// awaits `studentIdService.init()`), so when the box is already open the
/// persisted id is read synchronously instead of returning `''` while
/// [studentIdProvider]'s future is pending (#410). An empty id here would
/// make cold-start flows record adherence, badge checks, mastery snapshots
/// and tutor sessions under the wrong student.
///
/// Only falls back to `''` when the box is not open yet; async callbacks
/// must still not trust a single synchronous read in that case and should
/// await `ref.read(studentIdProvider.future)` when empty (#765).
/// A failed identity load propagates as an error instead of masquerading
/// as '' (#2208). Synchronous `watch` consumers rebuild automatically once
/// the future resolves.
final studentIdValueProvider = Provider<String>((ref) {
  final id = ref.watch(studentIdProvider);
  return id.when(
    data: (value) => value,
    loading: () {
      if (!Hive.isBoxOpen(HiveBoxNames.studentId)) return '';
      final result = ref.watch(studentIdServiceProvider).requireStudentId();
      if (result.isFailure) {
        throw ResultReadError('Student id unavailable: ${result.error}',
            errorKind: result.errorKind);
      }
      return result.data!;
    },
    error: (error, stackTrace) => Error.throwWithStackTrace(error, stackTrace),
  );
});

/// The `read` member shared by [Ref] and [WidgetRef] (they have no common
/// supertype), so one resolver implementation serves providers and widgets.
typedef _ProviderRead = T Function<T>(ProviderListenable<T> provider);

/// Resolves the student id for an async action that must be attributed to
/// the real student, never a stale empty value.
///
/// [studentIdValueProvider] is `''` until the async load resolves (e.g. on
/// the very first read after a fresh launch), so this reads the synchronous
/// value first and awaits [studentIdProvider]'s future only while it is
/// empty (#765). The returned future can still complete with `''` when the
/// id cannot be resolved (e.g. a Hive failure): callers that must not write
/// under an empty id keep their explicit empty check.
Future<String> _resolveStudentId(_ProviderRead read) async {
  final studentId = read(studentIdValueProvider);
  if (studentId.isNotEmpty) return studentId;
  return read(studentIdProvider.future);
}

extension StudentIdResolver on WidgetRef {
  Future<String> requireStudentId() => _resolveStudentId(read);
}

extension StudentIdResolverRef on Ref {
  Future<String> requireStudentId() => _resolveStudentId(read);
}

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
