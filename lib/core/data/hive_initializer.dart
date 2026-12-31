// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:studyking/core/data/models/learning_preference_model.dart'
    show LearningPreference;
import 'package:studyking/core/data/models/mastery_state_model.dart'
    show MasteryState;
import 'package:studyking/core/data/models/question_mastery_state_model.dart'
    show QuestionMasteryState;
import 'package:studyking/core/data/models/question_model.dart' show Question;
import 'package:studyking/core/data/models/session_model.dart' show Session;
import 'package:studyking/core/data/models/source_model.dart' show Source;
import 'package:studyking/core/data/models/student_attempt_model.dart'
    show StudentAttempt;
import 'package:studyking/core/data/models/subject_model.dart' show Subject;
import 'package:studyking/core/data/models/topic_model.dart' show Topic;
import 'package:studyking/features/dashboard/data/models/badge_model.dart'
    show BadgeModel;
import 'package:studyking/features/flashcards/data/models/concept_map_model.dart'
    show ConceptMap;
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart'
    show Flashcard, FlashcardReviewState;
import 'package:studyking/features/flashcards/data/repositories/flashcard_review_state_repository.dart';
import 'package:studyking/features/flashcards/data/models/study_guide_model.dart'
    show StudyGuide;
import 'package:studyking/features/lessons/data/models/lesson_model.dart'
    show Lesson;
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart'
    show EngagementNudgeModel;
import 'package:studyking/features/planner/data/models/pending_action_model.dart'
    show PendingActionModel;
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart'
    show PersonalLearningPlan;
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart'
    show PlanAdherenceModel;
import 'package:studyking/features/planner/data/models/plan_advisor_suggestion_model.dart'
    show PlanAdvisorSuggestionModel;
import 'package:studyking/features/planner/data/models/roadmap_model.dart'
    show RoadmapModel;
import 'package:studyking/features/planner/data/models/student_availability_model.dart'
    show StudentAvailabilityModel;
import 'package:studyking/features/questions/data/models/question_evaluation_model.dart'
    show QuestionEvaluation;
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart'
    show TopicDependency;
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart'
    show ConversationMessage;
import 'package:studyking/features/teaching/data/models/lesson_feedback_model.dart'
    show LessonFeedbackModel;
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart'
    show LessonRecapModel;
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart'
    show TutorSession;

import 'package:hive_flutter/hive_flutter.dart';
import 'models/mastery_improvement_metric_model.dart';
import '../errors/result.dart';
import '../errors/data_failure.dart';
import '../utils/logger.dart';
import 'database_migration.dart';
import 'hive_box_names.dart';
import 'hive_type_ids.dart';

/// Why the Hive data key could not be used.
///
/// Only the permanent kinds justify offering an in-app data reset: for
/// them the key cannot come back by retrying. [unreadable] and
/// [unwritable] stay retry-only because a Keystore error is often
/// transient (device still locked, key temporarily invalidated) and
/// [docs/storage.md] says never to reset on a read failure (#1698,
/// #3403).
enum HiveKeyFailureKind {
  /// No key is stored on this device although encrypted data exists.
  missingKey,

  /// Secure storage could not be read (often transient).
  unreadable,

  /// A freshly provisioned key could not be written back.
  unwritable,

  /// Encrypted boxes exist but the encryption manifest is gone.
  manifestMissing,

  /// The stored key does not decrypt the existing manifest/boxes.
  keyMismatch;

  /// Whether retrying can never succeed without external data (the
  /// original device key or a backup): the data is unreadable with the
  /// current key, so a confirmed reset is a legitimate exit.
  bool get isPermanent =>
      this == missingKey || this == manifestMissing || this == keyMismatch;
}

/// The Hive data key is missing, unreadable, or cannot decrypt the
/// existing boxes.
///
/// [message] is user-facing: the startup error screen shows it next to a
/// retry action, because a Keystore error is often transient (device still
/// locked, key temporarily invalidated) and retrying after the device is
/// unlocked can succeed. Encrypted boxes are never deleted in this state
/// (#1698). [kind] lets the startup UI distinguish the permanent cases,
/// where it may additionally offer a confirmed local-data reset (#3403).
class HiveKeyUnavailableException implements Exception {
  final String message;
  final HiveKeyFailureKind kind;
  final Object? cause;

  const HiveKeyUnavailableException(this.message, this.kind, [this.cause]);

  const HiveKeyUnavailableException.missingKey()
    : this(
        'Your encrypted study data cannot be opened because its storage '
        'key is missing from this device. Retry after unlocking the '
        'device. If the key was lost, restore the app data from a device '
        'backup.',
        HiveKeyFailureKind.missingKey,
      );

  HiveKeyUnavailableException.unreadable(Object cause)
    : this(
        'Your encrypted study data cannot be opened because its storage '
        'key is unavailable. Retry after unlocking the device.',
        HiveKeyFailureKind.unreadable,
        cause,
      );

  const HiveKeyUnavailableException.unwritable()
    : this(
        'The storage key for your study data could not be saved on this '
        'device. Retry after unlocking the device.',
        HiveKeyFailureKind.unwritable,
      );

  const HiveKeyUnavailableException.manifestMissing()
    : this(
        'Encrypted study data exists on this device but its encryption '
        'manifest is missing. Restore the original device key or the app '
        'data from a backup. A new key will not be created over it.',
        HiveKeyFailureKind.manifestMissing,
      );

  HiveKeyUnavailableException.keyMismatch(Object cause)
    : this(
        'Your encrypted study data cannot be opened because the storage '
        'key on this device does not match the existing data. Restore the '
        'original device key or the app data from a backup.',
        HiveKeyFailureKind.keyMismatch,
        cause,
      );

  @override
  String toString() => '$message${cause == null ? '' : ' ($cause)'}';
}

/// Records preserved in quarantine because the encryption migration could
/// not read them (#3817).
///
/// Each entry describes one `<box>_sk_quarantine` box next to the original
/// box. Quarantine boxes are encrypted with the same key as the study data,
/// so preserved records never stay on disk in plaintext.
class HiveQuarantineEntry {
  /// Name of the box whose records were quarantined.
  final String boxName;

  /// Number of preserved entries in the quarantine box.
  final int recordCount;

  const HiveQuarantineEntry({required this.boxName, required this.recordCount});
}

/// Outcome of [HiveInitializer.retryQuarantinedRecords].
class HiveQuarantineRepairReport {
  /// Records that could be moved back into their box.
  final int repaired;

  /// Records that still cannot be read by their box and stay quarantined.
  final int remaining;

  const HiveQuarantineRepairReport({
    required this.repaired,
    required this.remaining,
  });

  /// Whether nothing is left in quarantine.
  bool get isComplete => remaining == 0;
}

class HiveInitializer {
  static final Logger _logger = const Logger('HiveInitializer');
  static final _opening = <String, Future<Box<dynamic>>>{};
  static Future<void>? _starting;

  // Legacy/heterogeneous stores (settings, profile, answers, progress,
  // tasks and serialized job/result maps) deliberately use dynamic.
  static void visitBoxes(void Function<T>(String name) visit) {
    visit<dynamic>(HiveBoxNames.agentMemory);
    visit<dynamic>(HiveBoxNames.answers);
    visit<StudentAttempt>(HiveBoxNames.attempts);
    visit<BadgeModel>(HiveBoxNames.badges);
    visit<ConversationMessage>(HiveBoxNames.conversations);
    visit<EngagementNudgeModel>(HiveBoxNames.engagementNudges);
    visit<String>(HiveBoxNames.focusSessions);
    visit<PersonalLearningPlan>(HiveBoxNames.learningPlans);
    visit<String>(HiveBoxNames.planContext);
    visit<dynamic>(HiveBoxNames.lessonBlocks);
    visit<Lesson>(HiveBoxNames.lessons);
    visit<MasteryState>(HiveBoxNames.masteryStates);
    visit<MasteryImprovementMetric>(HiveBoxNames.masteryImprovementMetrics);
    visit<PendingActionModel>(HiveBoxNames.pendingActions);
    visit<PlanAdherenceModel>(HiveBoxNames.planAdherence);
    visit<dynamic>(HiveBoxNames.planAdherenceMetrics);
    visit<dynamic>(HiveBoxNames.progress);
    visit<Question>(HiveBoxNames.questions);
    visit<QuestionMasteryState>(HiveBoxNames.questionMasteryStates);
    visit<QuestionEvaluation>(HiveBoxNames.questionEvaluations);
    visit<RoadmapModel>(HiveBoxNames.roadmaps);
    visit<String>(HiveBoxNames.sessions);
    visit<Session>(HiveBoxNames.sessionsTyped);
    visit<dynamic>(HiveBoxNames.sessionDrafts);
    visit<dynamic>(HiveBoxNames.settings);
    visit<dynamic>(HiveBoxNames.profile);
    visit<Source>(HiveBoxNames.sources);
    visit<Subject>(HiveBoxNames.subjects);
    visit<dynamic>(HiveBoxNames.tasks);
    visit<TopicDependency>(HiveBoxNames.topicDependencies);
    visit<Topic>(HiveBoxNames.topics);
    visit<TutorSession>(HiveBoxNames.tutorSessions);
    visit<StudentAvailabilityModel>(HiveBoxNames.studentAvailability);
    visit<dynamic>(HiveBoxNames.llmTasks);
    visit<dynamic>(HiveBoxNames.llmUsageRecords);
    visit<dynamic>(HiveBoxNames.examResults);
    visit<dynamic>(HiveBoxNames.studentId);
    visit<dynamic>(HiveBoxNames.dashboardLayoutPrefs);
    visit<PlanAdvisorSuggestionModel>(HiveBoxNames.planAdvisorSuggestions);
    visit<int>(HiveBoxNames.dbVersion);
    visit<Flashcard>(HiveBoxNames.flashcards);
    visit<FlashcardReviewState>(HiveBoxNames.flashcardReviewStates);
    visit<StudyGuide>(HiveBoxNames.studyGuides);
    visit<ConceptMap>(HiveBoxNames.conceptMaps);
    visit<LearningPreference>(HiveBoxNames.learningPreferences);
    visit<Map>(HiveBoxNames.llmResponseCache);
    visit<Map>(HiveBoxNames.webScraperCache);
    visit<LessonFeedbackModel>(HiveBoxNames.lessonFeedback);
    visit<LessonRecapModel>(HiveBoxNames.lessonRecaps);
    visit<dynamic>(HiveBoxNames.idleTasks);
    visit<dynamic>(HiveBoxNames.bulkIngestionJobs);
    visit<dynamic>(HiveBoxNames.chunkEmbeddings);
    visit<dynamic>(HiveBoxNames.restoreJournal);
  }

  static final _types = _schema();
  static Map<String, Type> _schema() {
    final result = <String, Type>{};
    visitBoxes(<T>(String name) {
      result[name.toLowerCase()] = T;
    });
    return result;
  }

  /// Startup and lazy users share the same in-flight open, even on web.
  static Future<Box<T>> box<T>(String name) async {
    final key = name.toLowerCase();
    final expected = _types[key];
    if (expected != null && expected != T) {
      throw HiveError('Expected Box<$expected> for $name, got Box<$T>');
    }
    // Join an in-flight open before the raw-open fast path: during the
    // plaintext -> encrypted upgrade the legacy plaintext box is open under
    // the canonical name, and handing it out would let writes be lost when
    // it is closed and deleted (#1404).
    final inFlight = _opening[key];
    if (inFlight != null) return await inFlight as Box<T>;
    if (Hive.isBoxOpen(name)) return Hive.box<T>(name);
    final opening = _opening[key] ??= _openEncrypted<T>(key);
    try {
      return await opening as Box<T>;
    } finally {
      if (identical(_opening[key], opening)) _opening.remove(key);
    }
  }

  // Hive 2.2 reports a failed open both through its returned Future and
  // an internal completer with no listeners. Forward the failure once.
  static Future<Box<T>> _open<T>(
    String name,
    HiveCipher? encryptionCipher, {
    bool crashRecovery = false,
  }) {
    final result = Completer<Box<T>>();
    Object? reported;
    void fail(Object error, StackTrace stack) {
      if (!result.isCompleted) {
        reported = error;
        result.completeError(error, stack);
      } else if (!identical(error, reported)) {
        // Hive reports a failed open twice (its Future and an internal
        // completer). Anything else after the result settled is a
        // secondary cleanup error, e.g. its unawaited close racing with an
        // already-deleted lock file; log it instead of crashing the zone.
        _logger.w('Secondary error while opening Hive box $name', error, stack);
      }
    }

    runZonedGuarded(() async {
      try {
        result.complete(
          await Hive.openBox<T>(
            name,
            encryptionCipher: encryptionCipher,
            crashRecovery: crashRecovery,
          ),
        );
      } catch (error, stack) {
        fail(error, stack);
      }
    }, fail);
    return result.future;
  }

  /// Overrides the phase-2 manifest flush in migration ordering tests.
  @visibleForTesting
  static Future<void> Function(Box<int> manifest)? migrationPhaseTwoFlushForTest;

  /// Boxes whose corrupt trailing frame had to be dropped by crash
  /// recovery in this process (#1459). Recovery keeps the complete
  /// records, so startup proceeds normally, but a recovered box was
  /// corrupt: schema validation must still report it as invalid instead
  /// of passing on the repaired open alone (#795).
  static final Set<String> _recoveredBoxes = <String>{};

  /// Whether [name] was opened through crash recovery in this process.
  static bool wasRecovered(String name) =>
      _recoveredBoxes.contains(name.toLowerCase());

  /// Opens a data or staging box whose key the manifest has already
  /// validated.
  ///
  /// An interrupted write leaves a partial trailing frame in the box file.
  /// Hive detects it, but with crash recovery disabled it refuses to open
  /// the box forever, so every later launch fails on the same file. Retry
  /// once with crash recovery, which truncates only the partial trailing
  /// frame and keeps every complete record before it. The manifest open and
  /// the plaintext probe stay strict on purpose: a wrong key must never
  /// truncate data.
  static Future<Box<T>> _openRecoverable<T>(
    String name,
    HiveCipher? encryptionCipher,
  ) async {
    try {
      return await _open<T>(name, encryptionCipher);
    } on HiveError catch (e) {
      if (!_isCorruptBoxError(e)) rethrow;
      _logger.w(
        'Box $name has a corrupt trailing frame; retrying with Hive crash '
        'recovery (the incomplete frame is dropped, earlier records kept)',
        e,
      );
      final box = await _open<T>(name, encryptionCipher, crashRecovery: true);
      _recoveredBoxes.add(name.toLowerCase());
      return box;
    }
  }

  static bool _isCorruptBoxError(HiveError error) {
    final message = error.message.toLowerCase();
    return message.contains('checksum') || message.contains('corrupted');
  }

  static const _manifestName = 'sk_cipher_v1';
  static const _keyName = 'studyking_data_key_v1';

  /// Byte length [HiveAesCipher] requires (256-bit AES key).
  static const _keyLengthBytes = 32;
  static Future<({Box<int> manifest, List<int> key})>? _unlocking;

  /// Dedicated secure storage for the Hive data key.
  ///
  /// Deliberately isolated from the API-key storage: a Keystore
  /// decryption error while reading a provider key must never be able to
  /// delete the key that decrypts every Hive box (#1698). `resetOnError:
  /// false` stops the Android plugin from wiping entries on a decryption
  /// failure, and the separate storage namespace isolates this key from
  /// any reset the API-key store may still perform in its own namespace.
  @visibleForTesting
  static const dataKeyStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      storageNamespace: 'studyking_data_key',
    ),
  );

  /// Where builds before the isolation stored the Hive key (next to the
  /// API keys). Only read to migrate the key; `resetOnError` is disabled
  /// so the migration read cannot wipe it either.
  static const _legacyDataKeyStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );

  /// Reads the Hive data key, migrating the one written by older builds
  /// into [dataKeyStorage] on first run after the update.
  static Future<String?> _readDataKey() => _readDataKeyFrom(
    dataKeyStorage,
    _legacyDataKeyStorage,
    // Only Android gives the isolated storage its own namespace. On other
    // platforms both instances address the same underlying entry, so
    // "cleaning up" a legacy copy found next to a current key would delete
    // the live key.
    retryLegacyCleanup:
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
  );

  /// [readDataKeyForTest] lets tests inject storages into the migration
  /// logic without touching the real secure storage.
  @visibleForTesting
  static Future<String?> readDataKeyForTest({
    required FlutterSecureStorage dataKeyStorage,
    required FlutterSecureStorage legacyDataKeyStorage,
    bool retryLegacyCleanup = true,
  }) => _readDataKeyFrom(
    dataKeyStorage,
    legacyDataKeyStorage,
    retryLegacyCleanup: retryLegacyCleanup,
  );

  /// Migrates a legacy key into the isolated storage.
  ///
  /// Only a failed write or verification of the migrated key is fatal: the
  /// key is then the only way to decrypt the boxes. Deleting the legacy
  /// copy is best-effort (#3517) because the verified copy is already
  /// usable, and it is retried on later launches while it still exists.
  static Future<String?> _readDataKeyFrom(
    FlutterSecureStorage dataKey,
    FlutterSecureStorage legacyDataKey, {
    required bool retryLegacyCleanup,
  }) async {
    String? current;
    try {
      current = await dataKey.read(key: _keyName);
    } catch (e) {
      _logger.w('Failed to read the Hive data key from secure storage', e);
      throw HiveKeyUnavailableException.unreadable(e);
    }
    if (current != null) {
      // A previous migration may have failed to delete the legacy copy;
      // retry that cleanup without ever blocking startup on it.
      if (retryLegacyCleanup) {
        await _deleteLegacyDataKey(legacyDataKey, 'after an earlier migration');
      }
      return current;
    }
    String? legacy;
    try {
      legacy = await legacyDataKey.read(key: _keyName);
    } catch (e) {
      // Cannot tell "no legacy key" from "unreadable legacy key"; a null
      // return would provision a fresh key over existing encrypted data.
      _logger.w('Failed to read the legacy Hive data key', e);
      throw HiveKeyUnavailableException.unreadable(e);
    }
    if (legacy == null) return null;
    try {
      await dataKey.write(key: _keyName, value: legacy);
      final migrated = await dataKey.read(key: _keyName);
      if (migrated != legacy) {
        // Keep the key that is known to open the data, and drop the bad copy
        // so the next launch copies it again (#4009).
        _logger.w('The copied Hive data key does not match the original');
        await dataKey.delete(key: _keyName);
        return legacy;
      }
    } catch (e) {
      _logger.w('Failed to migrate the Hive data key to isolated storage', e);
      throw HiveKeyUnavailableException.unreadable(e);
    }
    await _deleteLegacyDataKey(legacyDataKey, 'after migration');
    return legacy;
  }

  /// Drops the legacy copy once the isolated one is verified, so an
  /// API-key storage reset can no longer take the data key with it.
  ///
  /// Never fatal: a failure here leaves the verified key usable and the
  /// cleanup is retried on the next launch (#3517).
  static Future<void> _deleteLegacyDataKey(
    FlutterSecureStorage legacyDataKey,
    String reason,
  ) async {
    try {
      if (await legacyDataKey.read(key: _keyName) == null) return;
      await legacyDataKey.delete(key: _keyName);
    } catch (e, stack) {
      _logger.w(
        'Failed to delete the legacy Hive data key ($reason); '
        'will retry on a later launch',
        e,
        stack,
      );
    }
  }

  static Future<({Box<int> manifest, List<int> key})> _unlock() async {
    final hasManifest = await Hive.boxExists(_manifestName);
    var encoded = await _readDataKey();
    if (encoded == null) {
      if (hasManifest) {
        throw const HiveKeyUnavailableException.missingKey();
      }
      // Without a manifest, existing boxes are only legacy plaintext on a
      // genuine pre-encryption upgrade. If they cannot be opened without
      // a cipher they are encrypted data whose manifest/key was lost:
      // provisioning a fresh key would make them unreadable (#337).
      if (!await _allExistingBoxesArePlaintext()) {
        throw const HiveKeyUnavailableException.manifestMissing();
      }
      encoded = base64Encode(Hive.generateSecureKey());
      try {
        await dataKeyStorage.write(key: _keyName, value: encoded);
        if (await dataKeyStorage.read(key: _keyName) != encoded) {
          throw const HiveKeyUnavailableException.unwritable();
        }
      } on HiveKeyUnavailableException {
        rethrow;
      } catch (e) {
        _logger.w('Failed to provision the Hive data key', e);
        throw HiveKeyUnavailableException.unreadable(e);
      }
    } else if (!hasManifest && !await _allExistingBoxesArePlaintext()) {
      // The key survived but the manifest did not; the boxes are still
      // encrypted and must not be opened as plaintext.
      throw const HiveKeyUnavailableException.manifestMissing();
    }
    // A mangled stored value must be classified before use (#3981): a raw
    // FormatException or ArgumentError would escape as a generic startup
    // error with a retry that can never succeed, while the key is in fact
    // permanently unusable and the confirmed reset is the legitimate exit.
    final List<int> key;
    try {
      key = base64Decode(encoded);
    } on FormatException catch (e) {
      _logger.w('Stored Hive data key is not valid base64', e);
      throw HiveKeyUnavailableException.keyMismatch(e);
    }
    if (key.length != _keyLengthBytes) {
      final error = ArgumentError.value(
        key.length,
        'dataKey.length',
        'must be $_keyLengthBytes bytes',
      );
      _logger.w('Stored Hive data key has an invalid length', error);
      throw HiveKeyUnavailableException.keyMismatch(error);
    }
    // Hive recovery can truncate undecodable frames on a key mismatch.
    try {
      final manifest = await _open<int>(_manifestName, HiveAesCipher(key));
      return (manifest: manifest, key: key);
    } catch (e) {
      _logger.w('Failed to open the encrypted Hive manifest', e);
      if (e is HiveError) {
        throw HiveKeyUnavailableException.keyMismatch(e);
      }
      throw HiveKeyUnavailableException.unreadable(e);
    }
  }

  /// True when every existing data box can be opened without a cipher,
  /// i.e. this is a genuine pre-encryption install.
  ///
  /// A box that exists but cannot be opened as plaintext means encrypted
  /// data remains while the manifest is gone; callers must abort instead
  /// of treating it as legacy plaintext (#337).
  static Future<bool> _allExistingBoxesArePlaintext() async {
    for (final name in _types.keys) {
      if (Hive.isBoxOpen(name) || !await Hive.boxExists(name)) continue;
      Box<dynamic>? opened;
      try {
        opened = await _open<dynamic>(name, null);
      } catch (e) {
        _logger.w('Existing box $name cannot be opened as plaintext', e);
        return false;
      } finally {
        await opened?.close();
      }
    }
    return true;
  }

  // Per-box phases stored in the manifest box.
  static const _phaseStaged = 1;
  static const _phaseEncrypted = 2;

  // Migration gave up; the legacy plaintext box is kept and not retried.
  static const _phaseMigrationFailed = 3;

  /// Suffix of the encrypted box preserving records the migration could not
  /// read (#3817). Never opened as plaintext.
  static String _quarantineName(String name) => '${name}_sk_quarantine';

  /// Whether the encryption manifest is open, i.e. the app already unlocked
  /// the study data. Used to skip quarantine reads before startup.
  static bool get storageIsUnlocked => Hive.isBoxOpen(_manifestName);

  static Future<({Box<int> manifest, List<int> key})> _vault() async {
    final unlocking = _unlocking ??= _unlock();
    return _awaitUnlock(unlocking);
  }

  /// The already-open box [name], recovered with its exact type.
  ///
  /// [Hive.box] rejects any other type argument even when the box is open,
  /// and the opened type is only known from [visitBoxes].
  static Box<dynamic>? _openedBox(String name) {
    if (!Hive.isBoxOpen(name)) return null;
    Box<dynamic>? opened;
    visitBoxes(<T>(String boxName) {
      if (boxName.toLowerCase() == name) {
        opened = Hive.box<T>(boxName);
      }
    });
    return opened;
  }

  /// Opens the quarantine box of [name] with the study-data cipher.
  ///
  /// A plaintext quarantine would leak exactly the records the migration is
  /// encrypting, so this always uses [cipher].
  static Future<Box<dynamic>?> _openQuarantine(
    String name,
    HiveCipher cipher,
  ) async {
    try {
      return await _open<dynamic>(_quarantineName(name), cipher);
    } catch (e, stack) {
      _logger.w('Failed to open the quarantine box of "$name"', e, stack);
      return null;
    }
  }

  /// Preserves [value] under [key] in [quarantine].
  ///
  /// Returns whether it was preserved.
  static Future<bool> _quarantineValue(
    Box<dynamic>? quarantine,
    dynamic key,
    dynamic value,
    String name,
  ) async {
    if (quarantine == null) return false;
    try {
      await quarantine.put(key, value);
      await quarantine.flush();
      return true;
    } catch (e, stack) {
      _logger.w(
        'Failed to preserve record "$key" of box "$name" in quarantine',
        e,
        stack,
      );
      return false;
    }
  }

  static Future<Box<T>> _openEncrypted<T>(String name) async {
    if (!Hive.isBoxOpen(_manifestName) && _opening.isEmpty) _unlocking = null;
    final unlocking = _unlocking ??= _unlock();
    final vault = await _awaitUnlock(unlocking);
    final manifest = vault.manifest;
    final cipher = HiveAesCipher(vault.key);
    final staging = '${name}_sk_staging';
    var phase = manifest.get(name);
    if (phase == null) {
      if (await Hive.boxExists(name)) {
        // Only the pre-encryption upgrade reads plaintext. Never open a
        // failed encrypted box as plaintext, or allow recovery to truncate it.
        phase = await _migratePlaintextBox<T>(name, staging, manifest, cipher);
      } else {
        await manifest.put(name, _phaseEncrypted);
        await manifest.flush();
        phase = _phaseEncrypted;
      }
    }
    if (phase == _phaseStaged) {
      phase = await _finishMigration<T>(name, staging, manifest, cipher);
    }
    var keepStagingThisRun = false;
    if (phase == _phaseEncrypted &&
        !await Hive.boxExists(name) &&
        await Hive.boxExists(staging)) {
      // The manifest says the migration finished (phase 2) but the canonical
      // box is gone while the staging copy still holds the only data.
      // Deleting staging here would silently continue with an empty box
      // (#2394): restore from it instead, reusing the quarantine-aware
      // migration finish so unreadable records are preserved, not lost.
      _logger.w(
        'Canonical box $name is missing but its staging copy exists; '
        'restoring from staging instead of discarding it',
      );
      phase = await _finishMigration<T>(name, staging, manifest, cipher);
      // Keep the staging copy for this run: the next successful open
      // deletes it once the restored box is on disk.
      keepStagingThisRun = true;
    }
    if (!keepStagingThisRun && await Hive.boxExists(staging)) {
      await Hive.deleteBoxFromDisk(staging);
    }
    if (phase == _phaseMigrationFailed) {
      return _openRecoverable<T>(name, null);
    }
    return _openRecoverable<T>(name, cipher);
  }

  /// Waits for the shared unlock, dropping it from the cache on failure so
  /// a corrected key can be retried without restarting the process (#796).
  static Future<({Box<int> manifest, List<int> key})> _awaitUnlock(
    Future<({Box<int> manifest, List<int> key})> unlocking,
  ) async {
    try {
      return await unlocking;
    } catch (_) {
      if (identical(_unlocking, unlocking)) _unlocking = null;
      rethrow;
    }
  }

  /// Encrypts a legacy plaintext box into [staging].
  ///
  /// One unreadable record must not abort startup and must not keep the whole
  /// box in plaintext: the record is preserved in the encrypted quarantine box
  /// and the readable records still migrate. Only when a record can neither be
  /// read nor preserved is the original box kept intact (#786, #3817).
  static Future<int> _migratePlaintextBox<T>(
    String name,
    String staging,
    Box<int> manifest,
    HiveCipher cipher,
  ) async {
    // The plaintext box is only copied, never used as T, so opening it as
    // dynamic lets a wrong-typed record reach the typed quarantine below
    // instead of failing the whole box.
    final old = await _openRecoverable<dynamic>(name, null);
    Box<dynamic>? quarantine;
    var failed = 0;
    var preserved = 0;
    try {
      if (await Hive.boxExists(staging)) {
        await Hive.deleteBoxFromDisk(staging);
      }
      final copy = await _openRecoverable<List>(staging, cipher);
      try {
        for (final key in old.keys.toList()) {
          try {
            await copy.put(key, [_wrapForMigration(old.get(key))]);
          } catch (e, stack) {
            failed++;
            _logger.w(
              'Skipping unreadable record "$key" of box $name while '
              'encrypting it',
              e,
              stack,
            );
            quarantine ??= await _openQuarantine(name, cipher);
            dynamic value;
            var readable = true;
            try {
              value = old.get(key);
            } catch (_) {
              readable = false;
            }
            if (readable &&
                await _quarantineValue(quarantine, key, value, name)) {
              preserved++;
            }
          }
        }
        await copy.flush();
      } finally {
        await copy.close();
      }
      if (failed > preserved) {
        _logger.w(
          'Encryption migration of box $name could not preserve $failed '
          'record(s); keeping the original plaintext box',
        );
        await manifest.put(name, _phaseMigrationFailed);
        await manifest.flush();
        return _phaseMigrationFailed;
      }
      if (failed > 0) {
        _logger.w(
          'Encryption migration of box $name preserved $failed unreadable '
          'record(s) in quarantine',
        );
      }
      await manifest.put(name, _phaseStaged);
      await manifest.flush();
      return _phaseStaged;
    } finally {
      await old.close();
    }
  }

  /// Wrapping each value lets HiveObject instances be rehydrated without
  /// attaching them to a second box.
  static dynamic _wrapForMigration(dynamic value) {
    if (value case final SettingsBox settings) {
      return {
        ...settings.toJson(),
        'apiKey': settings.apiKey,
        'backupApiKey': settings.backupApiKey,
      };
    }
    return value;
  }

  /// Swaps a fully staged encrypted box into place.
  ///
  /// Unreadable staging values are preserved in the encrypted quarantine box
  /// instead of aborting startup, and the original box is only deleted once
  /// every value was either migrated or preserved (#786, #3817).
  static Future<int> _finishMigration<T>(
    String name,
    String staging,
    Box<int> manifest,
    HiveCipher cipher,
  ) async {
    if (!await Hive.boxExists(staging)) {
      if (!await Hive.boxExists(name)) {
        throw StateError('Missing storage migration data');
      }
      _logger.w(
        'Missing migration staging for box $name; keeping the original box',
      );
      await manifest.put(name, _phaseMigrationFailed);
      await manifest.flush();
      return _phaseMigrationFailed;
    }
    final copy = await _openRecoverable<List>(staging, cipher);
    final data = <dynamic, T>{};
    Box<dynamic>? quarantine;
    var failed = 0;
    var preserved = 0;
    try {
      for (final key in copy.keys.toList()) {
        dynamic value;
        var unreadable = false;
        try {
          final wrapped = copy.get(key);
          value = wrapped is List && wrapped.length == 1
              ? wrapped.first
              : wrapped;
        } catch (e, stack) {
          unreadable = true;
          _logger.w(
            'Skipping unreadable record "$key" of staging box $staging',
            e,
            stack,
          );
        }
        if (!unreadable && value is T) {
          data[key] = value;
          continue;
        }
        failed++;
        if (!unreadable) {
          _logger.w('Skipping unreadable record "$key" of staging box $staging');
        }
        quarantine ??= await _openQuarantine(name, cipher);
        if (!unreadable &&
            await _quarantineValue(quarantine, key, value, name)) {
          preserved++;
        }
      }
    } finally {
      await copy.close();
    }
    if (failed > preserved && await Hive.boxExists(name)) {
      _logger.w(
        'Migration of box $name could not preserve $failed record(s); '
        'keeping the original box',
      );
      await manifest.put(name, _phaseMigrationFailed);
      await manifest.flush();
      return _phaseMigrationFailed;
    }
    if (failed > 0) {
      _logger.w(
        'Migration of box $name preserved $failed unreadable record(s) '
        'in quarantine',
      );
    }
    await Hive.deleteBoxFromDisk(name);
    final target = await _openRecoverable<T>(name, cipher);
    try {
      await target.putAll(data);
      await target.flush();
      await manifest.put(name, _phaseEncrypted);
      final flush = migrationPhaseTwoFlushForTest;
      if (flush == null) {
        await manifest.flush();
      } else {
        await flush(manifest);
      }
    } finally {
      await target.close();
    }
    return _phaseEncrypted;
  }

  static Future<void> initialize() =>
      _starting ??= _initialize().whenComplete(() => _starting = null);

  /// Opens every box in [opens] independently so one unopenable box cannot
  /// abort the remaining opens, then runs [migrate] with the set of boxes
  /// that failed (so it can run only the migrations whose boxes are
  /// healthy). Throws a combined [StateError] afterwards if any open or
  /// the migration itself failed.
  @visibleForTesting
  static Future<void> openIsolatedlyAndMigrate(
    Map<String, Future<dynamic> Function()> opens, {
    required Future<void> Function(Set<String> failedBoxes) migrate,
  }) async {
    final failed = <String>{};
    Object? keyVaultError;
    StackTrace? keyVaultStack;
    await Future.wait(opens.entries.map((entry) async {
      try {
        await entry.value();
      } catch (error, stack) {
        failed.add(entry.key);
        _logger.w('Failed to open box "${entry.key}"', error, stack);
        if (error is HiveKeyUnavailableException) {
          keyVaultError = error;
          keyVaultStack = stack;
        }
      }
    }));
    var migrationFailed = false;
    Object? migrationError;
    StackTrace? migrationStack;
    try {
      await migrate(failed);
    } catch (error, stack) {
      migrationFailed = true;
      migrationError = error;
      migrationStack = stack;
      _logger.w('Database migration failed', error, stack);
    }
    if (keyVaultError != null) {
      // The storage key itself is unusable: keep the user-facing key-vault
      // error (the startup error screen offers retry for it, #1698/#787)
      // instead of burying it in the aggregated StateError.
      Error.throwWithStackTrace(
        keyVaultError!,
        keyVaultStack ?? StackTrace.current,
      );
    }
    if (migrationError is UnsupportedDatabaseVersionException) {
      // A downgrade explains itself on the startup error screen (#2417):
      // keep the typed exception instead of burying its user-facing
      // message in the aggregated StateError.
      Error.throwWithStackTrace(
        migrationError,
        migrationStack ?? StackTrace.current,
      );
    }
    if (failed.isNotEmpty || migrationFailed) {
      // A storage read failed at startup: keep it a StateError for the
      // startup error screen, but as a ResultReadError so the structured
      // error kind survives for retry classification (#3345).
      throw ResultReadError(
        'Hive initialization incomplete: failed boxes '
        '[${failed.join(', ')}]'
        '${migrationFailed ? '; migrations failed' : ''}',
      );
    }
  }

  static Future<void> _initialize() async {
    _recoveredBoxes.clear();
    registerAdapters();
    final opens = <String, Future<dynamic> Function()>{};
    visitBoxes(<T>(String name) {
      opens[name] = () => box<T>(name);
    });
    await openIsolatedlyAndMigrate(opens, migrate: migrateOpenedBoxes);
    _logger.i('Hive initialized successfully with migrations');
  }

  /// Runs the post-open migrations for the boxes that opened healthy.
  ///
  /// Split out of [_initialize] so tests can drive the real gating (a failed
  /// session box skips [DatabaseMigration], a failed lesson-recap box skips
  /// the `recaps45` marker) without faking Hive box opens.
  @visibleForTesting
  static Future<void> migrateOpenedBoxes(Set<String> failed) async {
    bool healthy(String name) =>
        !failed.contains(name) && Hive.isBoxOpen(name);
    if (kIsWeb && healthy(HiveBoxNames.llmResponseCache)) {
      await Hive.box<Map>(HiveBoxNames.llmResponseCache).clear();
    }
    // Expired pages must go even if their URL is never requested again (#561).
    if (healthy(HiveBoxNames.webScraperCache)) {
      final pages = Hive.box<Map>(HiveBoxNames.webScraperCache);
      final now = DateTime.now().millisecondsSinceEpoch;
      final expired = pages.keys.where((key) {
        final expiry = pages.get(key)?['expiresAt'];
        return expiry is! int || expiry <= now;
      }).toList();
      if (expired.isNotEmpty) await pages.deleteAll(expired);
    }
    final sessionBoxes = [
      HiveBoxNames.dbVersion,
      HiveBoxNames.sessions,
      HiveBoxNames.focusSessions,
      HiveBoxNames.sessionsTyped,
    ];
    Object? migrationError;
    StackTrace? migrationStack;
    if (sessionBoxes.every(healthy)) {
      try {
        await DatabaseMigration.runMigrations();
      } catch (error, stack) {
        migrationError = error;
        migrationStack = stack;
      }
    } else {
      _logger.w(
        'Skipping database migrations; unavailable box(es): '
        '${sessionBoxes.where((name) => !healthy(name)).join(', ')}',
      );
    }
    if (healthy(HiveBoxNames.lessonRecaps) &&
        healthy(HiveBoxNames.dbVersion)) {
      await migrateLessonRecaps(
        Hive.box<LessonRecapModel>(HiveBoxNames.lessonRecaps),
        Hive.box<int>(HiveBoxNames.dbVersion),
      );
    } else {
      _logger.w(
        'Skipping recaps45 rewrite; unavailable box(es): '
        '${[HiveBoxNames.lessonRecaps, HiveBoxNames.dbVersion].where((name) => !healthy(name)).join(', ')}',
      );
    }
    // One-time move of pre-#1666 card-global review state into the
    // per-student review-state box. Runs whenever legacy state is present
    // (no marker), so a backup restored later still migrates; a card is
    // cleared only after its state was stored, and a missing student id
    // defers the card-global part instead of losing it.
    if (healthy(HiveBoxNames.flashcards) &&
        healthy(HiveBoxNames.flashcardReviewStates) &&
        healthy(HiveBoxNames.studentId)) {
      final cards = Hive.box<Flashcard>(HiveBoxNames.flashcards);
      if (cards.values.any((card) => card.hasLegacyReviewState)) {
        final rawId = Hive.box<dynamic>(HiveBoxNames.studentId).get('id');
        final studentId = rawId is String ? rawId : '';
        try {
          final migrated =
              await FlashcardReviewStateRepository.migrateLegacyState(
                cards: cards,
                states: Hive.box<FlashcardReviewState>(
                  HiveBoxNames.flashcardReviewStates,
                ),
                studentId: studentId,
              );
          if (migrated > 0) {
            _logger.i('Moved legacy review state for $migrated flashcard(s)');
          }
        } catch (e, stack) {
          _logger.w(
            'Flashcard review-state migration failed; will retry',
            e,
            stack,
          );
        }
      }
    } else {
      _logger.w(
        'Skipping flashcard review-state migration; unavailable box(es): '
        '${[HiveBoxNames.flashcards, HiveBoxNames.flashcardReviewStates, HiveBoxNames.studentId].where((name) => !healthy(name)).join(', ')}',
      );
    }
    if (migrationError != null) {
      Error.throwWithStackTrace(migrationError, migrationStack!);
    }
  }

  /// Rewrites legacy type-30 lesson recap frames through the current type-45
  /// adapter, one entry at a time (#2616).
  ///
  /// The historic shared type id 30 also holds plan-adherence metrics, so a
  /// metric-shaped frame in the recap box decodes to the wrong model. This
  /// migration isolates every entry: an unreadable frame is logged and
  /// skipped instead of aborting startup on every launch. Each rewritten
  /// entry is read back and compared, and the version flag is only set once
  /// every entry verified - a partially migrated box is retried next launch
  /// rather than marked done. The version lives in the device-local
  /// [HiveBoxNames.dbVersion] box; #2610 tracks travelling schema versions
  /// with backup data.
  @visibleForTesting
  static Future<void> migrateLessonRecaps(
    Box<LessonRecapModel> recaps,
    Box<int> versions,
  ) async {
    const flag = 'recaps45';
    if ((versions.get(flag) ?? 0) >= 1) return;

    var unverified = 0;
    final unreadableKeys = <dynamic>[];
    for (final key in recaps.keys.toList()) {
      try {
        final recap = recaps.get(key);
        if (recap == null) continue;
        await recaps.put(key, recap);
        final written = recaps.get(key);
        if (written == null ||
            written.id != recap.id ||
            written.generatedAt != recap.generatedAt ||
            written.generatedAt.isUtc != recap.generatedAt.isUtc) {
          unverified++;
          _logger.w(
            'Lesson recap "$key" did not round-trip; migration stays incomplete',
          );
        }
      } catch (e) {
        unreadableKeys.add(key);
        _logger.w(
          'Skipping unreadable lesson recap frame "$key" during migration',
          e,
        );
      }
    }

    if (unverified > 0) {
      _logger.w(
        'Lesson recap migration incomplete ($unverified unverified); '
        'version flag left unset for retry',
      );
      return;
    }
    if (unreadableKeys.isNotEmpty) {
      // A frame that cannot be read will not become readable by retrying, so
      // it must not keep the migration pending on every launch (#564). It is
      // skipped and the flag is still set; only a failed round-trip of a
      // written entry (possibly transient I/O) is retried.
      _logger.w(
        'Skipped ${unreadableKeys.length} unreadable lesson recap frame(s): '
        '$unreadableKeys',
      );
    }

    await recaps.flush();
    if (recaps.isNotEmpty) await recaps.compact();
    await versions.put(flag, 1);
    await versions.flush();
    _logger.i('Lesson recap migration verified for ${recaps.length} frame(s)');
  }

  /// Repositories borrow shared handles. Close only after all users have
  /// stopped, e.g. on sign-out or during test teardown.
  ///
  /// Hive is closed and the unlock cache is reset even when a pending
  /// startup failed, so teardown cannot leak one session's boxes into the
  /// next; the original error is rethrown afterwards (#787).
  static Future<void> closeAll() async {
    Object? failure;
    StackTrace? failureStack;
    try {
      await _starting;
      await Future.wait(_opening.values.toList());
    } catch (e, stack) {
      failure = e;
      failureStack = stack;
    }
    try {
      await Hive.close();
    } catch (e, stack) {
      _logger.w('Failed to close Hive', e);
      if (failure == null) {
        failure = e;
        failureStack = stack;
      }
    } finally {
      _unlocking = null;
      _opening.clear();
      _recoveredBoxes.clear();
    }
    if (failure != null) {
      Error.throwWithStackTrace(failure, failureStack ?? StackTrace.current);
    }
  }

  /// Reads the quarantine state of the study boxes (#3817).
  ///
  /// Returns one entry per quarantine box that still holds records, so the
  /// UI can surface a migration that could not fully read a box instead of
  /// relying on log lines. Empty when nothing is quarantined.
  static Future<Result<List<HiveQuarantineEntry>>> quarantinedBoxes() async {
    try {
      final vault = await _vault();
      final cipher = HiveAesCipher(vault.key);
      final entries = <HiveQuarantineEntry>[];
      for (final name in _types.keys) {
        final quarantineName = _quarantineName(name);
        if (!await Hive.boxExists(quarantineName)) continue;
        final quarantine = Hive.isBoxOpen(quarantineName)
            ? Hive.box<dynamic>(quarantineName)
            : await _open<dynamic>(quarantineName, cipher);
        if (quarantine.isEmpty) continue;
        entries.add(
          HiveQuarantineEntry(boxName: name, recordCount: quarantine.length),
        );
      }
      return Result.success(entries);
    } catch (e, stack) {
      _logger.w('Failed to read the Hive quarantine state', e, stack);
      return Result.dataFailure(DataFailure(DataFailureCode.unknown, technicalDetail: e.toString()));
    }
  }

  /// Retries moving quarantined records back into their boxes (#3817).
  ///
  /// A record is repaired when its box can read it again, e.g. after an app
  /// update fixed an adapter. Records that still fail stay in quarantine.
  static Future<Result<HiveQuarantineRepairReport>>
  retryQuarantinedRecords() async {
    var repaired = 0;
    var remaining = 0;
    try {
      final vault = await _vault();
      final cipher = HiveAesCipher(vault.key);
      for (final name in _types.keys) {
        final quarantineName = _quarantineName(name);
        if (!await Hive.boxExists(quarantineName)) continue;
        final quarantine = Hive.isBoxOpen(quarantineName)
            ? Hive.box<dynamic>(quarantineName)
            : await _open<dynamic>(quarantineName, cipher);
        final target = _openedBox(name);
        for (final key in quarantine.keys.toList()) {
          if (target == null) {
            remaining++;
            continue;
          }
          final value = quarantine.get(key);
          // Deleting detaches a HiveObject from this box, which is what
          // lets the target box accept the same instance.
          await quarantine.delete(key);
          try {
            await target.put(key, value);
            repaired++;
          } catch (e, stack) {
            _logger.w(
              'Quarantined record "$key" of box "$name" is still unreadable',
              e,
              stack,
            );
            try {
              await quarantine.put(key, value);
            } catch (e, stack) {
              _logger.w(
                'Failed to restore quarantined record "$key" of box "$name"',
                e,
                stack,
              );
            }
            remaining++;
          }
        }
        if (target != null) await target.flush();
        await quarantine.flush();
      }
      return Result.success(
        HiveQuarantineRepairReport(repaired: repaired, remaining: remaining),
      );
    } catch (e, stack) {
      _logger.w('Failed to retry quarantined Hive records', e, stack);
      return Result.dataFailure(DataFailure(DataFailureCode.unknown, technicalDetail: e.toString()));
    }
  }

  /// Replaces the box-file deletion of [clearStorageKey] to force failures.
  @visibleForTesting
  static Future<void> Function(String name)? deleteBoxForTest;

  /// Deletes the Hive data key and every encrypted box file from this device.
  ///
  /// [Box.clear] only removes records: the encrypted box files stay on disk
  /// and a retained key keeps them decryptable. The account-deletion purge
  /// calls this after clearing the study data, so neither the ciphertext nor
  /// the key survives (#1184).
  ///
  /// Closes all boxes first, deletes every known box file (migration staging
  /// and quarantine included), then the manifest, then removes the key from
  /// the isolated and legacy secure storages. A fresh key is provisioned the
  /// next time a box is opened.
  ///
  /// If any box file cannot be deleted, the manifest and the key are both
  /// kept and the failure is rethrown: the surviving ciphertext stays
  /// readable and a later reset can retry (#4118).
  static Future<void> clearStorageKey() async {
    await closeAll();
    final failures = <(Object, StackTrace)>[];
    final boxNames = <String>{
      for (final name in _types.keys) ...[
        name,
        '${name}_sk_staging',
        _quarantineName(name),
      ],
    };
    Future<void> deleteBox(String name) async {
      try {
        if (await Hive.boxExists(name)) {
          await (deleteBoxForTest ?? Hive.deleteBoxFromDisk)(name);
        }
      } catch (e, stack) {
        _logger.w('Failed to delete the Hive box file $name', e, stack);
        failures.add((e, stack));
      }
    }

    for (final name in boxNames) {
      await deleteBox(name);
    }
    // Last: a missing manifest next to surviving ciphertext blocks startup.
    if (failures.isEmpty) await deleteBox(_manifestName);
    if (failures.isNotEmpty) {
      _logger.w('Keeping the Hive data key: box files survived the reset');
      Error.throwWithStackTrace(failures.first.$1, failures.first.$2);
    }
    for (final storage in [dataKeyStorage, _legacyDataKeyStorage]) {
      try {
        await storage.delete(key: _keyName);
      } catch (e, stack) {
        _logger.w('Failed to delete the Hive data key from secure storage', e, stack);
        failures.add((e, stack));
      }
    }
    if (failures.isNotEmpty) {
      Error.throwWithStackTrace(failures.first.$1, failures.first.$2);
    }
  }

  static void registerAdapters() {
    validateHiveTypeIds();
    visitHiveAdapters(<T>(TypeAdapter<T> adapter) {
      if (!Hive.isAdapterRegistered(adapter.typeId)) {
        Hive.registerAdapter<T>(adapter);
      }
    });
  }
}
