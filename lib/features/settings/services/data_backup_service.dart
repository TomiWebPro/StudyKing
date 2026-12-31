import 'package:studyking/core/data/models/mastery_improvement_metric_model.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io'
    show Directory, File, FileSystemException, Platform, Process, ProcessException, gzip;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:flutter/foundation.dart'
    show compute, kIsWeb, visibleForTesting;
import 'package:path/path.dart' as path;
import 'package:pointycastle/export.dart'
    show HMac, Pbkdf2Parameters, PBKDF2KeyDerivator, SHA256Digest;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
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
import 'package:studyking/core/services/llm/model_pricing_store.dart'
    show ModelPricingStore;
import 'package:studyking/core/services/settings_service.dart'
    show SettingsService;
import 'package:studyking/features/dashboard/data/models/badge_model.dart'
    show BadgeIdCodec, BadgeModel;
import 'package:studyking/features/settings/data/models/settings_box.dart'
    show SettingsBox;
import 'package:studyking/features/flashcards/data/models/concept_map_model.dart'
    show ConceptMap;
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart'
    show Flashcard, FlashcardReviewState;
import 'package:studyking/features/flashcards/data/models/study_guide_model.dart'
    show StudyGuide;
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart'
    show LessonBlock;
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
import 'package:studyking/features/planner/data/models/task_model.dart'
    show TaskModel;
import 'package:studyking/features/planner/data/repositories/plan_context_repository.dart'
    show PlanContextRepository;
import 'package:studyking/features/questions/data/models/question_evaluation_model.dart'
    show QuestionEvaluation;
import 'package:studyking/features/settings/data/models/user_profile_model.dart'
    show UserProfile;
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

import '../../../core/data/atomic_box_batch.dart';
import '../../../core/data/box_memory_owner.dart';
import '../../../core/data/database_migration.dart';
import '../../../core/data/hive_box_names.dart';
import '../../../core/data/storage_key.dart';
import '../../../core/errors/data_failure.dart';
import '../../../core/data/hive_initializer.dart';
import '../../../core/errors/result.dart';
import '../../../core/services/prep_budget.dart' show PrepCategory;
import '../../../core/services/secure_api_key_service.dart';
import '../../../core/services/llm_agent/agent_memory.dart';
import '../../../core/services/llm_task_manager.dart' show LlmTask;
import '../../../core/services/llm_usage_meter.dart'
    show LlmUsageMeter, LlmUsageRecord;
import '../../../core/utils/logger.dart';
import '../../../core/utils/secret_redaction.dart';
import '../../../core/utils/share_outcome.dart';

/// Where an exported backup is written.
///
/// Replaces the former magic `outputDir == 'persistent'` string: any other
/// value silently fell back to the temporary directory, which the OS may
/// evict (#2083).
enum BackupDirectory {
  /// App documents directory: survives OS cache eviction.
  persistent,

  /// Temporary directory: suitable for a file that is shared right away.
  temporary,
}

/// Contract for one record restored into a box opened as `Box<dynamic>`:
/// Hive has no element type to check there, so the contract states which
/// [value] shapes (and per-[key] variants) its consumers can actually read.
typedef BackupRecordContract = bool Function(Object? key, Object? value);

/// A backup file the app itself wrote to the documents directory.
///
/// [DataBackupService.listLocalBackupGenerations] enumerates these so the
/// post-reset restore entry can offer the app's own backups: on Android/iOS
/// the documents directory is app-private and the system file picker
/// cannot reach it (#3772).
class LocalBackupFile {
  const LocalBackupFile({
    required this.path,
    required this.name,
    required this.modified,
  });

  /// Absolute path to hand to [DataBackupService.restoreData].
  final String path;

  /// File name shown to the user, e.g. `studyking_backup.1.skbak`.
  final String name;

  /// Last modification time, used to order generations newest first.
  final DateTime modified;
}

class DataBackupService {
  static final Logger _logger = const Logger('DataBackupService');

  /// Resolves the owners of boxes this service may clear or restore
  /// externally (#3773).
  ///
  /// Resolved lazily: constructing the service must not build the owning
  /// services (some are expensive and most call sites never mutate boxes).
  final List<BoxMemoryOwner> Function() _boxOwners;

  /// Magic of the current encrypted envelope (SKB4). The header records the
  /// KDF id and iteration count so they can evolve without breaking old
  /// backups (#1486).
  static const _encryptedMagic = [0x53, 0x4b, 0x42, 0x34]; // SKB4

  /// Magic of the legacy encrypted envelope (SKB3), which implied the KDF
  /// parameters instead of recording them (#1486).
  static const _legacyEncryptedMagic = [0x53, 0x4b, 0x42, 0x33]; // SKB3

  static const _saltLength = 16;
  static const _nonceLength = 12;
  static const _tagLength = 16;

  /// KDF id for PBKDF2-HMAC-SHA256, the only KDF written or read today.
  /// Stored as one byte in the SKB4 header so a future KDF can be added
  /// without breaking existing files (#1486).
  static const kdfPbkdf2HmacSha256 = 1;

  /// PBKDF2 iteration count used for new backups, and assumed when reading a
  /// legacy SKB3 file (which never recorded its parameters) (#1486).
  static const _kdfIterations = 600000;

  /// Upper bound accepted from a header. The KDF parameters sit outside the
  /// authenticated ciphertext, so a corrupt or tampered header could
  /// otherwise demand an arbitrarily long key derivation before GCM gets to
  /// reject the file (#1486).
  static const _maxKdfIterations = 10000000;
  static const passwordRequired = 'Backup_password_required';
  static const decryptionFailed = 'Decryption_failed';
  static const newerSchema = 'Backup_from_newer_schema';
  static const backupTooLarge = 'Backup_too_large';
  static const invalidBackupFormat = 'Invalid_backup_format';

  /// Key of the single journal record kept in [HiveBoxNames.restoreJournal].
  static const String restoreJournalKey = 'active';

  /// Format version of the restore journal written by this build (#3929).
  static const int restoreJournalVersion = 1;

  /// Journal phase while the restored records still have to be (re)written.
  static const String _restoreJournalPhaseApplying = 'applying';

  /// Journal phase once every record was written and only the idempotent
  /// post-restore session migration is outstanding.
  static const String _restoreJournalPhaseMigrating = 'migrating';

  /// Ceiling for the on-disk (compressed/encrypted) backup size. Checked via
  /// [File.length] before any bytes are read into memory.
  static const defaultMaxCompressedBackupBytes = 64 * 1024 * 1024;

  /// Ceiling for the decompressed JSON payload. Enforced chunk-by-chunk
  /// while gunzipping so a small gzip bomb cannot expand unboundedly.
  static const defaultMaxDecompressedBackupBytes = 256 * 1024 * 1024;

  final int maxCompressedBackupBytes;
  final int maxDecompressedBackupBytes;

  /// Test seam: invoked with the staging file after the owner-only mode is
  /// applied but before it is renamed into the shared directory, so a test
  /// can assert the archive is never published with a permissive mode
  /// (#2379). Null in production.
  @visibleForTesting
  Future<void> Function(File stagingFile)? onStagingFileReady;

  DataBackupService({
    this.maxCompressedBackupBytes = defaultMaxCompressedBackupBytes,
    this.maxDecompressedBackupBytes = defaultMaxDecompressedBackupBytes,
    PlanContextRepository? planContextRepository,
    List<BoxMemoryOwner> Function()? boxOwners,
  }) : _boxOwners = boxOwners ?? (() => const <BoxMemoryOwner>[]),
       _planContextRepository =
           planContextRepository ?? PlanContextRepository(),
       assert(
         maxCompressedBackupBytes > 0,
         'Compressed backup size limit must be positive',
       ),
       assert(
         maxDecompressedBackupBytes > 0,
         'Decompressed backup size limit must be positive',
       );

  /// Owner of the `plan_context` box writes; used to reconcile restored
  /// active-plan pointers (#3341).
  final PlanContextRepository _planContextRepository;


  /// Envelope marker added at export to records whose restore type cannot be
  /// derived from the box name alone. The settings box mixes a SettingsBox
  /// payload with unrelated raw values (e.g. `prepBudgetCaps`), and
  /// mastery-improvement metrics export as plain maps while their box is
  /// typed; without this tag restore cannot tell them apart.
  static const backupRecordTypeKey = '_backupRecordType';

  /// Settings-box keys holding auto-backup bookkeeping. They are left out of
  /// automatic backups so restoring one cannot resurrect a stale backup
  /// date/path.
  static const lastAutoBackupDateKey = 'lastAutoBackupDate';
  static const lastAutoBackupPathKey = 'lastAutoBackupPath';

  /// Tag value for records holding a [SettingsBox] payload.
  static const settingsBoxRecordType = 'SettingsBox';

  /// Tag value for records holding a [MasteryImprovementMetric] payload.
  static const masteryMetricRecordType = 'MasteryImprovementMetric';


  /// Number of generations kept for the default backup slot by
  /// [exportAllData]: the newest `studyking_backup.skbak` plus
  /// `studyking_backup.1.skbak` and `studyking_backup.2.skbak`.
  ///
  /// The previous backup is shifted into the generation slots before the
  /// new file replaces the slot, so a backup made from an already corrupted
  /// database cannot destroy the last known-good copy (#1487).
  static const int backupRetentionCount = 3;

  /// Matches the files [exportAllData] writes for the default backup slot:
  /// `studyking_backup.skbak` plus the `studyking_backup.1.skbak` /
  /// `studyking_backup.2.skbak` generations (and the `.json` form written
  /// when compression is off).
  static final RegExp _backupFilePattern = RegExp(
    r'^studyking_backup(\.\d+)?\.(skbak|json)$',
  );

  /// Boxes whose String records are JSON documents embedding the owning
  /// student id. A cross-student restore must rewrite the id inside the
  /// value too, not just the storage key (#1600).
  static const _jsonStudentIdBoxes = {
    HiveBoxNames.focusSessions,
    HiveBoxNames.sessions,
  };

  /// Boxes that older backup files still contain but that are no longer part
  /// of [HiveBoxNames.allBackupBoxes] since the identity split: restoring
  /// them could overwrite the device student id or the schema version.
  /// [applyRestore] skips them as no-ops so a pre-split backup restores
  /// instead of aborting (#2358).
  static const Set<String> legacyBackupBoxes = {
    HiveBoxNames.studentId,
    HiveBoxNames.dbVersion,
  };

  /// True while an [applyRestore] is running. Two overlapping restores
  /// snapshot and delete each other's records, so the second call is
  /// rejected instead (#2391).
  bool _restoreInProgress = false;

  /// Collects data from all open Hive boxes.
  ///
  /// Boxes that are not open are reported in [BackupSnapshot.skippedBoxes]
  /// instead of being dropped silently, so callers can warn before sharing an
  /// incomplete backup (#2210).
  ///
  /// With [excludeSensitive] the archive carries no personal data (#2262):
  /// the boxes listed in [HiveBoxNames.piiBackupBoxes] (the profile box:
  /// name, student id, learning goal, ...) are skipped entirely, up front and
  /// not reported as skipped, and the settings box keeps the user's
  /// preferences while every credential entry is removed by
  /// [stripSensitiveSettings] (#2077). Dropping the whole settings box
  /// instead reset theme, font, accessibility and prep-budget preferences on
  /// restore.
  ///
  /// Individual records that cannot be read or converted no longer abort the
  /// whole collection: they are reported per box in
  /// [BackupSnapshot.unreadableRecords] and every readable record is kept
  /// (#3326). A box whose keys cannot be enumerated joins [skippedBoxes], and
  /// a box that cannot be opened at all still fails the collection with a
  /// [Result] failure naming it.
  Result<BackupSnapshot> collectAllBoxData({bool excludeSensitive = false}) {
    final data = <String, List<Map<String, dynamic>>>{};
    final skipped = <String>[];
    final unreadable = <String, List<String>>{};
    final excluded = excludeSensitive
        ? HiveBoxNames.piiBackupBoxes
        : const <String>[];
    final boxNames = HiveBoxNames.allBackupBoxes;
    for (final boxName in boxNames) {
      if (excluded.contains(boxName)) continue;
      if (!Hive.isBoxOpen(boxName)) {
        _logger.w('Backup skipped unavailable box $boxName');
        skipped.add(boxName);
        continue;
      }
      final Box<dynamic> box;
      try {
        box = _openBackupBox(boxName).box;
      } catch (e, stackTrace) {
        _logger.w('Could not read backup box $boxName', e, stackTrace);
        return Result.failure('Could not read backup box $boxName: $e');
      }
      final List<dynamic> keys;
      try {
        keys = box.keys.toList();
      } catch (e, stackTrace) {
        // The box is open but its keys cannot even be listed: treat it like
        // an unavailable box so the caller never replaces a good backup with
        // one silently missing a whole box.
        _logger.w('Backup skipped unreadable box $boxName', e, stackTrace);
        skipped.add(boxName);
        continue;
      }
      final records = <Map<String, dynamic>>[];
      for (final key in keys) {
        Object? value;
        try {
          value = box.get(key);
        } catch (e, stackTrace) {
          _logger.w(
            'Backup skipped unreadable record $boxName/$key',
            e,
            stackTrace,
          );
          (unreadable[boxName] ??= []).add('$key');
          continue;
        }
        try {
          records.add(_serializeBackupRecord(key, value));
        } catch (e, stackTrace) {
          _logger.w(
            'Backup skipped unconvertible record $boxName/$key',
            e,
            stackTrace,
          );
          (unreadable[boxName] ??= []).add('$key');
        }
      }
      // An explicitly empty box clears stale records on replace. Missing
      // boxes remain distinct for partial and older backups (#558).
      data[boxName] = records;
    }
    if (excludeSensitive) {
      // Keep the restorable preferences, drop only credential material
      // (#2077, #2262).
      stripSensitiveSettings(data);
    }
    return Result.success(
      BackupSnapshot(
        boxData: data,
        skippedBoxes: skipped,
        unreadableRecords: unreadable,
      ),
    );
  }

  /// Converts one stored Hive [value] into its JSON backup record, tagged
  /// with [_backupKey] = [key]. Throws when the value cannot be represented;
  /// [collectAllBoxData] then reports the key as unreadable instead of
  /// dropping the rest of the backup.
  Map<String, dynamic> _serializeBackupRecord(dynamic key, dynamic value) {
    final Map<String, dynamic> record;
    if (value is SettingsBox) {
      // Tagged so restore normalises only this payload and leaves
      // unrelated raw settings values (prepBudgetCaps, quiet hours, ...)
      // untouched.
      record = {...value.toJson(), backupRecordTypeKey: settingsBoxRecordType};
    } else if (value is MasteryImprovementMetric) {
      // The metrics box is typed; restore must rebuild the object from
      // this map instead of storing the map itself.
      record = {
        ...value.toJson(),
        backupRecordTypeKey: masteryMetricRecordType,
      };
    } else if (value is Map) {
      record = {
        for (final entry in Map<String, dynamic>.from(value).entries)
          _escapeField(entry.key): entry.value,
      };
    } else if (value is LearningPreference) {
      record = value.toMap();
    } else if (value is DateTime) {
      // Hive stores DateTime natively, but JSON does not. Keep the type
      // marker so restoring a box does not silently turn timestamps into
      // strings.
      record = {
        '_backupValue': value.toIso8601String(),
        '_backupValueType': 'DateTime',
      };
    } else if (value is String ||
        value is num ||
        value is bool ||
        value == null ||
        value is List) {
      record = {'_backupValue': value};
    } else {
      record = value.toJson() as Map<String, dynamic>;
    }
    return {...record, '_backupKey': key};
  }

  /// Prefix of a stored map's own field whose name collides with the record
  /// envelope (`_backupKey`, `_backupValue`, ...), so restore neither drops it
  /// nor mistakes the map for a wrapped scalar (#2579).
  static const _escapePrefix = '_skEscaped:';

  static String _escapeField(String field) =>
      field.startsWith('_backup') || field.startsWith(_escapePrefix)
      ? '$_escapePrefix$field'
      : field;

  static Map<String, dynamic> _unescapeFields(Map<String, dynamic> record) => {
    for (final entry in record.entries)
      entry.key.startsWith(_escapePrefix)
              ? entry.key.substring(_escapePrefix.length)
              : entry.key:
          entry.value,
  };

  /// Box data for an automatic backup.
  ///
  /// The settings box is included: since API keys moved to secure storage it
  /// holds the user's preferences (theme, font size, reminder toggles, SR
  /// config, prep budget, ...), and excluding it meant a disaster restore
  /// silently reset all of them (#1568). Credential material
  /// ([stripSensitiveSettings], #2077) and the auto-backup bookkeeping keys
  /// are stripped, and the profile box is left out entirely: auto backups are
  /// plaintext files and the profile box carries the student's name, student
  /// id and learning goal (#2262).
  Result<BackupSnapshot> collectAutoBackupBoxData() {
    // Not excludeSensitive: the automatic backup is the disaster copy, so it
    // keeps chat history and mentor memory; only profile and credentials go.
    final result = collectAllBoxData();
    if (result.isFailure) return result;
    final snapshot = result.data!;
    final boxData = snapshot.boxData;
    stripSensitiveSettings(boxData);
    boxData.remove(HiveBoxNames.profile);
    final settingsRecords = boxData[HiveBoxNames.settings];
    settingsRecords?.removeWhere((record) {
      final key = record['_backupKey'];
      return key == lastAutoBackupDateKey || key == lastAutoBackupPathKey;
    });
    if (settingsRecords != null && settingsRecords.isEmpty) {
      boxData.remove(HiveBoxNames.settings);
    }
    return Result.success(
      BackupSnapshot(
        boxData: boxData,
        skippedBoxes: snapshot.skippedBoxes,
        unreadableRecords: snapshot.unreadableRecords,
      ),
    );
  }

  /// Resolves the writable box surface for [name].
  ///
  /// A separate method (rather than direct Hive access) so tests can
  /// substitute a throwing [RestoreTarget] and verify that a mid-restore (or
  /// mid-clear) failure leaves every box in its previous state.
  @visibleForTesting
  RestoreTarget openRestoreTarget(String name) =>
      _HiveRestoreTarget(_openBackupBox(name));

  /// Storage surface for the in-flight restore journal (#3929).
  ///
  /// A separate method (like [openRestoreTarget]) so tests can inject a
  /// failing store and verify a restore aborts before touching any box when
  /// the journal cannot be persisted.
  @visibleForTesting
  RestoreJournalStore openRestoreJournalStore() =>
      const _HiveRestoreJournalStore();

  /// Validates all selected boxes and records before applying any changes.
  ///
  /// When [studentIdRemap] is provided, storage keys derived from the old
  /// student id are rewritten to the current one: `studentAvailability`,
  /// `learningPreferences` and `planContext` are keyed by student id,
  /// `masteryStates`/`questionMasteryStates` keys are prefixed with it
  /// (`<student>_<topic>`), and `agentMemory` keys embed it
  /// (`agent_fact_<id>_…`, `agent_session_<id>_…`, `agent_sessions_<id>`,
  /// `agent_profile_<id>`). The id segment is escaped when it contains `_`
  /// or `\` (see [AgentMemoryKeySchema]). Without the remap those records
  /// would restore
  /// under the old key and become invisible to the current student.
  /// JSON-encoded String values in `focusSessions` and the legacy `sessions`
  /// box also have their embedded `studentId` rewritten, since for those the
  /// id lives inside the value instead of the key.
  ///
  /// Badge records (`<definition>_<studentId>` ids, stored under the same
  /// key) are rewritten to the current student id under the remap, so
  /// `BadgeService` dedupe finds them instead of re-awarding duplicates
  /// (#831). Restored settings records keep the local values of the
  /// credential-bound fields in [SettingsBox.credentialBoundJsonFields] so a
  /// stored API key is never re-paired with a backup's endpoint (#828).
  ///
  /// The write phase is atomic: every touched box is snapshotted first, and
  /// if any write or stale-record deletion throws, all touched boxes are
  /// rolled back to their snapshots before the failure is returned.
  ///
  /// The returned [RestoreOutcome] reports what was actually applied: in
  /// merge mode records whose key already exists are counted as skipped
  /// instead of being silently dropped, and records without a restorable key
  /// are skipped (and counted) in both modes. A box whose records were all
  /// skipped is left completely untouched, and overwrite mode never deletes
  /// the current keys of a box that had skipped records, so a restore cannot
  /// destroy data it could not restore (#4053).
  Future<Result<RestoreOutcome>> applyRestore(
    Map<String, List<Map<String, dynamic>>> data, {
    required bool merge,
    required Object? Function(String, Map<String, dynamic>) deserialize,
    ({String previousId, String currentId})? studentIdRemap,
  }) async {
    if (_restoreInProgress) {
      _logger.w('Rejected overlapping restore: another one is still running');
      return Result.failure('Restore already in progress');
    }
    _restoreInProgress = true;
    try {
      return await _applyRestoreUnlocked(
        data,
        merge: merge,
        deserialize: deserialize,
        studentIdRemap: studentIdRemap,
      );
    } finally {
      _restoreInProgress = false;
    }
  }

  Future<Result<RestoreOutcome>> _applyRestoreUnlocked(
    Map<String, List<Map<String, dynamic>>> data, {
    required bool merge,
    required Object? Function(String, Map<String, dynamic>) deserialize,
    ({String previousId, String currentId})? studentIdRemap,
  }) async {
    if (studentIdRemap != null &&
        (studentIdRemap.previousId.isEmpty ||
            studentIdRemap.currentId.isEmpty)) {
      // An empty id would rewrite records to studentId '' and derive
      // corrupted keys like '_<topicId>' for mastery states (#330).
      return Result.failure('Invalid student id remap: ids must not be empty');
    }
    final writes = <_RestoreWrite>[];
    var skippedRecords = 0;
    final skippedBoxes = <String>[];
    try {
      for (final entry in data.entries) {
        if (legacyBackupBoxes.contains(entry.key)) {
          // Pre-identity-split backups still carry these boxes. Restoring
          // them could overwrite the device identity or schema version, so
          // they are skipped as no-ops instead of aborting the whole restore
          // (#2358).
          _logger.i(
            'Skipping legacy backup box ${entry.key}: '
            'the device identity and schema version stay authoritative',
          );
          skippedRecords += entry.value.length;
          continue;
        }
        if (!HiveBoxNames.allBackupBoxes.contains(entry.key) ||
            !Hive.isBoxOpen(entry.key)) {
          return Result.dataFailure(
            DataFailure(
              DataFailureCode.unsupportedBackupBox,
              params: {'box': entry.key},
            ),
          );
        }
        final target = openRestoreTarget(entry.key);
        final records = <dynamic, dynamic>{};
        // Whether the record kept at a key was moved there from the backup
        // owner's id.
        final reassignedByKey = <dynamic, bool>{};
        var boxSkipped = 0;
        for (final source in entry.value) {
          final record = Map<String, dynamic>.of(source);
          final storedKey = record.remove('_backupKey');
          if (entry.key == HiveBoxNames.badges && studentIdRemap != null) {
            _reconcileBadgeRecord(record, studentIdRemap);
          }
          if (entry.key == HiveBoxNames.settings &&
              !_reconcileSettingsRecord(
                record,
                target,
                storedKey: storedKey,
              )) {
            // Credential material, or an endpoint that would be re-paired
            // with the preserved local key (#828): never restore it.
            continue;
          }
          Object? key = switch ((
            entry.key,
            record['studentId'],
            record['topicId'],
            record['questionId'],
          )) {
            (HiveBoxNames.masteryStates, String student, String topic, _) =>
              buildStorageKey([student, topic]),
            (
              HiveBoxNames.questionMasteryStates,
              String student,
              _,
              String question,
            ) =>
              buildStorageKey([student, question]),
            (HiveBoxNames.learningPreferences, String student, _, _) => student,
            (HiveBoxNames.studentAvailability, String student, _, _) => student,
            (HiveBoxNames.settings, _, _, _) =>
              storedKey ?? _legacySettingsKey(record),
            _ =>
              storedKey ?? _legacyRestoreKey(entry.key, record) ?? record['id'],
          };
          var reassigned = _reassignedRecords[source] ?? false;
          if (studentIdRemap != null) {
            final original = key;
            key = _reconciledRestoreKey(
              boxName: entry.key,
              storedKey: key,
              remap: studentIdRemap,
            );
            reassigned = reassigned || key != original;
          }
          if (key is! String && key is! int) {
            // Old backups did not retain the storage key for these records
            // and the record carries no identity field a key could be
            // derived from. Restoring it somewhere arbitrary would corrupt
            // the box, so skip it and report the count instead of aborting
            // the whole restore (#3901).
            _logger.w(
              'Skipping backup record without a restorable key in '
              '${entry.key}',
            );
            skippedRecords++;
            boxSkipped++;
            continue;
          }
          // Hive stores a String key's length as one byte of its UTF-8
          // byte length, so a 100-unit multi-byte key can still overflow it.
          if ((key is String && utf8.encode(key).length > 255) ||
              (key is int && (key < 0 || key > 0xffffffff))) {
            return Result.dataFailure(
              DataFailure(
                DataFailureCode.invalidBackupKey,
                params: {'box': entry.key},
              ),
            );
          }
          if (entry.key == HiveBoxNames.settings &&
              key == 'lastAutoBackupPath') {
            // Device-specific filesystem path from an untrusted backup:
            // never restore it; the share action re-derives a trusted path
            // inside the app documents directory instead.
            _logger.w('Dropped restored lastAutoBackupPath (device-specific)');
            continue;
          }
          if (merge && target.containsKey(key)) {
            skippedRecords++;
            boxSkipped++;
            continue;
          }
          if (records.containsKey(key) &&
              (reassignedByKey[key] ?? reassigned) != reassigned) {
            // The owner's record and the signed-in student's own record now
            // share a key (#4224): merge keeps the student's own, overwrite
            // takes the reassigned one. Either way one record is skipped, and
            // nothing is unrestorable, so the box is not preserved.
            skippedRecords++;
            if (merge != reassignedByKey[key]) continue;
          } else if (records.containsKey(key)) {
            // An old backup's second unidentifiable settings record is
            // counted as skipped rather than failing everything (#563).
            if (storedKey == null && entry.key == HiveBoxNames.settings) {
              skippedRecords++;
              boxSkipped++;
              continue;
            }
            // Two records of the same backup collapse to one storage key
            // (e.g. planContext is always re-keyed to the current student).
            // Merge keeps the first and skips the second; overwrite treats
            // the ambiguous input as a failure (#1485).
            if (merge) {
              _logger.w(
                'Skipping duplicate backup key in ${entry.key} ($key)',
              );
              skippedRecords++;
              boxSkipped++;
              continue;
            }
            return Result.dataFailure(
              DataFailure(
                DataFailureCode.duplicateBackupKey,
                params: {'box': entry.key},
                technicalDetail: 'Duplicate backup key in ${entry.key}',
              ),
            );
          }
          if (_opaqueEntryKeys[entry.key]?.contains(key) ?? false) {
            // Bookkeeping aggregates are stored as plain maps beside the
            // box's records: keep them verbatim so a restore neither aborts
            // on them (replace) nor loses them (merge).
            final value = _unescapeFields(record);
            if (!target.accepts(key, value)) {
              return Result.failure(
                'Invalid backup record in ${entry.key} ($key)',
              );
            }
            records[key] = value;
            reassignedByKey[key] = reassigned;
            continue;
          }
          Object? value;
          try {
            value = record.containsKey('_backupValue')
                ? _decodeBackupValue(
                    record,
                    boxName: entry.key,
                    studentIdRemap: studentIdRemap,
                  )
                : deserialize(entry.key, _unescapeFields(record));
          } catch (e, stackTrace) {
            if (merge) {
              _logger.w(
                'Skipping invalid backup record in ${entry.key} ($key)',
                e,
                stackTrace,
              );
              skippedRecords++;
              boxSkipped++;
              continue;
            }
            _logger.w(
              'Invalid backup record in ${entry.key} ($key)',
              e,
              stackTrace,
            );
            return Result.dataFailure(
              DataFailure(
                DataFailureCode.invalidBackupRecord,
                params: {'box': entry.key},
                technicalDetail: '$key: $e',
              ),
            );
          }
          if (!target.accepts(key, value)) {
            return Result.dataFailure(
              DataFailure(
                DataFailureCode.invalidBackupRecord,
                params: {'box': entry.key},
              ),
            );
          }
          records[key] = value;
          reassignedByKey[key] = reassigned;
        }
        if (boxSkipped > 0) skippedBoxes.add(entry.key);
        if (records.isEmpty && boxSkipped > 0) {
          // Every record of this box was skipped. Queueing an empty write
          // would let overwrite mode delete all current keys of the box
          // (stale-key deletion is derived from the queued writes) while the
          // outcome reports "nothing restored" (#4053).
          continue;
        }
        writes.add(
          _RestoreWrite(
            entry.key,
            target,
            records,
            // A skipped record could have replaced any current key of this
            // box, so overwrite mode must not delete the ones it did not
            // restore (#4053).
            preserveExisting: boxSkipped > 0,
          ),
        );
      }
      final previousPlanContext = _planContextSnapshot();
      final journal = openRestoreJournalStore();
      final journalError = await _beginRestoreJournal(
        journal,
        writes,
        merge: merge,
      );
      if (journalError != null) return Result.failure(journalError);
      try {
        await _withOwnersQuiesced(
          {for (final write in writes) write.boxName},
          () => _applyRestoreWrites(writes, merge: merge),
        );
      } on _AtomicBatchException catch (e) {
        // A batch whose rollback recovered every box left no trace of the
        // restore, so its journal must not roll anything forward later. If
        // any box could not be recovered the restore is half-applied and the
        // journal is kept so the next launch completes it (#3929).
        if (e.failure.unrecoveredBoxes.isEmpty) {
          await _discardRestoreJournal(journal);
        }
        _logger.w('Could not apply backup: ${e.failure.message}');
        return Result.failure('Could not apply backup: ${e.failure.message}');
      }
      await _reconcilePlanContext(previousPlanContext);
      final migrated = await DatabaseMigration.resumeSessionMigrationAfterRestore();
      if (migrated.isFailure) {
        // The boxes are written; keep the journal in the migrating phase so
        // the next launch retries only the migration instead of re-applying
        // the restored records over newer edits.
        await _markRestoreJournalMigrating(journal);
      } else {
        await _discardRestoreJournal(journal);
      }
      return Result.success(
        RestoreOutcome(
          appliedBoxes: writes
              .where((write) => write.records.isNotEmpty)
              .length,
          appliedRecords: writes.fold(
            0,
            (int total, write) => total + write.records.length,
          ),
          skippedRecords: skippedRecords,
          skippedBoxes: skippedBoxes,
          // The restore itself is applied; report the migration failure as a
          // partial success so the caller can still refresh its state.
          migrationError: migrated.isFailure ? migrated.error : null,
        ),
      );
    } catch (e, stackTrace) {
      _logger.w('Could not apply backup', e, stackTrace);
      return Result.dataFailure(
        DataFailure(
          DataFailureCode.backupRestoreFailed,
          technicalDetail: e.toString(),
        ),
      );
    }
  }

  /// Derives a storage key for a backup record exported before `_backupKey`
  /// existed (commit 57b72573) from the identity field its repository stores
  /// it under:
  ///
  /// - `learning_plans` -> `planId` (the plan's `id` getter; the repository
  ///   stores plans under it),
  /// - `topic_dependencies` -> `topicId`,
  /// - `question_evaluations` -> `questionId` (the box's single identity
  ///   field, so the composite is just the question id),
  /// - `mastery_improvement_metrics` -> [_legacyMetricKey].
  ///
  /// Returns null when the record carries no such identity; the caller then
  /// skips it (counting it in [RestoreOutcome.skippedRecords]) instead of
  /// aborting the restore.
  static String? _legacyRestoreKey(
    String boxName,
    Map<String, dynamic> record,
  ) {
    String? nonEmptyString(String field) {
      final value = record[field];
      return value is String && value.isNotEmpty ? value : null;
    }

    return switch (boxName) {
      HiveBoxNames.learningPlans => nonEmptyString('planId'),
      HiveBoxNames.topicDependencies => nonEmptyString('topicId'),
      HiveBoxNames.questionEvaluations => nonEmptyString('questionId'),
      HiveBoxNames.masteryImprovementMetrics => _legacyMetricKey(record),
      _ => null,
    };
  }

  /// Which entry of the settings box a record without a stored key came
  /// from, judged by its fields (#563).
  static String _legacySettingsKey(Map<String, dynamic> record) {
    final budgetKeys = {
      for (final category in PrepCategory.values) category.taskTypeKey,
    };
    if (record.isNotEmpty && record.keys.every(budgetKeys.contains)) {
      return 'prepBudgetCaps';
    }
    final id = record['id'];
    if (id is String && id.isNotEmpty && record.containsKey('name')) return id;
    return 'settings';
  }

  /// Deterministic key for a pre-`_backupKey` mastery metric row.
  ///
  /// Metrics are appended with Hive's auto-increment int keys, so the
  /// original key carried no identity. A composite of the row's own fields is
  /// stable across exports: merging the same backup twice skips identical
  /// rows, and a String key never collides with the existing int keys.
  static String? _legacyMetricKey(Map<String, dynamic> record) {
    final studentId = record['studentId'];
    final topicId = record['topicId'];
    final date = record['date'];
    if (studentId is! String || studentId.isEmpty) return null;
    if (topicId is! String || topicId.isEmpty) return null;
    if (date is! String || date.isEmpty) return null;
    return 'metric_${studentId}_${topicId}_${date}_'
        '${record['previousAccuracy']}_${record['currentAccuracy']}';
  }

  /// The student a backup belongs to: the id most of its records carry, `''`
  /// when records have only empty ids, null when none has an id at all.
  static String? backupOwnerId(Map<String, List<Map<String, dynamic>>> data) {
    final counts = <String, int>{};
    var sawEmpty = false;
    for (final record in data.values.expand((records) => records)) {
      final id = record['studentId'];
      if (id is! String) continue;
      if (id.isEmpty) {
        sawEmpty = true;
      } else {
        counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    if (counts.isEmpty) return sawEmpty ? '' : null;
    return counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  /// Records [reassignOwner] moved to another student, so [applyRestore] can
  /// tell them from that student's own records.
  static final _reassignedRecords = Expando<bool>();

  /// Moves the owner's records, and unowned ones, to [currentId]. Records of
  /// other students keep their id: rewriting them too collapses two profiles
  /// onto the same storage keys (#4024).
  static void reassignOwner(
    Map<String, List<Map<String, dynamic>>> data, {
    required String ownerId,
    required String currentId,
  }) {
    for (final record in data.values.expand((records) => records)) {
      final id = record['studentId'];
      if (id is String && (id == ownerId || id.isEmpty)) {
        record['studentId'] = currentId;
        if (id != currentId) _reassignedRecords[record] = true;
      }
    }
  }

  /// Rewrites a validated restore [storedKey] from the previous student id to
  /// the current one for boxes whose keys embed the student id:
  /// `studentAvailability` and `learningPreferences` (key = student id),
  /// `masteryStates`/`questionMasteryStates` (`<student>_<topic>`),
  /// `planContext` (key = student id) and `agentMemory` (id embedded in the
  /// key). The record's own `studentId` field may still hold the previous id,
  /// so the key cannot be trusted to have been reconciled by the caller.
  ///
  /// Keys that do not carry the previous id are left untouched, so records
  /// that already belong to another student are not rewritten; for
  /// `planContext` only the record stored under the previous id is re-keyed
  /// to the current student, other students' records keep their distinct
  /// keys.
  static Object? _reconciledRestoreKey({
    required String boxName,
    required Object? storedKey,
    required ({String previousId, String currentId}) remap,
  }) {
    final (:previousId, :currentId) = remap;
    if (previousId == currentId) return storedKey;
    if (boxName == HiveBoxNames.planContext) {
      // Only the backup student's own record remaps to the current id;
      // records stored under other student ids keep their distinct keys
      // instead of collapsing onto currentId.
      return storedKey == previousId ? currentId : storedKey;
    }
    if (boxName == HiveBoxNames.agentMemory && storedKey is String) {
      return _remapAgentMemoryKey(storedKey, previousId, currentId);
    }
    if (storedKey is! String) return storedKey;
    switch (boxName) {
      case HiveBoxNames.studentAvailability:
      case HiveBoxNames.learningPreferences:
        return storedKey == previousId ? currentId : storedKey;
      case HiveBoxNames.badges:
        return BadgeIdCodec.remapStudent(
          storedKey,
          previousId: previousId,
          currentId: currentId,
        );
      case HiveBoxNames.masteryStates:
      case HiveBoxNames.questionMasteryStates:
        final legacyPrefix = '${previousId}_';
        if (storedKey.startsWith(legacyPrefix)) {
          return '$currentId${storedKey.substring(previousId.length)}';
        }
        // Length-prefixed keys: replace the typed student part only.
        final prefix = buildStorageKey([previousId]);
        if (storedKey.startsWith(prefix)) {
          return buildStorageKey([currentId]) +
              storedKey.substring(prefix.length);
        }
      case HiveBoxNames.flashcardReviewStates:
        return FlashcardReviewState.remapStudentId(
          storedKey,
          previousId: previousId,
          currentId: currentId,
        );
    }
    return storedKey;
  }

  /// Rewrites a restored badge's `studentId` and composite `id`
  /// (`<definition>_<studentId>`, the shape `BadgeService` dedupes on) from
  /// the previous student id to the current one (#831).
  static void _reconcileBadgeRecord(
    Map<String, dynamic> record,
    ({String previousId, String currentId}) remap,
  ) {
    final (:previousId, :currentId) = remap;
    if (previousId.isEmpty || previousId == currentId) return;
    if (record['studentId'] == previousId) {
      record['studentId'] = currentId;
    }
    final id = record['id'];
    if (id is String) {
      record['id'] = BadgeIdCodec.remapStudent(
        id,
        previousId: previousId,
        currentId: currentId,
      );
    }
  }

  /// Keeps the local credential-bound settings fields (endpoint, provider
  /// and model for the primary and backup configurations) when a settings
  /// record is restored, so the API key in secure storage stays paired
  /// with the endpoint it was entered for (#828). Any credential material
  /// a record might carry is dropped: keys only ever live in secure
  /// storage, never in a backup.
  ///
  /// Returns false when the record must not be restored at all: a credential
  /// field the local configuration does not carry (a backup endpoint must
  /// never be mixed into the kept local configuration). Legacy per-key
  /// credential records stay subject to the settings-box contract
  /// ([_acceptsSettingsValue]): String values restore, non-String values are
  /// rejected so the next startup migration cannot trip on them (#4107).
  ///
  /// [SettingsBox] payloads and legacy per-key records are reconciled field
  /// by field when a local configuration exists: local values are kept and
  /// fields the local record does not carry are removed so a restored
  /// payload cannot combine a backup value with the local key. Without a
  /// local configuration the backup's values are restored unchanged (an
  /// imported legacy key then wins together with its endpoint). Other raw
  /// records (`prepBudgetCaps`, quiet hours) are left untouched so they do
  /// not start looking like a settings payload.
  static bool _reconcileSettingsRecord(
    Map<String, dynamic> record,
    RestoreTarget target, {
    Object? storedKey,
  }) {
    record.remove('apiKey');
    record.remove('backupApiKey');
    final local = _localSettingsFields(target);
    if (storedKey is String && record.containsKey('_backupValue')) {
      if (SettingsBox.credentialBoundJsonFields.contains(storedKey)) {
        if (local != null && !local.containsKey(storedKey)) return false;
        if (local != null) record['_backupValue'] = local[storedKey];
      }
      return true;
    }
    final tag = record[backupRecordTypeKey];
    final isSettingsPayload = tag == settingsBoxRecordType ||
        (tag == null && _isSettingsBoxPayload(record));
    if (!isSettingsPayload) return true;
    if (local != null) {
      for (final field in SettingsBox.credentialBoundJsonFields) {
        if (local.containsKey(field)) {
          record[field] = local[field];
        } else {
          record.remove(field);
        }
      }
    }
    return true;
  }

  /// Whether a settings restore would keep the local credential-bound
  /// configuration ([SettingsBox.credentialBoundJsonFields]) instead of the
  /// backup's. The restore dialog promises this (#828), so a caller that
  /// would import plaintext legacy keys from the backup must check it first:
  /// an imported key would not belong to the kept endpoint. Capture the
  /// answer before `applyRestore`: afterwards the box holds the restored
  /// record, so it no longer reflects the pre-restore local configuration.
  bool preservesLocalCredentialSettings() {
    try {
      if (!Hive.isBoxOpen(HiveBoxNames.settings)) return false;
      return _localSettingsFields(
            _HiveRestoreTarget(_openBackupBox(HiveBoxNames.settings)),
          ) !=
          null;
    } catch (e, stackTrace) {
      _logger.w('Could not read local settings before restore', e, stackTrace);
      return false;
    }
  }

  /// Reads the credential-bound fields of the settings record currently in
  /// [target] (the pre-restore state), or null when there is no local
  /// settings record to preserve (e.g. a fresh install with nothing stored,
  /// where no key can be re-paired). Legacy boxes that stored individual
  /// keys instead of a single `settings` record are honoured too.
  static Map<String, dynamic>? _localSettingsFields(RestoreTarget target) {
    final all = target.readAll();
    final stored = all['settings'];
    final Map<String, dynamic> local;
    if (stored is SettingsBox) {
      local = stored.toJson();
    } else if (stored is Map) {
      local = Map<String, dynamic>.from(stored);
    } else {
      local = {
        for (final field in SettingsBox.credentialBoundJsonFields)
          if (all[field] is String) field: all[field],
      };
    }
    final fields = {
      for (final field in SettingsBox.credentialBoundJsonFields)
        if (local[field] is String) field: local[field],
    };
    return fields.isEmpty ? null : fields;
  }

  /// Rewrites the student-id segment of an agent-memory storage key.
  /// Unknown key shapes are returned unchanged.
  static String _remapAgentMemoryKey(
    String key,
    String previousId,
    String currentId,
  ) {
    return AgentMemoryKeySchema.remapStudentId(
      key,
      previousId: previousId,
      currentId: currentId,
    );
  }

  /// Accepted shape of every flat settings-box key, in one descriptor table.
  ///
  /// The settings box is a shared `Box<dynamic>`: several features write raw
  /// keys into it and each reader casts to the type it expects (`as int`,
  /// `as String`, `is List`). Restore validates every record against this
  /// table before writing, so an untrusted backup cannot plant a value that
  /// crashes a reader. A rejected record aborts the whole restore (not just
  /// that record), so a legitimate value must never be rejected either.
  ///
  /// Keep the shape equal to what the *reader* casts to, not what the writer
  /// happens to store. Writers live in `settings_service.dart`,
  /// `prep_budget_repository.dart`, `engagement_scheduler.dart`,
  /// `settings_repository.dart`, `settings_screen.dart`, `main.dart` and
  /// `onboarding_storage.dart`; a key written there with a specialised shape
  /// belongs in this table. Keys absent here fall back to
  /// [_isUncontractedSettingsValue].
  static final Map<String, BackupRecordContract> _settingsKeyContracts = {
    // Keys a consumer reads with an `as int` cast (settings_screen SR
    // config, main.dart auto-backup and banner, mentor check-in cadence).
    for (final key in <String>[
      'autoBackupIntervalDays',
      'dailyCapMinutes',
      'themeMode',
      'totalSessionCount',
      'totalStudyTimeMs',
      'totalQuestions',
      'requestTimeoutSeconds',
      'sessionDurationMinutes',
      'breakDurationSeconds',
      'dailyReminderHour',
      'dailyReminderMinute',
      'lastConnectionTestMs',
      'srMinIntervalDays',
      'srMaxIntervalDays',
      'srDailyReviewLimit',
      'mentorCheckinFrequencyDays',
      'apiKeyBannerDismissedTime',
      // Persisted rolling scheduler notification counter (#477), read back
      // as an int by EngagementScheduler._nextNotificationId.
      'notification_id_counter',
    ])
      key: _isInt,
    for (final key in <String>['fontSize', 'srMinEaseFactor']) key: _isNum,
    for (final key in <String>[
      'studyRemindersEnabled',
      'highContrastEnabled',
      'largeTouchTargets',
      'reduceMotion',
      'boldText',
      'revisionRemindersEnabled',
      'lessonNotificationsEnabled',
      'overworkAlertsEnabled',
      'planAdjustmentNotificationsEnabled',
      'firstFocusVisit',
      'dailyReminderEnabled',
      'weeklyDigestEnabled',
      'experimentalModeEnabled',
    ])
      key: _isBool,
    for (final key in <String>[
      'lastAutoBackupDate',
      'lastAutoBackupPath',
      'llmProvider',
      'apiBaseUrl',
      'selectedModel',
      'ocrMode',
      'uiStyle',
      'lastLlmError',
      SettingsService.mentorLastCheckinKey,
      // ISO timestamps persisted by EngagementScheduler.
      'scheduler_last_run',
      'weekly_digest_last_sent',
      'daily_check_last_run',
      'daily_evening_check_last_run',
      // PrepBudgetWindow.name, parsed back by PrepBudgetWindow.fromName.
      'prepBudgetWindow',
      // Student the scheduler's cadence markers belong to (#3934).
      'engagement_marker_student',
    ])
      key: _isString,
    // Written by EngagementScheduler as the List<String> of lesson reminder
    // dedupe keys already shown (#1579); read back filtered to String.
    'notified_lesson_reminder_keys': _isStringList,
    // Written by SettingsService.setSyllabusFocus as
    // {subjectId, subjectTitle, days, expiresAt (ISO string)} and read back
    // field by field with per-field fallbacks (settings_service.dart
    // getSyllabusFocus; SyllabusFocusService parses it, #4054).
    SettingsService.syllabusFocusKey: _isMap,
    // Remaining PrepBudgetRepository keys.
    'prepBudgetEnabled': _isBool,
    'prepBudgetQuietStart': _isInt,
    'prepBudgetQuietEnd': _isInt,
    'prepBudgetCaps': _isMap,
    'settings': _isMap,
    // Written by SettingsService as a List of Maps and tolerated entry by
    // entry when read (settings_service.dart getWellbeingReminders).
    SettingsService.wellbeingRemindersKey: _isMapList,
    // Written by PrepBudgetRepository.save as List<String> and read back as
    // a List filtered to Strings (prep_budget_repository.dart).
    'prepBudgetDisabledSubjects': _isStringList,
    // JSON-encoded {modelId: {input, output, cache}} map persisted by
    // ModelPricingStore (#393) and decoded back into a Map on restore.
    ModelPricingStore.storageKey: _isString,
  };

  static bool _isInt(Object? _, Object? value) => value is int;
  static bool _isNum(Object? _, Object? value) => value is num;
  static bool _isBool(Object? _, Object? value) => value is bool;
  static bool _isString(Object? _, Object? value) => value is String;
  static bool _isMapList(Object? _, Object? value) =>
      value is List && value.every((entry) => entry is Map);
  static bool _isStringList(Object? _, Object? value) =>
      value is List && value.every((entry) => entry is String);

  /// Fallback for settings keys without a descriptor: scalars and maps only,
  /// never collections that no settings consumer expects. A new key with a
  /// specialised shape (a List, say) must be declared above - the
  /// `settings_box_writers_guard_test` fails until it is, so the restore
  /// contract cannot drift behind the writers.
  static bool _isUncontractedSettingsValue(Object? value) =>
      value is String ||
      value is num ||
      value is bool ||
      value is DateTime ||
      value is Map;

  /// Fixed storage keys under which a box keeps bookkeeping entries beside
  /// its records. They are aggregates, not records, so restore writes the
  /// persisted map back verbatim instead of decoding it as a record.
  ///
  /// [LlmUsageMeter] persists lifetime and rolling-window totals under these
  /// keys so prep-budget caps survive raw-record eviction (#394); decoding
  /// them as [LlmUsageRecord] would abort a replace restore and silently
  /// drop them in merge mode.
  static const Map<String, Set<String>> _opaqueEntryKeys = {
    HiveBoxNames.llmUsageRecords: {
      LlmUsageMeter.lifetimeAggregatesKey,
      LlmUsageMeter.windowAggregatesKey,
    },
  };

  /// The single source of truth for what a box opened as `Box<dynamic>` may
  /// contain. Hive carries no element type for those boxes, so without this
  /// map a restore could only check "is anything", and every consumer cast
  /// (`as int`, `as String?`, `as UserProfile`) was a latent crash.
  ///
  /// [RestoreTarget.accepts] consults it for every restored record. A
  /// dynamic box that is missing here is rejected (fail closed): adding a
  /// box to [HiveBoxNames.allBackupBoxes] without a contract must be a
  /// deliberate act, never a silent accept-anything. Models decoded by
  /// [decodeBackupRecord] are kept in this same file so a box's codec and
  /// its accepted record shapes are reviewed together.
  static final Map<String, BackupRecordContract> _dynamicBoxContracts = {
    HiveBoxNames.agentMemory: (_, value) =>
        // AgentMemoryStore stores facts, summaries, session lists and
        // profiles exclusively as JSON strings.
        value is String,
    // Boxes whose repositories read every record as a Map.
    HiveBoxNames.answers: _isMap,
    HiveBoxNames.planAdherenceMetrics: _isMap,
    HiveBoxNames.progress: _isMap,
    HiveBoxNames.llmTasks: _isMap,
    HiveBoxNames.llmUsageRecords: _isMap,
    HiveBoxNames.examResults: _isMap,
    HiveBoxNames.idleTasks: _isMap,
    HiveBoxNames.bulkIngestionJobs: _isMap,
    HiveBoxNames.lessonBlocks: (_, value) => value is LessonBlock,
    HiveBoxNames.tasks: (_, value) => value is TaskModel,
    HiveBoxNames.dashboardLayoutPrefs: (_, value) =>
        value is String ||
        value is num ||
        value is bool ||
        value is DateTime ||
        value is Map,
    HiveBoxNames.profile: (key, value) {
      if (key == 'current_profile' ||
          (key is String && key.startsWith('agent_'))) {
        return value is String;
      }
      // Legacy scalar keys that consumers still read directly. The locale
      // provider reads `language` as a String (shared_providers.dart), so a
      // restored backup carrying it must not be rejected wholesale.
      if (key == 'language') return value is String;
      return value is UserProfile;
    },
    HiveBoxNames.settings: _acceptsSettingsValue,
  };

  /// Test seam: the declared contract for [boxName], or null when the box
  /// has none (which makes restore reject its records).
  @visibleForTesting
  static BackupRecordContract? dynamicBoxContract(String boxName) =>
      _dynamicBoxContracts[boxName];

  /// Test seam: every dynamic box that declares a record contract.
  @visibleForTesting
  static Iterable<String> get declaredDynamicBoxNames =>
      _dynamicBoxContracts.keys;

  /// Test seam: every settings-box key with a declared restore shape. The
  /// `settings_box_writers_guard_test` keeps this in step with the keys
  /// actually written in `lib/`.
  @visibleForTesting
  static Iterable<String> get declaredSettingsKeys =>
      _settingsKeyContracts.keys;

  static bool _isMap(Object? _, Object? value) => value is Map;

  static bool _acceptsSettingsValue(Object? key, Object? value) {
    if (key is! String) return false;
    // Credential records are migrated out of this box as Strings
    // (`box.get(name) as String?` in SettingsRepository._migrateCredentials),
    // so anything else would brick the next startup. Prefix keys
    // (`apiKey_<service>`) can never be table entries, so this branch is the
    // only complete place to enforce their shape (#4107).
    if (_isSensitiveSettingsKey(key)) return value is String;
    final contract = _settingsKeyContracts[key];
    if (contract != null) return contract(key, value);
    return _isUncontractedSettingsValue(value);
  }

  /// Derives the student id a backup was made under.
  ///
  /// Prefers an explicit `studentId` record field; falls back to storage
  /// keys for boxes whose records carry no such field but whose keys embed
  /// the id (`planContext` is keyed by student id, `agentMemory` keys embed
  /// it, availability/preference boxes are keyed by it). Selective restore
  /// of only those boxes previously skipped student-id reconciliation
  /// entirely, restoring records under the old id where they stayed
  /// invisible.
  static String? deriveBackupStudentId(
    Map<String, List<Map<String, dynamic>>> data,
  ) {
    // The id most records carry, so one stray record of another student
    // does not decide who owns the backup (#4024).
    final owner = backupOwnerId(data);
    if (owner != null && owner.isNotEmpty) return owner;
    final embedded = backupOwnerId({
      'embedded': [
        for (final boxName in _jsonStudentIdBoxes)
          for (final record in data[boxName] ?? const [])
            ?_embeddedRecord(record),
      ],
    });
    if (embedded != null && embedded.isNotEmpty) return embedded;
    for (final entry in data.entries) {
      for (final record in entry.value) {
        final storedKey = record['_backupKey'];
        if (storedKey is! String || storedKey.isEmpty) continue;
        if (entry.key == HiveBoxNames.planContext ||
            entry.key == HiveBoxNames.studentAvailability ||
            entry.key == HiveBoxNames.learningPreferences) {
          return storedKey;
        }
        if (entry.key == HiveBoxNames.agentMemory) {
          final id = _studentIdFromAgentMemoryKey(storedKey);
          if (id != null && id.isNotEmpty) return id;
        }
      }
    }
    return null;
  }

  /// The JSON object a focus or legacy session record wraps, or null.
  static Map<String, dynamic>? _embeddedRecord(Map<String, dynamic> record) {
    final value = record['_backupValue'];
    if (value is! String) return null;
    try {
      final decoded = jsonDecode(value);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException catch (e) {
      _logger.w(
        'Could not read the student id of a backup value '
        '(${_safeErrorSummary(e)})',
      );
      return null;
    }
  }

  /// Extracts the student id embedded in an agent-memory storage key
  /// (`agent_profile_<id>`, `agent_sessions_<id>`, `agent_fact_<id>_…`,
  /// `agent_session_<id>_…`). Unknown shapes return null.
  static String? _studentIdFromAgentMemoryKey(String key) {
    for (final prefix in ['agent_profile_', 'agent_sessions_']) {
      if (key.startsWith(prefix)) return key.substring(prefix.length);
    }
    for (final prefix in ['agent_fact_', 'agent_session_']) {
      if (!key.startsWith(prefix)) continue;
      final rest = key.substring(prefix.length);
      final separator = rest.indexOf('_');
      return separator > 0 ? rest.substring(0, separator) : null;
    }
    return null;
  }

  /// Rebuilds one stored Hive value from its JSON backup record.
  ///
  /// The inverse of [_serializeBackupRecord], per box. It lives beside
  /// [_dynamicBoxContracts] on purpose: a box's codec and the record shapes
  /// accepted for it are the same knowledge and must be maintained together
  /// (a new box belongs in both, and its contract decides what the decoded
  /// value may be).
  static dynamic decodeBackupRecord(String boxName, Map<String, dynamic> json) {
    switch (boxName) {
      case HiveBoxNames.subjects:
        return Subject.fromJson(json);
      case HiveBoxNames.topics:
        return Topic.fromJson(json);
      case HiveBoxNames.questions:
        return Question.fromJson(json);
      case HiveBoxNames.sources:
        return Source.fromJson(json);
      case HiveBoxNames.lessons:
        return Lesson.fromJson(json);
      case HiveBoxNames.sessionsTyped:
        return Session.fromJson(json);
      case HiveBoxNames.masteryStates:
        return MasteryState.fromJson(json);
      case HiveBoxNames.questionMasteryStates:
        return QuestionMasteryState.fromJson(json);
      case HiveBoxNames.questionEvaluations:
        return QuestionEvaluation.fromJson(json);
      case HiveBoxNames.learningPlans:
        return PersonalLearningPlan.fromJson(json);
      case HiveBoxNames.planAdherence:
        return PlanAdherenceModel.fromJson(json);
      case HiveBoxNames.planAdherenceMetrics:
        // ok: stored as raw Map<String, dynamic> - metric aggregates
        return json;
      case HiveBoxNames.masteryImprovementMetrics:
        // Metrics export as maps but live in a typed box: rebuild the
        // object so the restore `accepts` check passes.
        return decodeMasteryMetricRecord(json);
      case HiveBoxNames.conversations:
        return ConversationMessage.fromJson(json);
      case HiveBoxNames.tutorSessions:
        return TutorSession.fromJson(json);
      case HiveBoxNames.topicDependencies:
        return TopicDependency.fromJson(json);
      case HiveBoxNames.lessonBlocks:
        return LessonBlock.fromJson(json);
      case HiveBoxNames.attempts:
        return StudentAttempt.fromJson(json);
      case HiveBoxNames.badges:
        return BadgeModel.fromJson(json);
      case HiveBoxNames.engagementNudges:
        return EngagementNudgeModel.fromJson(json);
      case HiveBoxNames.focusSessions:
      case HiveBoxNames.sessions:
        return jsonEncode(json);
      case HiveBoxNames.pendingActions:
        return PendingActionModel.fromJson(json);
      case HiveBoxNames.tasks:
        return TaskModel.fromJson(json);
      case HiveBoxNames.settings:
        // The settings box mixes a SettingsBox payload with unrelated raw
        // values (prepBudgetCaps, quiet hours, ...): only the SettingsBox
        // record may go through SettingsBox.fromJson.
        return decodeSettingsRecord(json);
      case HiveBoxNames.profile:
        return UserProfile.fromJson(json);
      case HiveBoxNames.studentAvailability:
        return StudentAvailabilityModel.fromJson(json);
      case HiveBoxNames.llmTasks:
        return LlmTask.fromJson(json).toJson();
      case HiveBoxNames.llmUsageRecords:
        return LlmUsageRecord.fromJson(json).toJson();
      case HiveBoxNames.answers:
        // Answers are stored as raw Map<String, dynamic>
        return json;
      case HiveBoxNames.progress:
        // Progress stats stored as raw Map<String, dynamic>
        return json;
      case HiveBoxNames.flashcards:
        return Flashcard.fromJson(json);
      case HiveBoxNames.flashcardReviewStates:
        return FlashcardReviewState.fromBackup(json);
      case HiveBoxNames.studyGuides:
        return StudyGuide.fromJson(json);
      case HiveBoxNames.conceptMaps:
        return ConceptMap.fromJson(json);
      case HiveBoxNames.learningPreferences:
        return LearningPreference.fromMap(json);
      case HiveBoxNames.lessonRecaps:
        return LessonRecapModel.fromJson(json);
      case HiveBoxNames.lessonFeedback:
        return LessonFeedbackModel.fromJson(json);
      case HiveBoxNames.roadmaps:
        return RoadmapModel.fromJson(json);
      case HiveBoxNames.planAdvisorSuggestions:
        return PlanAdvisorSuggestionModel.fromJson(json);
      default:
        return json;
    }
  }

  /// Whether [candidatePath] resolves inside [directoryPath] once `.`/`..`
  /// segments are normalized away. Both paths are made absolute first.
  static bool isPathInsideDirectory(
    String candidatePath,
    String directoryPath,
  ) {
    final directory = path.normalize(path.absolute(directoryPath));
    final candidate = path.normalize(path.absolute(candidatePath));
    return path.isWithin(directory, candidate);
  }

  /// Re-derives a shareable backup path from an untrusted stored value by
  /// keeping only its file name inside the app documents directory. The
  /// stored absolute path is never trusted: a restored or edited value
  /// pointing anywhere else (including `../` traversal) can only ever
  /// resolve to a file directly inside [documentsDirectoryPath]. Returns
  /// null for empty or name-less values.
  static String? resolveTrustedBackupPath(
    String storedPath,
    String documentsDirectoryPath,
  ) {
    if (storedPath.trim().isEmpty) return null;
    final fileName = path.basename(storedPath.replaceAll('\\', '/')).trim();
    if (fileName.isEmpty || fileName == '.' || fileName == '..') return null;
    // Joining the normalized directory with a bare file name (no
    // separators, not `.`/`..`) always lands directly inside it.
    return path.join(path.normalize(documentsDirectoryPath), fileName);
  }

  /// Writes all validated records, then removes stale records in overwrite
  /// mode. The whole batch is atomic: every touched box is snapshotted
  /// before the first write and all touched boxes are restored from their
  /// snapshots if any step throws.
  ///
  /// The settings box is exempt from stale-record deletion: it also holds
  /// device-local preferences that older backups do not contain
  /// (`autoBackupIntervalDays`, `onboarding_completed`, `prepBudgetCaps`,
  /// `lastAutoBackupDate`, ...), and restore is defined to merge onto the
  /// current settings (see [decodeSettingsRecord]) instead of resetting them
  /// (#3485).
  ///
  /// Stale keys are computed from the snapshot taken before the writes, never
  /// from a post-write read: a record another async writer added while the
  /// restore was in flight is not part of the backup and must not be deleted
  /// as stale (#1483).
  static Future<void> _applyRestoreWrites(
    List<_RestoreWrite> writes, {
    required bool merge,
  }) async {
    final before = <String, Map<dynamic, dynamic>>{
      for (final write in writes) write.boxName: write.target.readAll(),
    };
    final staleByBox = <String, List<dynamic>>{
      if (!merge)
        for (final write in writes)
          // The settings box merges onto current device-local preferences
          // (#3485); boxes with skipped records keep their current keys
          // because deleting them could destroy data the restore could not
          // replace (#4053).
          if (write.boxName != HiveBoxNames.settings &&
              !write.preserveExisting)
            write.boxName: before[write.boxName]!
                .keys
                .where((key) => !write.records.containsKey(key))
                .toList(),
    };
    final failure = await runAtomicBoxBatch([
      for (final write in writes)
        AtomicBoxStep(
          write.boxName,
          write.target,
          () => write.target.writeAll(write.records),
          writtenKeys: write.records.keys.toSet(),
        ),
      if (!merge)
        for (final write in writes)
          if ((staleByBox[write.boxName] ?? const []).isNotEmpty)
            AtomicBoxStep(
              write.boxName,
              write.target,
              () => write.target.deleteKeys(staleByBox[write.boxName]!),
              writtenKeys: staleByBox[write.boxName]!.toSet(),
            ),
    ]);
    if (failure != null) throw _AtomicBatchException(failure);
  }

  /// Captures the active-plan pointers that exist before a restore writes.
  ///
  /// Used by [_reconcilePlanContext] so a restore that leaves a dangling
  /// pointer can fall back to the pointer that resolved before it. Returns
  /// null when the box is not open (nothing to reconcile against).
  Map<String, String>? _planContextSnapshot() {
    if (!Hive.isBoxOpen(HiveBoxNames.planContext)) return null;
    try {
      return Map<String, String>.from(
        Hive.box<String>(HiveBoxNames.planContext).toMap(),
      );
    } catch (e, stackTrace) {
      _logger.w(
        'Could not snapshot plan context before restore',
        e,
        stackTrace,
      );
      return null;
    }
  }

  /// Keeps a restored active-plan pointer only when it resolves to a plan
  /// that exists after the restore (#3341).
  ///
  /// `plan_context` maps student id -> active plan id. A restore that brings
  /// back the pointer without the pointed plan (selective restore, skipped
  /// record, overwrite of a newer plan set) leaves it dangling: every plan
  /// read then reports "no plan" while plans exist, and the plan switcher
  /// asserts on a value absent from its items. A pointer that no longer
  /// resolves is reverted to the pre-restore pointer when that one still
  /// resolves, otherwise it is dropped, so the legacy student-id key can
  /// resolve instead. Best-effort: a failure is logged and never turns an
  /// already-applied restore into a reported failure.
  Future<void> _reconcilePlanContext(Map<String, String>? previous) async {
    if (!Hive.isBoxOpen(HiveBoxNames.planContext) ||
        !Hive.isBoxOpen(HiveBoxNames.learningPlans)) {
      return;
    }
    final initResult = await _planContextRepository.init();
    if (initResult.isFailure) {
      _logger.w(
        'Could not reconcile restored plan context',
        initResult.error,
      );
      return;
    }
    try {
      final planIds =
          Hive.box<PersonalLearningPlan>(HiveBoxNames.learningPlans)
              .keys
              .map((key) => key.toString())
              .toSet();
      final result = await _planContextRepository.reconcileActivePlanIds(
        existingPlanIds: planIds,
        previous: previous,
      );
      if (result.isFailure) {
        _logger.w('Could not reconcile restored plan context', result.error);
      }
    } catch (e, stackTrace) {
      _logger.w('Could not reconcile restored plan context', e, stackTrace);
    }
  }

  /// Records the restore [writes] before the first target box is touched, so
  /// a kill mid-restore is completed on the next launch instead of leaving a
  /// silently half-restored account (#3929).
  ///
  /// Returns an error message when the journal cannot be persisted: nothing
  /// has been written yet, so the caller aborts the restore without touching
  /// any box.
  Future<String?> _beginRestoreJournal(
    RestoreJournalStore journal,
    List<_RestoreWrite> writes, {
    required bool merge,
  }) async {
    if (!journal.isAvailable || writes.isEmpty) return null;
    try {
      await journal.write({
        'version': restoreJournalVersion,
        'phase': _restoreJournalPhaseApplying,
        'merge': merge,
        'startedAt': DateTime.now().toUtc().toIso8601String(),
        'boxes': {
          for (final write in writes) write.boxName: write.records,
        },
      });
      return null;
    } catch (e, stackTrace) {
      _logger.e('Could not persist the restore journal', e, stackTrace);
      return 'could not persist the restore journal, nothing was restored: $e';
    }
  }

  /// Marks a fully written restore as migration-only, so recovery never
  /// re-applies its records (which could overwrite newer edits) and only
  /// retries the idempotent session migration.
  Future<void> _markRestoreJournalMigrating(
    RestoreJournalStore journal,
  ) async {
    if (!journal.isAvailable) return;
    try {
      final current = journal.read();
      if (current is! Map) return;
      if (current['phase'] == _restoreJournalPhaseMigrating) return;
      await journal.write({
        for (final entry in current.entries)
          if (entry.key is String) entry.key as String: entry.value,
        'phase': _restoreJournalPhaseMigrating,
      });
    } catch (e, stackTrace) {
      _logger.w(
        'Could not mark the restore journal as migrated',
        e,
        stackTrace,
      );
    }
  }

  /// Deletes the journal once the restore (or its roll-forward) is complete.
  Future<void> _discardRestoreJournal(RestoreJournalStore journal) async {
    if (!journal.isAvailable) return;
    try {
      await journal.delete();
    } catch (e, stackTrace) {
      _logger.w('Could not delete the restore journal', e, stackTrace);
    }
  }

  /// Completes a restore that a previous launch started but a kill
  /// interrupted (#3929).
  ///
  /// Must run after Hive is initialized and before repositories read the
  /// boxes. Roll-forward is idempotent: the journal holds the validated
  /// records, so re-applying them converges on the full restored state for
  /// both merge and overwrite mode. The journal is deleted only after the
  /// boxes and the follow-up session migration are done. A corrupt or
  /// unreadable journal is reported as a failure and kept - never silently
  /// discarded - so a mixed state is not mistaken for normal data.
  Future<Result<RestoreRecovery>> recoverPendingRestore() async {
    final journal = openRestoreJournalStore();
    if (!journal.isAvailable) return Result.success(const RestoreRecovery());
    final Object? raw;
    try {
      raw = journal.read();
    } catch (e, stackTrace) {
      _logger.e('Could not read the restore journal', e, stackTrace);
      return Result.failure('An interrupted restore could not be read: $e');
    }
    if (raw == null) return Result.success(const RestoreRecovery());
    final pending = _parseRestoreJournal(raw);
    if (pending == null) {
      _logger.e('The restore journal is unreadable');
      return Result.failure(
        'An interrupted restore left a recovery record that could not be '
        'read. Your data may be partially restored; restore your backup '
        'again from Settings if needed.',
      );
    }
    if (pending.phase == _restoreJournalPhaseApplying) {
      final previousPlanContext = _planContextSnapshot();
      String? applyError;
      try {
        for (final entry in pending.boxes.entries) {
          final target = openRestoreTarget(entry.key);
          if (entry.value.entries.any(
            (record) => !target.accepts(record.key, record.value),
          )) {
            applyError = 'the journal holds an invalid record for '
                '${entry.key}';
            break;
          }
          await target.writeAll(entry.value);
          if (!pending.merge) {
            final stale = target.readAll().keys
                .where((key) => !entry.value.containsKey(key))
                .toList();
            if (stale.isNotEmpty) await target.deleteKeys(stale);
          }
        }
      } catch (e, stackTrace) {
        _logger.e('Could not complete the interrupted restore', e, stackTrace);
        applyError = '$e';
      }
      if (applyError != null) {
        return Result.failure(
          'Could not complete an interrupted restore: $applyError',
        );
      }
      await _reconcilePlanContext(previousPlanContext);
      await _markRestoreJournalMigrating(journal);
    }
    final migrated = await DatabaseMigration.resumeSessionMigrationAfterRestore();
    if (migrated.isFailure) {
      // The boxes are written; the journal stays in the migrating phase so
      // the next launch retries the migration without re-applying records.
      return Result.success(
        RestoreRecovery(recovered: true, migrationError: migrated.error),
      );
    }
    await _discardRestoreJournal(journal);
    return Result.success(const RestoreRecovery(recovered: true));
  }

  /// Parses a journal record, or null when it is unreadable or foreign.
  ({String phase, bool merge, Map<String, Map<dynamic, dynamic>> boxes})?
  _parseRestoreJournal(Object raw) {
    if (raw is! Map) return null;
    if (raw['version'] != restoreJournalVersion) return null;
    final phase = raw['phase'];
    final merge = raw['merge'];
    final boxes = raw['boxes'];
    if ((phase != _restoreJournalPhaseApplying &&
            phase != _restoreJournalPhaseMigrating) ||
        merge is! bool ||
        boxes is! Map) {
      return null;
    }
    final parsed = <String, Map<dynamic, dynamic>>{};
    for (final entry in boxes.entries) {
      final name = entry.key;
      final records = entry.value;
      // Only boxes a backup can restore: a tampered journal must never
      // write into an arbitrary box.
      if (name is! String ||
          !HiveBoxNames.allBackupBoxes.contains(name) ||
          records is! Map) {
        return null;
      }
      parsed[name] = Map<dynamic, dynamic>.from(records);
    }
    return (phase: phase as String, merge: merge, boxes: parsed);
  }

  /// Clears every open study-data box as one atomic batch.
  ///
  /// All boxes are snapshotted before the first clear; if a clear throws, the
  /// boxes already cleared are restored from their snapshots and the failure
  /// names the box that could not be recovered (#2607, #2648).
  Future<Result<void>> clearStudyData() async {
    // The journal holds a copy of restored study data. Clearing that data
    // must discard any pending roll-forward too, or the next launch could
    // resurrect it (and a privacy clear would leave the copy behind).
    final journal = openRestoreJournalStore();
    if (journal.isAvailable) {
      try {
        await journal.delete();
      } catch (e, stackTrace) {
        _logger.w(
          'Could not delete the restore journal before clearing data',
          e,
          stackTrace,
        );
        return Result.failure('Could not clear study data: $e');
      }
    }
    final List<AtomicBoxStep> steps;
    try {
      final targets = <({String name, RestoreTarget target})>[
        for (final name in HiveBoxNames.allStudyDataBoxes)
          if (Hive.isBoxOpen(name))
            (name: name, target: openRestoreTarget(name)),
      ];
      steps = [
        for (final entry in targets)
          AtomicBoxStep(entry.name, entry.target, () async {
            await entry.target.deleteKeys(entry.target.readAll().keys.toList());
          }),
      ];
    } catch (e, stackTrace) {
      _logger.w('Could not open study data boxes for clearing', e, stackTrace);
      return Result.failure('Could not clear study data: $e');
    }
    AtomicBoxBatchFailure? failure;
    try {
      failure = await _withOwnersQuiesced(
        {for (final step in steps) step.boxName},
        () => runAtomicBoxBatch(steps),
      );
    } catch (e, stackTrace) {
      // Snapshotting happens before the first clear; a failing snapshot must
      // still surface as a Result, never as an uncaught exception (#920).
      _logger.w(
        'Could not snapshot study data boxes for clearing',
        e,
        stackTrace,
      );
      return Result.failure('Could not clear study data: $e');
    }
    if (failure == null) return Result.success(null);
    _logger.w('Could not clear study data', failure.error);
    return Result.failure('Could not clear study data: ${failure.message}');
  }

  /// Runs [action] while every [BoxMemoryOwner] of a box in [boxNames] is
  /// quiesced.
  ///
  /// Owners are nested so the whole batch - including the rollback that
  /// [runAtomicBoxBatch] performs on failure - runs between their saves. Each
  /// owner reloads its in-memory mirror once the batch is over, so a later
  /// save can neither resurrect cleared records nor overwrite restored ones
  /// (#3773).
  Future<T> _withOwnersQuiesced<T>(
    Set<String> boxNames,
    Future<T> Function() action,
  ) {
    final owners = _boxOwners()
        .where((owner) => owner.ownedBoxNames.any(boxNames.contains))
        .toList();
    Future<T> run(int index) => index == owners.length
        ? action()
        : owners[index].runWithBoxQuiesced(() => run(index + 1));
    return run(0);
  }

  /// Deletes the auto-backup files and stale export staging directories from
  /// the application documents directory.
  ///
  /// Account deletion calls this before [clearStorageKey]: automatic backups
  /// are gzipped but unencrypted by default, so leaving them on disk would
  /// keep the study data readable after the user asked to permanently delete
  /// it (#3715).
  Future<Result<void>> purgeBackupFiles() async {
    // Auto-backup is not supported on web (see [exportAllData]), so there is
    // nothing on disk to purge there.
    if (kIsWeb) return Result.success(null);
    try {
      final dir = await getApplicationDocumentsDirectory();
      await for (final entity in dir.list()) {
        if (entity is File &&
            _backupFilePattern.hasMatch(path.basename(entity.path))) {
          await entity.delete();
        }
      }
      await _sweepStaleStagingDirs(dir);
      return Result.success(null);
    } catch (e, stackTrace) {
      _logger.w('Could not purge backup files', e, stackTrace);
      return Result.failure('Could not purge backup files: $e');
    }
  }

  /// Deletes the Hive data key and encrypted box files after the study data
  /// was cleared, so the cleared data cannot be decrypted anymore.
  ///
  /// Account deletion calls this last: it closes Hive, so every box-backed
  /// purge step must have finished first (#1184).
  Future<Result<void>> clearStorageKey() async {
    try {
      await HiveInitializer.clearStorageKey();
      return Result.success(null);
    } catch (e, stackTrace) {
      _logger.w('Could not clear the Hive storage key', e, stackTrace);
      return Result.failure('Could not clear the storage key: $e');
    }
  }

  /// Opens [name] with the exact type [HiveInitializer.visitBoxes] declares.
  ///
  /// The box->type registry has one source of truth: `visitBoxes`. A second
  /// copy here is how a box silently dropped out of backup/restore (#974,
  /// #2392). Returns null when [name] is not a known box.
  static _BackupBox<dynamic>? _openTypedBox(String name) {
    _BackupBox<dynamic>? result;
    HiveInitializer.visitBoxes(<T>(String boxName) {
      if (boxName == name) result = _BackupBox<T>(Hive.box<T>(name));
    });
    return result;
  }

  static _BackupBox<dynamic> _openBackupBox(String name) {
    try {
      return _BackupBox(
        Hive.box<dynamic>(name),
        contract: _dynamicBoxContracts[name],
      );
    } on HiveError catch (e) {
      // Hive requires the exact declared type for boxes opened by
      // repositories; ask the shared registry which type that is.
      final typed = _openTypedBox(name);
      if (typed != null) return typed;
      _logger.w('Could not open backup box $name', e);
      rethrow;
    }
  }

  // Automatic and manual backups can use different service instances.
  // Serialize the entire sweep, staging, rotation and cleanup per destination.
  static final _exportTails = <String, Completer<void>>{};

  static Future<T> _withExportLock<T>(
    Directory directory,
    Future<T> Function() export,
  ) async {
    final key = path.normalize(directory.absolute.path);
    final previous = _exportTails[key];
    final done = Completer<void>();
    _exportTails[key] = done;
    try {
      if (previous != null) await previous.future;
      return await export();
    } finally {
      if (identical(_exportTails[key], done)) _exportTails.remove(key);
      done.complete();
    }
  }

  /// Lists the app's own backup files in [directory] (default: the
  /// documents directory), newest first.
  ///
  /// The only pointer to an auto backup is `lastAutoBackupPath` inside the
  /// settings box, which the confirmed key-loss reset deletes together with
  /// every other box file. The `.skbak` generations themselves survive, and
  /// on Android/iOS the app-private documents directory is unreachable from
  /// the system file picker, so after a reset the directory itself is the
  /// only way back to them (#3772).
  ///
  /// A missing directory lists as empty. Filesystem errors are logged and
  /// returned as a failure so the caller can fall back to the picker.
  Future<Result<List<LocalBackupFile>>> listLocalBackupGenerations({
    Directory? directory,
  }) async {
    if (kIsWeb) {
      return Result.failure('Backup/restore is not supported on web');
    }
    try {
      final dir = directory ?? await getApplicationDocumentsDirectory();
      if (!await dir.exists()) return Result.success(const <LocalBackupFile>[]);
      final backups = <LocalBackupFile>[];
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = path.basename(entity.path);
        if (!_backupFilePattern.hasMatch(name)) continue;
        final stat = await entity.stat();
        backups.add(
          LocalBackupFile(
            path: entity.path,
            name: name,
            modified: stat.modified,
          ),
        );
      }
      backups.sort((a, b) => b.modified.compareTo(a.modified));
      return Result.success(backups);
    } catch (e, stackTrace) {
      _logger.w('Failed to list local backup generations', e, stackTrace);
      return Result.failure(e.toString());
    }
  }

  Future<Result<String>> exportAllData({
    required Map<String, List<Map<String, dynamic>>> boxData,
    String? filename,
    BackupDirectory outputDir = BackupDirectory.temporary,
    bool compress = true,
    String? encryptionPassword,
  }) async {
    if (kIsWeb) {
      return Result.dataFailure(
        DataFailure(DataFailureCode.backupNotSupportedOnWeb),
      );
    }
    final password = encryptionPassword;
    final encrypted = password != null && password.isNotEmpty;
    if (encrypted && !compress) {
      return Result.failure('Encryption requires a compressed backup');
    }
    if (filename != null &&
        (filename.isEmpty ||
            path.basename(filename) != filename ||
            path.windows.basename(filename) != filename ||
            path.windows.isAbsolute(filename) ||
            filename.contains(':'))) {
      return Result.failure('Invalid backup filename');
    }
    try {
      final backup = <String, dynamic>{
        'version': encrypted ? 3 : (compress ? 2 : 1),
        // Schema version of the data, so restore can refuse a backup from a
        // newer app and re-run migrations for an older one (#2610).
        'schemaVersion': DatabaseMigration.currentVersionNum,
        'exportedAt': DateTime.now().toIso8601String(),
        'boxes': boxData,
      };

      final dir = switch (outputDir) {
        BackupDirectory.persistent => await getApplicationDocumentsDirectory(),
        BackupDirectory.temporary => await getTemporaryDirectory(),
      };
      return await _withExportLock(dir, () async {
        // A killed export can leave a plaintext staging directory behind; sweep
        // stale ones before creating the new one (#1610).
        await _sweepStaleStagingDirs(dir);
        final ext = compress ? '.skbak' : '.json';
        final file = File(
          path.join(dir.path, '${filename ?? 'studyking_backup'}$ext'),
        );

        // The completed file replaces the previous backup only after the new
        // payload has been encoded and written.
        final stagingDir = await dir.createTemp('.studyking-backup-');
        final stagingFile = File(path.join(stagingDir.path, 'backup'));
        try {
          // Encoding, compression and encryption all run off the UI isolate
          // (#1079).
          final (json, payload) = await compute(_encodeBackup, (
            backup,
            compress,
            password,
            maxCompressedBackupBytes,
            maxDecompressedBackupBytes,
          ));
          if (payload == null) {
            // Checked before rotation: never replace a restorable backup with
            // one this service would refuse to restore (#4064).
            _logger.w('Backup exceeds the restore size limit; not written');
            return Result.failure(backupTooLarge);
          }
          await stagingFile.writeAsBytes(payload, flush: true);
          // Prove the staged payload decrypts with the password that was just
          // used before it replaces anything: a broken or mismatched password
          // must never destroy the previous restorable backup (#1387).
          if (encrypted) {
            final verificationError = await compute(
              verifyStagedBackupPayload,
              (await stagingFile.readAsBytes(), password, json),
            );
            if (verificationError != null) {
              _logger.w(
                'Backup password verification failed; keeping the previous backup',
                verificationError,
              );
              return Result.failure(
                'Backup password verification failed: $verificationError',
              );
            }
          }
          // The default slot is shared by every automatic backup: shift the
          // existing file into a generation slot first so the new payload only
          // ever replaces a copy that is still restorable alongside it (#1487).
          if (filename == null) await _rotateBackupGenerations(file);
          // Restrict before publishing: rename(2) keeps the inode mode, so with
          // the chmod after the rename the archive appeared in the shared temp
          // directory as 0664 for a readable window (#2379).
          await _restrictToOwnerOnly(stagingFile);
          await onStagingFileReady?.call(stagingFile);
          await stagingFile.rename(file.path);
        } finally {
          try {
            if (await stagingFile.exists()) await stagingFile.delete();
          } on FileSystemException catch (e) {
            _logger.w('Could not remove backup staging file', e);
          }
          try {
            await stagingDir.delete(recursive: true);
          } on FileSystemException catch (e) {
            _logger.w('Could not remove backup staging directory', e);
          }
        }
        return Result.success(file.path);
      });
    } catch (e) {
      _logger.w('Failed to export backup', e);
      return Result.failure(e.toString());
    }
  }

  /// The JSON text of [backup] and the bytes to write for it, or null bytes
  /// when [restoreData] would reject the file as too large.
  static (String, Uint8List?) _encodeBackup(
    (Map<String, dynamic>, bool, String?, int, int) input,
  ) {
    final (backup, compress, password, maxCompressed, maxDecompressed) = input;
    final json = const JsonEncoder.withIndent('  ').convert(backup);
    final jsonBytes = utf8.encode(json);
    if (jsonBytes.length > maxDecompressed) return (json, null);
    if (!compress) return (json, jsonBytes);
    var data = Uint8List.fromList(GZipEncoder().encode(jsonBytes)!);
    if (password != null && password.isNotEmpty) {
      if (data.length > maxDecompressed) return (json, null);
      data = _encryptData((data, password));
    }
    return (json, data.length > maxCompressed ? null : data);
  }

  /// Restricts the finished archive to owner-only access (0600) on POSIX.
  ///
  /// The archive holds every backed-up box (settings with API keys, profile
  /// PII, study history) and lives in a shared temp directory, so the default
  /// `0644` is world-readable on multi-user desktops (#2379). Windows has no
  /// POSIX mode, and platforms without a `chmod` binary are logged and
  /// tolerated: the backup is already written, and deleting it over a
  /// permission failure would be worse than a permissive mode.
  Future<void> _restrictToOwnerOnly(File file) async {
    if (Platform.isWindows) return;
    try {
      final chmod = await Process.run('chmod', ['600', file.path]);
      if (chmod.exitCode != 0) {
        _logger.w(
          'Could not restrict backup permissions (chmod exit '
          '${chmod.exitCode}): ${chmod.stderr}',
        );
      }
    } on ProcessException catch (e) {
      _logger.w('Could not restrict backup permissions', e);
    }
  }

  /// File holding generation [generation] of the backup at [newest], where
  /// generation 1 is one backup older than the newest.
  static File _generationFile(File newest, int generation) {
    final extension = path.extension(newest.path);
    final base = path.basenameWithoutExtension(newest.path);
    return File(path.join(newest.parent.path, '$base.$generation$extension'));
  }

  /// Shifts the existing backup into the generation slots so
  /// [backupRetentionCount] restorable copies are kept in total.
  ///
  /// Runs before the new backup replaces [newest]. A failure here aborts the
  /// export rather than overwriting the last known-good copy (#1487).
  static Future<void> _rotateBackupGenerations(File newest) async {
    if (!await newest.exists()) return;
    final oldest = _generationFile(newest, backupRetentionCount - 1);
    if (await oldest.exists()) await oldest.delete();
    for (
      var generation = backupRetentionCount - 2;
      generation >= 1;
      generation--
    ) {
      final source = _generationFile(newest, generation);
      if (await source.exists()) {
        await source.rename(_generationFile(newest, generation + 1).path);
      }
    }
    await newest.rename(_generationFile(newest, 1).path);
  }

  /// Runs [share] for the backup at [filePath] and, once the share-sheet
  /// interaction completes, deletes the (temporary) backup file so a full
  /// copy of the study database does not linger in the temp directory
  /// (#921). [share] goes through the app's single share entry point, so
  /// the platform's status is already mapped to a [ShareOutcome] and a
  /// dismissed sheet is never reported as a completed backup (#1334).
  /// When the share fails, the file is kept so the user can retry, and the
  /// failure is returned as a [Result] for the caller to surface.
  /// A cleanup failure after a successful share is logged, not surfaced:
  /// the user already has their backup.
  Future<Result<ShareOutcome>> shareBackupFileAndCleanup({
    required String filePath,
    required Future<Result<ShareOutcome>> Function() share,
  }) async {
    final shareResult = await share();
    if (shareResult.isFailure) {
      _logger.w(
        'Could not share backup file; keeping it for retry',
        shareResult.error,
      );
      return shareResult;
    }
    // Only the default temporary slot owns disposable generations. Never
    // remove persistent backup history or infer siblings of custom names.
    final file = File(filePath);
    final name = path.basename(filePath);
    if (name == 'studyking_backup.skbak' || name == 'studyking_backup.json') {
      try {
        final temp = await getTemporaryDirectory();
        if (!path.equals(file.parent.path, temp.path)) return shareResult;
        for (var i = 1; i < backupRetentionCount; i++) {
          await _deleteBackupFile(_generationFile(file, i).path);
        }
      } catch (e) {
        _logger.w('Could not verify temporary backup directory', e);
        return shareResult;
      }
    }
    await _deleteBackupFile(filePath);
    return shareResult;
  }

  Future<void> _deleteBackupFile(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) await file.delete();
    } on FileSystemException catch (e) {
      _logger.w(
        'Could not delete shared backup file ${redactPath(filePath)}',
        e,
      );
    }
  }

  /// Deletes the persistent auto-backup file recorded under
  /// `lastAutoBackupPath` in the settings box (#2209).
  ///
  /// The auto-backup is an unencrypted dump of the profile and study data,
  /// so it must not outlive the account it belongs to. Purge flows (delete
  /// account) call this *before* clearing the settings box, which holds the
  /// only pointer to the file, and must continue with the rest of the purge
  /// when this fails: a failed delete is logged and returned as a failure
  /// for reporting, never thrown.
  Future<Result<void>> deleteAutoBackupFile() async {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) {
      _logger.w('Auto-backup file not removed: settings box is not open');
      return Result.success(null);
    }
    final box = Hive.box(HiveBoxNames.settings);
    final filePath = box.get('lastAutoBackupPath', defaultValue: '') as String;
    if (filePath.isEmpty) return Result.success(null);
    try {
      await deleteBackupFile(File(filePath));
      return Result.success(null);
    } catch (e) {
      _logger.w(
        'Could not delete auto-backup file ${redactPath(filePath)}',
        e,
      );
      return Result.failure(e.toString());
    }
  }

  /// Deletes one backup file. Overridable so tests can exercise the
  /// failure path (permission error) without relying on the filesystem.
  @visibleForTesting
  Future<void> deleteBackupFile(File file) async {
    if (await file.exists()) await file.delete();
  }

  /// Removes staging directories left behind by a killed export.
  ///
  /// Every export stages its payload in a `.studyking-backup-*` directory
  /// under the destination and deletes it in `finally`; a process kill skips
  /// that cleanup and leaves a plaintext backup fragment behind (#1610).
  Future<void> _sweepStaleStagingDirs(Directory dir) async {
    try {
      await for (final entity in dir.list()) {
        if (entity is! Directory ||
            !path.basename(entity.path).startsWith('.studyking-backup-')) {
          continue;
        }
        try {
          await entity.delete(recursive: true);
        } on FileSystemException catch (e) {
          _logger.w(
            'Could not remove stale backup staging directory ${entity.path}',
            e,
          );
        }
      }
    } on FileSystemException catch (e) {
      _logger.w('Could not sweep stale backup staging directories', e);
    }
  }

  static encrypt.Key _deriveKey(
    String password,
    Uint8List salt, {
    int kdfId = kdfPbkdf2HmacSha256,
    int iterations = _kdfIterations,
  }) {
    if (kdfId != kdfPbkdf2HmacSha256) {
      throw FormatException('Unsupported KDF id: $kdfId');
    }
    final derivation = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(salt, iterations, 32));
    return encrypt.Key(
      derivation.process(Uint8List.fromList(utf8.encode(password))),
    );
  }

  static Uint8List _uint32(int value) {
    final bytes = Uint8List(4);
    ByteData.view(bytes.buffer).setUint32(0, value, Endian.big);
    return bytes;
  }

  static int _readUint32(Uint8List data, int offset) =>
      ByteData.sublistView(data, offset, offset + 4).getUint32(0, Endian.big);

  static Uint8List _encryptData((Uint8List, String) input) {
    final (data, password) = input;
    return _encryptWithKdf(
      data,
      password,
      kdfId: kdfPbkdf2HmacSha256,
      iterations: _kdfIterations,
    );
  }

  /// Encrypts [data] into the SKB4 envelope with explicit KDF parameters.
  /// Test seam for producing files whose header declares non-default
  /// parameters (#1486).
  @visibleForTesting
  static Uint8List encryptWithKdfParams(
    Uint8List data,
    String password, {
    required int kdfId,
    required int iterations,
  }) => _encryptWithKdf(data, password, kdfId: kdfId, iterations: iterations);

  /// SKB4 layout:
  /// `magic(4) | kdfId(1) | iterations(4, big-endian) | salt(16) | nonce(12) | ciphertext+tag`.
  static Uint8List _encryptWithKdf(
    Uint8List data,
    String password, {
    required int kdfId,
    required int iterations,
  }) {
    final salt = encrypt.IV.fromSecureRandom(_saltLength).bytes;
    final nonce = encrypt.IV.fromSecureRandom(_nonceLength);
    final encrypter = encrypt.Encrypter(
      encrypt.AES(
        _deriveKey(password, salt, kdfId: kdfId, iterations: iterations),
        mode: encrypt.AESMode.gcm,
      ),
    );
    final encrypted = encrypter.encryptBytes(data, iv: nonce);
    final output = BytesBuilder(copy: false)
      ..add(_encryptedMagic)
      ..addByte(kdfId)
      ..add(_uint32(iterations))
      ..add(salt)
      ..add(nonce.bytes)
      ..add(encrypted.bytes);
    return output.takeBytes();
  }

  static bool _hasMagic(Uint8List data, List<int> magic) =>
      data.length >= magic.length &&
      Iterable<int>.generate(magic.length).every((i) => data[i] == magic[i]);

  static bool _isEncryptedBackup(Uint8List data) =>
      _hasMagic(data, _encryptedMagic) ||
      _hasMagic(data, _legacyEncryptedMagic);

  static Uint8List _decryptData((Uint8List, String) input) {
    final (data, password) = input;
    if (_hasMagic(data, _encryptedMagic)) {
      const headerLength = 4 + 1 + 4;
      if (data.length < headerLength) {
        throw const FormatException('Encrypted backup is incomplete');
      }
      final kdfId = data[4];
      final iterations = _readUint32(data, 5);
      return _decryptEnvelope(
        data,
        password,
        saltStart: headerLength,
        kdfId: kdfId,
        iterations: iterations,
      );
    }
    if (_hasMagic(data, _legacyEncryptedMagic)) {
      // SKB3 never recorded its KDF parameters: they were fixed to
      // PBKDF2-HMAC-SHA256 with 600000 iterations (#1486).
      return _decryptEnvelope(
        data,
        password,
        saltStart: _legacyEncryptedMagic.length,
        kdfId: kdfPbkdf2HmacSha256,
        iterations: _kdfIterations,
      );
    }
    return _decryptLegacyData(data, password);
  }

  static Uint8List _decryptEnvelope(
    Uint8List data,
    String password, {
    required int saltStart,
    required int kdfId,
    required int iterations,
  }) {
    if (iterations <= 0 || iterations > _maxKdfIterations) {
      throw FormatException('Invalid KDF iteration count: $iterations');
    }
    final nonceStart = saltStart + _saltLength;
    final ciphertextStart = nonceStart + _nonceLength;
    if (data.length < ciphertextStart + _tagLength) {
      throw const FormatException('Encrypted backup is incomplete');
    }
    final salt = data.sublist(saltStart, nonceStart);
    final nonce = encrypt.IV(data.sublist(nonceStart, ciphertextStart));
    final encrypter = encrypt.Encrypter(
      encrypt.AES(
        _deriveKey(password, salt, kdfId: kdfId, iterations: iterations),
        mode: encrypt.AESMode.gcm,
      ),
    );
    return Uint8List.fromList(
      encrypter.decryptBytes(
        encrypt.Encrypted(data.sublist(ciphertextStart)),
        iv: nonce,
      ),
    );
  }

  /// Decrypts a pre-SKB3 backup: AES-256-CBC with a key derived from the
  /// first 32 hex chars of `sha256(password)` and the file's first 16 bytes
  /// as IV.
  ///
  /// This format has no MAC, so a corrupt or tampered file cannot be
  /// distinguished from a genuine one. It is kept only as a migration path
  /// (#1428): [restoreData] refuses its output unless it matches
  /// [_isLegacyBackupEnvelope], and a successful restore logs that the backup
  /// should be re-exported in the authenticated format.
  ///
  /// Removal plan: delete this method and the legacy fallback in
  /// [restoreData] once backups written before SKB3 are no longer expected;
  /// the envelope check above is the guard that keeps the path from accepting
  /// arbitrary unauthenticated ciphertext until then.
  static Uint8List _decryptLegacyData(Uint8List data, String password) {
    if (data.length < 16) {
      throw ArgumentError('Encrypted data too short');
    }
    final iv = encrypt.IV(data.sublist(0, 16));
    final ciphertext = data.sublist(16);
    final key = encrypt.Key.fromUtf8(
      sha256.convert(utf8.encode(password)).toString().substring(0, 32),
    );
    final encrypter = encrypt.Encrypter(
      encrypt.AES(key, mode: encrypt.AESMode.cbc),
    );
    return Uint8List.fromList(
      encrypter.decryptBytes(encrypt.Encrypted(ciphertext), iv: iv),
    );
  }

  /// Shape of every backup this app accepts: a known format version, an
  /// export timestamp and a boxes map.
  static bool _isBackupEnvelope(Map<String, dynamic> data) =>
      const [1, 2, 3].contains(data['version']) &&
      data['exportedAt'] is String &&
      data['boxes'] is Map<String, dynamic>;

  /// Shape of legacy exports written before the SKB magic existed: version 1
  /// (plain) or 2 (compressed) — the only versions the CBC format ever
  /// wrote — a string `exportedAt` and a `boxes` map whose values are lists
  /// of records. Anything else after a CBC decrypt means the password was
  /// wrong or the ciphertext is corrupt (#1428).
  static bool _isLegacyBackupEnvelope(Map<String, dynamic> data) {
    if (!const [1, 2].contains(data['version'])) return false;
    if (data['exportedAt'] is! String) return false;
    final boxes = data['boxes'];
    if (boxes is! Map<String, dynamic>) return false;
    return boxes.values.every(
      (records) =>
          records is List && records.every((record) => record is Map),
    );
  }

  /// Round-trips [staged] (an encrypted, compressed backup payload) with
  /// [password] and checks it decodes to exactly [expectedJson]. Returns null
  /// when the round trip matches, otherwise a short reason.
  ///
  /// Runs before the staged file replaces the previous backup so a mistyped
  /// or misapplied password can never destroy a restorable backup (#1387).
  @visibleForTesting
  static String? verifyStagedBackupPayload((Uint8List, String, String) input) {
    final (staged, password, expectedJson) = input;
    try {
      final decrypted = _decryptData((staged, password));
      final roundTrip = utf8.decode(GZipDecoder().decodeBytes(decrypted));
      if (roundTrip != expectedJson) {
        return 'decrypted payload does not match the exported data';
      }
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  Future<Result<String>> exportSingleBox({
    required String boxName,
    required List<Map<String, dynamic>> records,
  }) async {
    return exportAllData(
      boxData: {boxName: records},
      filename: '${boxName}_backup',
    );
  }

  Future<Result<Map<String, List<Map<String, dynamic>>>>> restoreData(
    String filePath, {
    String? encryptionPassword,
  }) async {
    if (kIsWeb) {
      return Result.dataFailure(
        DataFailure(DataFailureCode.backupNotSupportedOnWeb),
      );
    }
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        return Result.dataFailure(
          DataFailure(
            DataFailureCode.backupFileNotFound,
            params: {'path': filePath},
          ),
        );
      }

      // Reject oversized files by their declared on-disk size before reading
      // or expanding anything (gzip bombs expand far beyond their file size).
      final isSkbak = filePath.toLowerCase().endsWith('.skbak');
      final declaredSize = await file.length();
      if (isSkbak && declaredSize > maxCompressedBackupBytes) {
        _logger.w(
          'Backup too large: $declaredSize bytes exceeds '
          '$maxCompressedBackupBytes byte compressed limit',
        );
        return Result.failure(backupTooLarge);
      }
      if (!isSkbak && declaredSize > maxDecompressedBackupBytes) {
        _logger.w(
          'Backup too large: $declaredSize bytes exceeds '
          '$maxDecompressedBackupBytes byte decompressed limit',
        );
        return Result.failure(backupTooLarge);
      }

      late Map<String, dynamic> data;
      if (isSkbak) {
        var bytes = await file.readAsBytes();
        if (_isEncryptedBackup(bytes)) {
          final password = encryptionPassword;
          if (password == null || password.isEmpty) {
            return Result.dataFailure(
              DataFailure(DataFailureCode.backupPasswordRequired),
            );
          }
          try {
            bytes = await compute(_decryptData, (bytes, password));
          } catch (e, stackTrace) {
            _logger.w('Failed to decrypt backup data', e, stackTrace);
            return Result.dataFailure(
              DataFailure(DataFailureCode.backupDecryptionFailed),
            );
          }
          if (bytes.length > maxDecompressedBackupBytes) {
            _logger.w(
              'Backup too large: decrypted ${bytes.length} bytes exceeds '
              '$maxDecompressedBackupBytes byte decompressed limit',
            );
            return Result.failure(backupTooLarge);
          }
          final (:tooLarge, :json) = await _decodePayload(bytes, gzipped: true);
          if (tooLarge) return Result.failure(backupTooLarge);
          if (json == null) return Result.failure(invalidBackupFormat);
          data = json;
        } else {
          // No declared magic: either a plain gzip backup or a legacy CBC
          // ciphertext. The legacy IV is random, so its first bytes can
          // coincide with the gzip magic; only accept the gzip reading when
          // it really decodes to a backup envelope (#570).
          Map<String, dynamic>? plain;
          try {
            final (:tooLarge, :json) = await _decodePayload(
              bytes,
              gzipped: true,
            );
            if (tooLarge) return Result.failure(backupTooLarge);
            plain = json;
          } catch (e) {
            _logger.w(
              'Backup payload is not gzip-compressed JSON '
              '(${_safeErrorSummary(e)})',
            );
          }
          if (plain != null && _isBackupEnvelope(plain)) {
            data = plain;
          } else {
            final password = encryptionPassword;
            if (password == null || password.isEmpty) {
              return Result.failure(passwordRequired);
            }
            final Uint8List decrypted;
            try {
              decrypted = await compute(_decryptData, (bytes, password));
            } catch (e, stackTrace) {
              _logger.w('Failed to decrypt legacy backup data', e, stackTrace);
              return Result.failure(decryptionFailed);
            }
            Map<String, dynamic>? legacy;
            try {
              final (:tooLarge, :json) = await _decodePayload(
                decrypted,
                gzipped: true,
              );
              if (tooLarge) return Result.failure(backupTooLarge);
              legacy = json;
            } catch (e) {
              _logger.w(
                'Failed to decode legacy backup payload '
                '(${_safeErrorSummary(e)})',
              );
            }
            if (legacy == null || !_isLegacyBackupEnvelope(legacy)) {
              _logger.w(
                'Refusing legacy CBC backup: payload does not match the '
                'documented version 1/2 envelope with a boxes map (#1428)',
              );
              return Result.failure(decryptionFailed);
            }
            _logger.w(
              'Restoring a legacy unauthenticated AES-CBC backup from '
              '$filePath; re-export it as an authenticated encrypted backup '
              '(see the removal plan in DataBackupService._decryptLegacyData)',
            );
            data = legacy;
          }
        }
      } else {
        // Decode explicitly so an undecodable file surfaces as a
        // [FormatException] (mapped to the stable sentinel below) instead of
        // a raw [FileSystemException] carrying decoder text to the UI.
        final (tooLarge: _, :json) = await _decodePayload(
          await file.readAsBytes(),
          gzipped: false,
        );
        if (json == null) return Result.failure(invalidBackupFormat);
        data = json;
      }

      if (!_isBackupEnvelope(data)) {
        return Result.dataFailure(
          DataFailure(DataFailureCode.invalidBackupFormat),
        );
      }

      // Migration state is device-local, so an older backup may still carry
      // pre-migration rows; the schema version decides whether they must be
      // migrated after restore. A backup from a newer schema cannot be
      // understood by this app version and is refused before any write.
      final schemaVersion = data['schemaVersion'];
      if (schemaVersion != null && schemaVersion is! int) {
        return Result.dataFailure(
          DataFailure(DataFailureCode.invalidBackupFormat),
        );
      }
      if (schemaVersion is int &&
          schemaVersion > DatabaseMigration.currentVersionNum) {
        _logger.w(
          'Refusing backup from newer schema $schemaVersion '
          '(current ${DatabaseMigration.currentVersionNum})',
        );
        return Result.dataFailure(
          DataFailure(
            DataFailureCode.invalidBackupFormat,
            params: {'reason': 'newer_schema', 'schemaVersion': schemaVersion},
          ),
        );
      }

      final boxes = data['boxes'] as Map<String, dynamic>;
      final result = <String, List<Map<String, dynamic>>>{};
      for (final entry in boxes.entries) {
        final list = entry.value as List;
        result[entry.key] = List<Map<String, dynamic>>.from(list);
      }

      final totalRecords = result.values.fold(0, (int s, l) => s + l.length);
      _logger.i(
        'Backup loaded from $filePath (${result.length} boxes, $totalRecords records)',
      );
      return Result.success(result);
    } catch (e) {
      if (e is FormatException) {
        _logger.w('Failed to restore backup (${_safeErrorSummary(e)})');
        return Result.failure(invalidBackupFormat);
      }
      _logger.w('Failed to restore backup', e);
      return Result.dataFailure(
        DataFailure(
          DataFailureCode.backupRestoreFailed,
          technicalDetail: e.toString(),
        ),
      );
    }
  }

  /// Type-only summary of [error] for logging: the raw exception text can
  /// embed backup contents, so only the type and a [FormatException] offset
  /// are kept (#4078).
  static String _safeErrorSummary(Object error) {
    if (error is FormatException) {
      final offset = error.offset;
      return offset == null
          ? 'FormatException'
          : 'FormatException at character $offset';
    }
    return error.runtimeType.toString();
  }

  /// Gunzips (when [gzipped]) and parses a backup payload off the UI isolate
  /// (#1079). `json` is null when the payload is not a JSON object. A decoder
  /// [FormatException] is rethrown; only log it through [_safeErrorSummary],
  /// its text can embed API keys from the backup (#4078).
  Future<({bool tooLarge, Map<String, dynamic>? json})> _decodePayload(
    Uint8List bytes, {
    required bool gzipped,
  }) async {
    final result = await compute(_parsePayload, (
      bytes,
      gzipped,
      maxDecompressedBackupBytes,
    ));
    if (result.tooLarge) {
      _logger.w(
        'Backup decompressed payload exceeds '
        '$maxDecompressedBackupBytes byte limit',
      );
    } else if (result.json == null) {
      _logger.w('Backup payload is not a JSON object');
    }
    return result;
  }

  static ({bool tooLarge, Map<String, dynamic>? json}) _parsePayload(
    (Uint8List, bool, int) input,
  ) {
    var (bytes, gzipped, limit) = input;
    if (gzipped) {
      // Chunk by chunk, so a gzip bomb is dropped as soon as it passes the
      // limit instead of being expanded into memory first.
      final builder = BytesBuilder(copy: false);
      var total = 0;
      final input = gzip.decoder.startChunkedConversion(
        _LimitedSink((chunk) {
          total += chunk.length;
          if (total > limit) return;
          builder.add(chunk);
        }),
      );
      for (var i = 0; i < bytes.length && total <= limit; i += 16 * 1024) {
        input.add(bytes.sublist(i, i + 16 * 1024 < bytes.length ? i + 16 * 1024 : bytes.length));
      }
      if (total > limit) return (tooLarge: true, json: null);
      input.close();
      if (total > limit) return (tooLarge: true, json: null);
      bytes = builder.takeBytes();
    }
    final decoded = jsonDecode(utf8.decode(bytes));
    return (
      tooLarge: false,
      json: decoded is Map<String, dynamic> ? decoded : null,
    );
  }
  static Object? _decodeBackupValue(
    Map<String, dynamic> record, {
    String? boxName,
    ({String previousId, String currentId})? studentIdRemap,
  }) {
    final value = record['_backupValue'];
    if (record['_backupValueType'] == 'DateTime' && value is String) {
      return DateTime.tryParse(value) ?? value;
    }
    if (studentIdRemap != null &&
        boxName != null &&
        value is String &&
        _jsonStudentIdBoxes.contains(boxName)) {
      return _remapEmbeddedStudentId(value, studentIdRemap) ?? value;
    }
    return value;
  }

  /// Rewrites the `studentId` embedded in a JSON-encoded box value (focus
  /// sessions and legacy session rows are stored as JSON strings, not as
  /// records with a top-level `studentId` field).
  ///
  /// Returns null when the value is not a JSON object, has no string
  /// `studentId`, or belongs to another student, so the caller keeps the
  /// original string untouched.
  static String? _remapEmbeddedStudentId(
    String jsonValue,
    ({String previousId, String currentId}) remap,
  ) {
    final (:previousId, :currentId) = remap;
    if (previousId == currentId) return null;
    try {
      final decoded = jsonDecode(jsonValue);
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['studentId'] != previousId) return null;
      decoded['studentId'] = currentId;
      return jsonEncode(decoded);
    } on FormatException catch (e) {
      _logger.w('Could not remap embedded student id in backup value', e);
      return null;
    }
  }

  /// Plaintext credential fields a legacy settings record may still carry.
  ///
  /// Older builds persisted the LLM keys inside the settings JSON; current
  /// models keep them in secure storage only.
  static const legacyCredentialKeys = ['apiKey', 'backupApiKey'];

  /// Collects plaintext API keys embedded in legacy settings [records].
  ///
  /// Only records that [decodeSettingsRecord] treats as a [SettingsBox]
  /// payload are inspected, because only those get rewritten without their
  /// keys. The result maps each credential name (`apiKey`, `backupApiKey`)
  /// to its value so the caller can move it into secure storage before the
  /// restore strips it (#1371).
  static Map<String, String> extractLegacyCredentials(
    List<Map<String, dynamic>> records,
  ) {
    final credentials = <String, String>{};
    for (final record in records) {
      final tag = record[backupRecordTypeKey];
      final isSettingsPayload =
          tag == settingsBoxRecordType ||
          (tag == null && _isSettingsBoxPayload(record));
      if (!isSettingsPayload) continue;
      for (final name in legacyCredentialKeys) {
        final value = record[name];
        if (value is String && value.isNotEmpty) {
          credentials[name] = value;
        }
      }
    }
    return credentials;
  }

  /// Decodes one settings-box backup record. Only the record tagged
  /// [settingsBoxRecordType] at export (or, for untagged legacy backups, a
  /// record shaped like `SettingsBox.toJson`) goes through
  /// `SettingsBox.fromJson`; every other record — `prepBudgetCaps`,
  /// quiet-hour values, `llmProvider`, legacy per-key settings — is returned
  /// unchanged so restore cannot replace it with a default SettingsBox map.
  /// The envelope tag is stripped and never reaches storage.
  ///
  /// A SettingsBox payload is merged onto the current settings record
  /// ([currentSettings], or the live Hive record when omitted): only keys
  /// actually present in the backup override current values, so restoring
  /// an older backup that predates a field cannot reset that field to its
  /// model default.
  static Map<String, dynamic> decodeSettingsRecord(
    Map<String, dynamic> json, {
    Map<String, dynamic>? currentSettings,
  }) {
    final record = Map<String, dynamic>.of(json);
    final tag = record.remove(backupRecordTypeKey);
    if (tag == settingsBoxRecordType ||
        (tag == null && _isSettingsBoxPayload(record))) {
      final current = currentSettings ?? _currentSettingsRecord();
      final merged = <String, dynamic>{
        if (current != null) ...current,
        ...record,
      };
      return SettingsBox.fromJson(merged).toJson();
    }
    return record;
  }

  /// Live `settings` record as a plain map, or null when unavailable
  /// (box closed/not yet restored), in which case restore falls back to
  /// model defaults for absent keys.
  static Map<String, dynamic>? _currentSettingsRecord() {
    try {
      if (!Hive.isBoxOpen(HiveBoxNames.settings)) return null;
      final stored = Hive.box(HiveBoxNames.settings).get('settings');
      if (stored is SettingsBox) return stored.toJson();
      if (stored is Map) return Map<String, dynamic>.from(stored);
    } catch (e) {
      _logger.w('Failed to read current settings for restore merge', e);
    }
    return null;
  }

  /// Decodes one mastery-improvement-metrics backup record back into a
  /// [MasteryImprovementMetric] so the typed-box `accepts` check passes.
  /// Handles both tagged exports and untagged legacy maps. The envelope tag
  /// is stripped and never reaches storage.
  static MasteryImprovementMetric decodeMasteryMetricRecord(
    Map<String, dynamic> json,
  ) {
    final record = Map<String, dynamic>.of(json)..remove(backupRecordTypeKey);
    return MasteryImprovementMetric.fromJson(record);
  }

  /// Keys holding credential material in the settings box: the legacy
  /// `apiKey`/`backupApiKey` records and per-service `apiKey_<service>` ones.
  static bool _isSensitiveSettingsKey(Object? key) =>
      SecureApiKeyService.isLegacySecretKey(key);

  /// Strips credential material from the settings records of [boxData]
  /// while keeping every other preference (theme, font size, accessibility
  /// flags, prep-budget caps, quiet hours, ...).
  ///
  /// The "exclude sensitive data" export option used to drop the whole
  /// settings box, so restoring such a backup silently reset every
  /// preference (#2077). Records keyed by a sensitive name are dropped
  /// entirely; sensitive fields inside an otherwise safe record (legacy
  /// settings maps that merged credentials into the `settings` payload) are
  /// removed in place.
  static void stripSensitiveSettings(
    Map<String, List<Map<String, dynamic>>> boxData,
  ) {
    final records = boxData[HiveBoxNames.settings];
    if (records == null) return;
    final kept = <Map<String, dynamic>>[];
    for (final record in records) {
      if (_isSensitiveSettingsKey(record['_backupKey'])) continue;
      final sanitized = Map<String, dynamic>.of(record)
        ..removeWhere((key, _) => _isSensitiveSettingsKey(key));
      kept.add(sanitized);
    }
    if (kept.isEmpty) {
      boxData.remove(HiveBoxNames.settings);
    } else {
      boxData[HiveBoxNames.settings] = kept;
    }
  }

  static bool _isSettingsBoxPayload(Map<String, dynamic> record) =>
      SettingsBox.identityJsonFields.any(record.containsKey);
}

/// Hands every decompressed chunk to [_onChunk] as the decoder produces it.
class _LimitedSink implements Sink<List<int>> {
  const _LimitedSink(this._onChunk);

  final void Function(List<int> chunk) _onChunk;

  @override
  void add(List<int> chunk) => _onChunk(chunk);

  @override
  void close() {}
}

class _BackupBox<T> {
  const _BackupBox(this.box, {this.contract});

  final Box<T> box;

  /// Declared record contract for a `Box<dynamic>`; null for typed boxes,
  /// whose element type [T] is the contract.
  final BackupRecordContract? contract;

  bool accepts(Object? key, Object? value) {
    final contract = this.contract;
    if (contract != null) return contract(key, value);
    // Fail closed: a dynamic box without a declared contract has no known
    // consumer shape, so nothing may be written into it.
    if (T == dynamic) return false;
    return value is T;
  }

  Future<void> putAll(Map<dynamic, dynamic> records) =>
      box.putAll(Map<dynamic, T>.from(records));
}

/// Minimal writable surface used while applying a restore or clearing data.
///
/// Production code adapts Hive boxes ([_HiveRestoreTarget]); tests implement
/// this interface directly to inject a throwing box and verify rollback.
abstract interface class RestoreTarget implements AtomicBoxTarget {
  /// Whether [value] at [key] may be written back into this box: the Hive
  /// element type for typed boxes, the declared record contract for
  /// `Box<dynamic>` ones (fail closed when none is declared).
  bool accepts(Object? key, Object? value);
  bool containsKey(Object? key);
}

/// Minimal storage surface for the in-flight restore journal (#3929).
///
/// Production adapts [HiveBoxNames.restoreJournal]
/// ([_HiveRestoreJournalStore]); tests override
/// [DataBackupService.openRestoreJournalStore] to inject a failing store.
abstract interface class RestoreJournalStore {
  /// False when the journal box is not open (ad-hoc Hive setups such as
  /// unit tests): the restore then runs without crash protection instead of
  /// failing. The app always opens the box during startup.
  bool get isAvailable;

  /// The raw journal record, or null when no restore is pending. May throw
  /// when the stored record cannot be decoded; callers must treat that as an
  /// unreadable journal, not as "no journal".
  Object? read();

  Future<void> write(Map<String, dynamic> journal);

  Future<void> delete();
}

class _HiveRestoreJournalStore implements RestoreJournalStore {
  const _HiveRestoreJournalStore();

  Box<dynamic>? get _box => Hive.isBoxOpen(HiveBoxNames.restoreJournal)
      ? Hive.box<dynamic>(HiveBoxNames.restoreJournal)
      : null;

  @override
  bool get isAvailable => _box != null;

  @override
  Object? read() => _box?.get(DataBackupService.restoreJournalKey);

  @override
  Future<void> write(Map<String, dynamic> journal) async {
    final box = _box;
    if (box == null) {
      // Only reachable if the box was closed concurrently; the caller checks
      // isAvailable first. Never fail a restore over a journal race.
      DataBackupService._logger.w(
        'The restore journal box closed mid-restore',
      );
      return;
    }
    await box.putAll({DataBackupService.restoreJournalKey: journal});
    await box.flush();
  }

  @override
  Future<void> delete() async {
    final box = _box;
    if (box == null) return;
    await box.delete(DataBackupService.restoreJournalKey);
    await box.flush();
  }
}

class _HiveRestoreTarget implements RestoreTarget {
  const _HiveRestoreTarget(this._box);

  final _BackupBox<dynamic> _box;

  @override
  bool accepts(Object? key, Object? value) => _box.accepts(key, value);

  @override
  bool containsKey(Object? key) => _box.box.containsKey(key);

  @override
  Map<dynamic, dynamic> readAll() =>
      Map<dynamic, dynamic>.from(_box.box.toMap());

  @override
  Future<void> writeAll(Map<dynamic, dynamic> records) => _box.putAll(records);

  @override
  Future<void> deleteKeys(Iterable<dynamic> keys) =>
      _box.box.deleteAll(keys.toList());

  @override
  Future<void> flush() => _box.box.flush();
}

class _RestoreWrite {
  const _RestoreWrite(
    this.boxName,
    this.target,
    this.records, {
    this.preserveExisting = false,
  });

  final String boxName;
  final RestoreTarget target;
  final Map<dynamic, dynamic> records;

  /// When true, overwrite mode writes [records] but does not delete the
  /// current keys missing from it: at least one record of this box was
  /// skipped and could have replaced one of them (#4053).
  final bool preserveExisting;
}

/// What [DataBackupService.collectAllBoxData] read from Hive.
///
/// [skippedBoxes] lists backup boxes that were not open (or whose keys could
/// not be listed) at collection time, so an export flow can warn before
/// sharing an incomplete backup instead of treating a partial snapshot as
/// complete (#2210). [unreadableRecords] lists, per box, the individual
/// records that could not be read or converted and were left out (#3326).
class BackupSnapshot {
  const BackupSnapshot({
    required this.boxData,
    required this.skippedBoxes,
    this.unreadableRecords = const {},
  });

  /// Box name → serialized records for every box that was read.
  final Map<String, List<Map<String, dynamic>>> boxData;

  /// Backup boxes that could not be read and are missing from [boxData].
  final List<String> skippedBoxes;

  /// Box name → storage keys of records that could not be read or converted.
  /// The boxes themselves are still present in [boxData] with their readable
  /// records.
  final Map<String, List<String>> unreadableRecords;

  /// True when every backup box was read. Record-level completeness is
  /// separate: see [hasUnreadableRecords].
  bool get isComplete => skippedBoxes.isEmpty;

  /// True when at least one record was dropped from the snapshot.
  bool get hasUnreadableRecords => unreadableRecords.isNotEmpty;

  /// Total number of records in [boxData].
  int get recordCount =>
      boxData.values.fold(0, (int total, records) => total + records.length);
}

/// What a restore actually applied, as opposed to what the backup contained.
///
/// In merge mode records whose key already exists in the target box (or that
/// have no restorable key) are skipped rather than silently dropped; the
/// counts let the UI report the difference.
class RestoreOutcome {
  const RestoreOutcome({
    required this.appliedBoxes,
    required this.appliedRecords,
    required this.skippedRecords,
    this.skippedBoxes = const [],
    this.migrationError,
  });

  /// Boxes that received at least one record.
  final int appliedBoxes;

  /// Records actually written to storage.
  final int appliedRecords;

  /// Records left untouched: merge mode already had their key, the record
  /// carried no restorable key (any mode), or it belonged to a legacy
  /// identity box (#2358).
  final int skippedRecords;

  /// Boxes with at least one skipped record. In overwrite mode those boxes
  /// keep their existing records, so a caller can explain what was left
  /// untouched instead of reporting a clean overwrite (#4053).
  final List<String> skippedBoxes;

  /// Set when the restore writes succeeded but the follow-up legacy session
  /// migration failed. The data is in place, so this is not a failed restore:
  /// callers must still refresh their state, but word it as partial success.
  final String? migrationError;

  /// True when merge mode left every record untouched: nothing was written
  /// and something was skipped, so reporting a full success would hide it.
  bool get allSkipped => appliedRecords == 0 && skippedRecords > 0;
}

/// What [DataBackupService.recoverPendingRestore] did.
class RestoreRecovery {
  const RestoreRecovery({this.recovered = false, this.migrationError});

  /// True when an interrupted restore was found and completed.
  final bool recovered;

  /// Set when the restored boxes are written but the follow-up legacy
  /// session migration failed. The journal is kept so the next launch retries
  /// the migration; the data itself is already in place.
  final String? migrationError;
}

class _AtomicBatchException implements Exception {
  const _AtomicBatchException(this.failure);

  final AtomicBoxBatchFailure failure;

  @override
  String toString() => failure.message;
}
