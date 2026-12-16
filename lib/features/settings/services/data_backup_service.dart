import 'package:studyking/core/data/models/mastery_improvement_metric_model.dart';
import 'dart:convert';
import 'dart:io' show File, FileSystemException;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:flutter/foundation.dart' show compute, kIsWeb, visibleForTesting;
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
import 'package:studyking/features/dashboard/data/models/badge_model.dart'
    show BadgeModel;
import 'package:studyking/features/flashcards/data/models/concept_map_model.dart'
    show ConceptMap;
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart'
    show Flashcard;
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
import 'package:studyking/features/settings/data/models/settings_box.dart'
    show SettingsBox;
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

import '../../../core/data/hive_box_names.dart';
import '../../../core/errors/result.dart';
import '../../../core/utils/logger.dart';

class DataBackupService {
  static final Logger _logger = const Logger('DataBackupService');
  static const _encryptedMagic = [0x53, 0x4b, 0x42, 0x33]; // SKB3
  static const _saltLength = 16;
  static const _nonceLength = 12;
  static const _tagLength = 16;
  static const passwordRequired = 'Backup_password_required';
  static const decryptionFailed = 'Decryption_failed';

  /// Envelope marker added at export to records whose restore type cannot be
  /// derived from the box name alone. The settings box mixes a SettingsBox
  /// payload with unrelated raw values (e.g. `prepBudgetCaps`), and
  /// mastery-improvement metrics export as plain maps while their box is
  /// typed; without this tag restore cannot tell them apart.
  static const backupRecordTypeKey = '_backupRecordType';

  /// Tag value for records holding a [SettingsBox] payload.
  static const settingsBoxRecordType = 'SettingsBox';

  /// Tag value for records holding a [MasteryImprovementMetric] payload.
  static const masteryMetricRecordType = 'MasteryImprovementMetric';

  /// Keys always emitted by `SettingsBox.toJson`. Used to recognise untagged
  /// legacy backups, where the settings payload has no [backupRecordTypeKey].
  static const _settingsBoxSentinels = {'themeMode', 'fontSize', 'apiBaseUrl'};

  /// Collects data from all open Hive boxes into a map of box name → records.
  Map<String, List<Map<String, dynamic>>> collectAllBoxData() {
    final data = <String, List<Map<String, dynamic>>>{};
    final boxNames = HiveBoxNames.allBackupBoxes;
    for (final boxName in boxNames) {
      if (!Hive.isBoxOpen(boxName)) {
        _logger.w('Backup skipped unavailable box $boxName');
        continue;
      }
      final box = _openBackupBox(boxName).box;
      final records = <Map<String, dynamic>>[];
      for (final entry in box.toMap().entries) {
        final value = entry.value;
        final Map<String, dynamic> record;
        if (value is SettingsBox) {
          // Tagged so restore normalises only this payload and leaves
          // unrelated raw settings values (prepBudgetCaps, quiet hours, ...)
          // untouched.
          record = {
            ...value.toJson(),
            backupRecordTypeKey: settingsBoxRecordType,
          };
        } else if (value is MasteryImprovementMetric) {
          // The metrics box is typed; restore must rebuild the object from
          // this map instead of storing the map itself.
          record = {
            ...value.toJson(),
            backupRecordTypeKey: masteryMetricRecordType,
          };
        } else if (value is Map) {
          record = Map<String, dynamic>.from(value);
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
        records.add({...record, '_backupKey': entry.key});
      }
      if (records.isNotEmpty) data[boxName] = records;
    }
    return data;
  }

  /// Resolves the writable box surface for [name].
  ///
  /// A separate method (rather than direct Hive access) so tests can
  /// substitute a throwing [RestoreTarget] and verify that a mid-restore
  /// failure leaves every box in its pre-restore state.
  @visibleForTesting
  RestoreTarget openRestoreTarget(String name) =>
      _HiveRestoreTarget(_openBackupBox(name));

  /// Validates all selected boxes and records before applying any changes.
  ///
  /// When [studentIdRemap] is provided, storage keys derived from the old
  /// student id are rewritten to the current one: `studentAvailability` and
  /// `planContext` are keyed by student id, and `agentMemory` keys embed it
  /// (`agent_fact_<id>_…`, `agent_session_<id>_…`, `agent_sessions_<id>`,
  /// `agent_profile_<id>`). Without the remap those records would restore
  /// under the old key and become invisible to the current student.
  ///
  /// The write phase is atomic: every touched box is snapshotted first, and
  /// if any write or stale-record deletion throws, all touched boxes are
  /// rolled back to their snapshots before the failure is returned.
  Future<Result<void>> applyRestore(
    Map<String, List<Map<String, dynamic>>> data, {
    required bool merge,
    required Object? Function(String, Map<String, dynamic>) deserialize,
    ({String previousId, String currentId})? studentIdRemap,
  }) async {
    final writes = <_RestoreWrite>[];
    try {
      for (final entry in data.entries) {
        if (!HiveBoxNames.allBackupBoxes.contains(entry.key) ||
            !Hive.isBoxOpen(entry.key)) {
          return Result.failure('Unsupported backup box: ${entry.key}');
        }
        final target = openRestoreTarget(entry.key);
        final records = <dynamic, dynamic>{};
        for (final source in entry.value) {
          final record = Map<String, dynamic>.of(source);
          final storedKey = record.remove('_backupKey');
          Object? key = switch ((
            entry.key,
            record['studentId'],
            record['topicId'],
            record['questionId'],
          )) {
            (HiveBoxNames.masteryStates, String student, String topic, _) =>
              '${student}_$topic',
            (HiveBoxNames.questionMasteryStates, String student, _, String question) =>
              '${student}_$question',
            (HiveBoxNames.learningPreferences, String student, _, _) => student,
            (HiveBoxNames.studentAvailability, String student, _, _) =>
              student,
            (HiveBoxNames.settings, _, _, _) => storedKey ?? 'settings',
            _ => storedKey ?? record['id'],
          };
          if (studentIdRemap != null) {
            key = _reconciledRestoreKey(
              boxName: entry.key,
              storedKey: key,
              remap: studentIdRemap,
            );
          }
          if (key is! String && key is! int) {
            // Old backups did not retain the storage key for these records.
            // There is no reliable way to restore them to their original place.
            if (merge) continue;
            return Result.failure('Missing backup key in ${entry.key}');
          }
          if ((key is String && key.length > 255) ||
              (key is int && (key < 0 || key > 0xffffffff))) {
            return Result.failure('Invalid backup key in ${entry.key}');
          }
          if (entry.key == HiveBoxNames.settings &&
              key == 'lastAutoBackupPath') {
            // Device-specific filesystem path from an untrusted backup:
            // never restore it; the share action re-derives a trusted path
            // inside the app documents directory instead.
            _logger.w('Dropped restored lastAutoBackupPath (device-specific)');
            continue;
          }
          if (merge && target.containsKey(key)) continue;
          if (records.containsKey(key)) {
            return Result.failure('Duplicate backup key in ${entry.key}');
          }
          final value = record.containsKey('_backupValue')
              ? _decodeBackupValue(record)
              : deserialize(entry.key, record);
          if (!target.accepts(value) ||
              !_acceptsRestoreValue(entry.key, key, value)) {
            return Result.failure('Invalid backup record in ${entry.key}');
          }
          records[key] = value;
        }
        writes.add(_RestoreWrite(target, records));
      }
      await _applyRestoreWrites(writes, merge: merge);
      return Result.success(null);
    } catch (e, stackTrace) {
      _logger.w('Could not apply backup', e, stackTrace);
      return Result.failure('Could not apply backup: $e');
    }
  }

  /// Rewrites a validated restore [storedKey] from the previous student id to
  /// the current one for boxes whose keys embed the student id but whose
  /// records carry no `studentId` field (`planContext`, `agentMemory`).
  static Object? _reconciledRestoreKey({
    required String boxName,
    required Object? storedKey,
    required ({String previousId, String currentId}) remap,
  }) {
    final (:previousId, :currentId) = remap;
    if (previousId == currentId) return storedKey;
    if (boxName == HiveBoxNames.planContext) return currentId;
    if (boxName == HiveBoxNames.agentMemory && storedKey is String) {
      return _remapAgentMemoryKey(storedKey, previousId, currentId);
    }
    return storedKey;
  }

  /// Rewrites the student-id segment of an agent-memory storage key.
  /// Unknown key shapes are returned unchanged.
  static String _remapAgentMemoryKey(
    String key,
    String previousId,
    String currentId,
  ) {
    if (previousId.isEmpty) return key;
    if (key == 'agent_profile_$previousId') return 'agent_profile_$currentId';
    if (key == 'agent_sessions_$previousId') {
      return 'agent_sessions_$currentId';
    }
    for (final prefix in ['agent_fact_', 'agent_session_']) {
      if (!key.startsWith(prefix)) continue;
      final rest = key.substring(prefix.length);
      if (rest.startsWith('${previousId}_')) {
        return '$prefix${currentId}_${rest.substring(previousId.length + 1)}';
      }
    }
    return key;
  }

  /// Flat settings-box keys that consumers read with an `as int` cast
  /// (e.g. `main.dart` auto-backup check, SR config). A restored value of
  /// any other type would crash those readers, so restore rejects it.
  static const _settingsIntKeys = {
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
  };

  static const _settingsNumKeys = {'fontSize', 'srMinEaseFactor'};

  static const _settingsBoolKeys = {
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
  };

  static const _settingsStringKeys = {
    'lastAutoBackupDate',
    'lastAutoBackupPath',
    'llmProvider',
    'apiBaseUrl',
    'selectedModel',
    'ocrMode',
    'lastLlmError',
  };

  /// Real per-box validation for boxes opened as `Box<dynamic>`, where
  /// [_BackupBox.accepts] (`value is T`) is always true. Each dynamic box
  /// is checked against the contract its consumers actually assume, so a
  /// wrong-typed record from another app version or an edited backup file
  /// is rejected before any write instead of crashing a later cast
  /// (agent-memory `as String?`, settings `as int` / `as String`, …).
  /// Typed boxes keep relying on [RestoreTarget.accepts].
  static bool _acceptsRestoreValue(String boxName, Object? key, Object? value) {
    switch (boxName) {
      case HiveBoxNames.agentMemory:
        // AgentMemoryStore stores facts, summaries, session lists and
        // profiles exclusively as JSON strings.
        return value is String;
      case HiveBoxNames.answers:
      case HiveBoxNames.planAdherenceMetrics:
      case HiveBoxNames.progress:
      case HiveBoxNames.llmTasks:
      case HiveBoxNames.llmUsageRecords:
      case HiveBoxNames.examResults:
      case HiveBoxNames.idleTasks:
      case HiveBoxNames.bulkIngestionJobs:
        return value is Map;
      case HiveBoxNames.lessonBlocks:
        return value is LessonBlock;
      case HiveBoxNames.tasks:
        return value is TaskModel;
      case HiveBoxNames.dashboardLayoutPrefs:
        return value is String ||
            value is num ||
            value is bool ||
            value is DateTime ||
            value is Map;
      case HiveBoxNames.profile:
        if (key == 'current_profile' ||
            (key is String && key.startsWith('agent_'))) {
          return value is String;
        }
        return value is UserProfile;
      case HiveBoxNames.settings:
        return _acceptsSettingsValue(key, value);
      default:
        return true;
    }
  }

  static bool _acceptsSettingsValue(Object? key, Object? value) {
    if (key == 'settings') return value is Map;
    if (key is! String) return false;
    if (_settingsIntKeys.contains(key)) return value is int;
    if (_settingsNumKeys.contains(key)) return value is num;
    if (_settingsBoolKeys.contains(key)) return value is bool;
    if (_settingsStringKeys.contains(key)) return value is String;
    // Unknown flat keys: scalars and maps only, never collections that no
    // settings consumer expects.
    return value is String ||
        value is num ||
        value is bool ||
        value is DateTime ||
        value is Map;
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
    for (final records in data.values) {
      for (final record in records) {
        final studentId = record['studentId'];
        if (studentId is String && studentId.isNotEmpty) return studentId;
      }
    }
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

  /// Whether [candidatePath] resolves inside [directoryPath] once `.`/`..`
  /// segments are normalized away. Both paths are made absolute first.
  static bool isPathInsideDirectory(String candidatePath, String directoryPath) {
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
    final fileName =
        path.basename(storedPath.replaceAll('\\', '/')).trim();
    if (fileName.isEmpty || fileName == '.' || fileName == '..') return null;
    // Joining the normalized directory with a bare file name (no
    // separators, not `.`/`..`) always lands directly inside it.
    return path.join(path.normalize(documentsDirectoryPath), fileName);
  }

  /// Writes all validated records, then removes stale records in overwrite
  /// mode. Every touched box is snapshotted before the first write; if any
  /// step throws, touched boxes are restored from their snapshots so the
  /// database is never left half-restored.
  static Future<void> _applyRestoreWrites(
    List<_RestoreWrite> writes, {
    required bool merge,
  }) async {
    final snapshots = <MapEntry<RestoreTarget, Map<dynamic, dynamic>>>[];
    for (final write in writes) {
      snapshots.add(
        MapEntry(write.target, Map<dynamic, dynamic>.from(write.target.readAll())),
      );
    }
    try {
      // Write all replacement records before removing any stale records.
      for (final write in writes) {
        await write.target.writeAll(write.records);
      }
      if (!merge) {
        for (final write in writes) {
          final current = write.target.readAll();
          final stale = current.keys
              .where((key) => !write.records.containsKey(key))
              .toList();
          if (stale.isNotEmpty) await write.target.deleteKeys(stale);
        }
      }
    } catch (e) {
      for (final snapshot in snapshots) {
        try {
          await _rollbackRestoreTarget(snapshot.key, snapshot.value);
        } catch (rollbackError, stackTrace) {
          _logger.w(
            'Could not roll back backup box after failed restore',
            rollbackError,
            stackTrace,
          );
        }
      }
      rethrow;
    }
  }

  /// Restores a single box to [before]: removes keys added by the failed
  /// restore, then writes back the original entries (including ones the
  /// failed restore deleted or overwrote).
  static Future<void> _rollbackRestoreTarget(
    RestoreTarget target,
    Map<dynamic, dynamic> before,
  ) async {
    final current = target.readAll();
    final added = current.keys
        .where((key) => !before.containsKey(key))
        .toList();
    if (added.isNotEmpty) await target.deleteKeys(added);
    if (before.isNotEmpty) await target.writeAll(before);
  }

  Future<Result<void>> clearStudyData() async {
    try {
      final boxes = [
        for (final name in HiveBoxNames.allStudyDataBoxes)
          if (Hive.isBoxOpen(name)) _openBackupBox(name).box,
      ];
      for (final box in boxes) {
        await box.clear();
      }
      return Result.success(null);
    } catch (e, stackTrace) {
      _logger.w('Could not clear study data', e, stackTrace);
      return Result.failure('Could not clear study data');
    }
  }

  _BackupBox<dynamic> _openBackupBox(String name) {
    try {
      return _BackupBox(Hive.box<dynamic>(name));
    } on HiveError catch (e) {
      // Hive requires the exact declared type for boxes opened by repositories.
      final typed = switch (name) {
        HiveBoxNames.planContext => _BackupBox(Hive.box<String>(name)),
        HiveBoxNames.masteryImprovementMetrics => _BackupBox(Hive.box<MasteryImprovementMetric>(name)),
        HiveBoxNames.attempts => _BackupBox(Hive.box<StudentAttempt>(name)),
        HiveBoxNames.badges => _BackupBox(Hive.box<BadgeModel>(name)),
        HiveBoxNames.conversations => _BackupBox(
          Hive.box<ConversationMessage>(name),
        ),
        HiveBoxNames.engagementNudges => _BackupBox(
          Hive.box<EngagementNudgeModel>(name),
        ),
        HiveBoxNames.focusSessions => _BackupBox(Hive.box<String>(name)),
        HiveBoxNames.learningPlans => _BackupBox(
          Hive.box<PersonalLearningPlan>(name),
        ),
        HiveBoxNames.learningPreferences => _BackupBox(
          Hive.box<LearningPreference>(name),
        ),
        HiveBoxNames.lessonFeedback => _BackupBox(
          Hive.box<LessonFeedbackModel>(name),
        ),
        HiveBoxNames.lessonRecaps => _BackupBox(
          Hive.box<LessonRecapModel>(name),
        ),
        HiveBoxNames.lessons => _BackupBox(Hive.box<Lesson>(name)),
        HiveBoxNames.masteryStates => _BackupBox(Hive.box<MasteryState>(name)),
        HiveBoxNames.pendingActions => _BackupBox(
          Hive.box<PendingActionModel>(name),
        ),
        HiveBoxNames.planAdherence => _BackupBox(
          Hive.box<PlanAdherenceModel>(name),
        ),
        HiveBoxNames.planAdvisorSuggestions => _BackupBox(
          Hive.box<PlanAdvisorSuggestionModel>(name),
        ),
        HiveBoxNames.questionEvaluations => _BackupBox(
          Hive.box<QuestionEvaluation>(name),
        ),
        HiveBoxNames.questionMasteryStates => _BackupBox(
          Hive.box<QuestionMasteryState>(name),
        ),
        HiveBoxNames.questions => _BackupBox(Hive.box<Question>(name)),
        HiveBoxNames.roadmaps => _BackupBox(Hive.box<RoadmapModel>(name)),
        HiveBoxNames.llmResponseCache => _BackupBox(Hive.box<Map>(name)),
        HiveBoxNames.sessions => _BackupBox(Hive.box<String>(name)),
        HiveBoxNames.sessionsTyped => _BackupBox(Hive.box<Session>(name)),
        HiveBoxNames.sources => _BackupBox(Hive.box<Source>(name)),
        HiveBoxNames.studentAvailability => _BackupBox(
          Hive.box<StudentAvailabilityModel>(name),
        ),
        HiveBoxNames.subjects => _BackupBox(Hive.box<Subject>(name)),
        HiveBoxNames.topicDependencies => _BackupBox(
          Hive.box<TopicDependency>(name),
        ),
        HiveBoxNames.topics => _BackupBox(Hive.box<Topic>(name)),
        HiveBoxNames.tutorSessions => _BackupBox(Hive.box<TutorSession>(name)),
        HiveBoxNames.flashcards => _BackupBox(Hive.box<Flashcard>(name)),
        HiveBoxNames.studyGuides => _BackupBox(Hive.box<StudyGuide>(name)),
        HiveBoxNames.conceptMaps => _BackupBox(Hive.box<ConceptMap>(name)),
        _ => null,
      };
      if (typed != null) return typed;
      _logger.w('Could not open backup box $name', e);
      rethrow;
    }
  }

  Future<Result<String>> exportAllData({
    required Map<String, List<Map<String, dynamic>>> boxData,
    String? filename,
    String? outputDir,
    bool compress = true,
    String? encryptionPassword,
  }) async {
    if (kIsWeb) {
      return Result.failure('Backup/restore is not supported on web');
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
      final backup = {
        'version': encrypted ? 3 : (compress ? 2 : 1),
        'exportedAt': DateTime.now().toIso8601String(),
        'boxes': boxData,
      };

      final json = const JsonEncoder.withIndent('  ').convert(backup);
      final dir = outputDir == 'persistent'
          ? await getApplicationDocumentsDirectory()
          : await getTemporaryDirectory();
      final ext = compress ? '.skbak' : '.json';
      final file = File(
        path.join(dir.path, '${filename ?? 'studyking_backup'}$ext'),
      );

      // The completed file replaces the previous backup only after the new
      // payload has been encoded and written.
      final stagingDir = await dir.createTemp('.studyking-backup-');
      final stagingFile = File(path.join(stagingDir.path, 'backup'));
      try {
        if (compress) {
          var data = Uint8List.fromList(
            GZipEncoder().encode(utf8.encode(json))!,
          );
          if (encrypted) {
            data = await compute(_encryptData, (data, password));
          }
          await stagingFile.writeAsBytes(data, flush: true);
        } else {
          await stagingFile.writeAsString(json, flush: true);
        }
        await stagingFile.rename(file.path);
      } finally {
        try {
          if (await stagingFile.exists()) await stagingFile.delete();
          await stagingDir.delete();
        } on FileSystemException catch (e) {
          _logger.w('Could not remove backup staging directory', e);
        }
      }
      return Result.success(file.path);
    } catch (e) {
      _logger.w('Failed to export backup', e);
      return Result.failure(e.toString());
    }
  }

  static encrypt.Key _deriveKey(String password, Uint8List salt) {
    final derivation = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(salt, 600000, 32));
    return encrypt.Key(
      derivation.process(Uint8List.fromList(utf8.encode(password))),
    );
  }

  static Uint8List _encryptData((Uint8List, String) input) {
    final (data, password) = input;
    final salt = encrypt.IV.fromSecureRandom(_saltLength).bytes;
    final nonce = encrypt.IV.fromSecureRandom(_nonceLength);
    final encrypter = encrypt.Encrypter(
      encrypt.AES(_deriveKey(password, salt), mode: encrypt.AESMode.gcm),
    );
    final encrypted = encrypter.encryptBytes(data, iv: nonce);
    final output = BytesBuilder(copy: false)
      ..add(_encryptedMagic)
      ..add(salt)
      ..add(nonce.bytes)
      ..add(encrypted.bytes);
    return output.takeBytes();
  }

  static bool _isEncryptedV3(Uint8List data) =>
      data.length >= _encryptedMagic.length &&
      Iterable<int>.generate(_encryptedMagic.length)
          .every((i) => data[i] == _encryptedMagic[i]);

  static Uint8List _decryptData((Uint8List, String) input) {
    final (data, password) = input;
    if (!_isEncryptedV3(data)) return _decryptLegacyData(data, password);
    final saltStart = _encryptedMagic.length;
    final nonceStart = saltStart + _saltLength;
    final ciphertextStart = nonceStart + _nonceLength;
    if (data.length < ciphertextStart + _tagLength) {
      throw const FormatException('Encrypted backup is incomplete');
    }
    final salt = data.sublist(saltStart, nonceStart);
    final nonce = encrypt.IV(data.sublist(nonceStart, ciphertextStart));
    final encrypter = encrypt.Encrypter(
      encrypt.AES(_deriveKey(password, salt), mode: encrypt.AESMode.gcm),
    );
    return Uint8List.fromList(
      encrypter.decryptBytes(
        encrypt.Encrypted(data.sublist(ciphertextStart)),
        iv: nonce,
      ),
    );
  }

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
      return Result.failure('Backup/restore is not supported on web');
    }
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        return Result.failure('Backup_not_found: $filePath');
      }

      late Map<String, dynamic> data;
      if (filePath.toLowerCase().endsWith('.skbak')) {
        var bytes = await file.readAsBytes();
        final isGzip =
            bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b;
        if (_isEncryptedV3(bytes) || !isGzip) {
          final password = encryptionPassword;
          if (password == null || password.isEmpty) {
            return Result.failure(passwordRequired);
          }
          try {
            bytes = await compute(_decryptData, (bytes, password));
          } catch (e, stackTrace) {
            _logger.w('Failed to decrypt backup data', e, stackTrace);
            return Result.failure(decryptionFailed);
          }
        }

        final decompressed = GZipDecoder().decodeBytes(bytes);
        final jsonStr = utf8.decode(decompressed);
        data = jsonDecode(jsonStr) as Map<String, dynamic>;
      } else {
        final json = await file.readAsString();
        data = jsonDecode(json) as Map<String, dynamic>;
      }

      if (!const [1, 2, 3].contains(data['version']) ||
          data['exportedAt'] is! String ||
          data['boxes'] is! Map<String, dynamic>) {
        return Result.failure('Invalid_backup_format');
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
      _logger.w('Failed to restore backup', e);
      return Result.failure(e.toString());
    }
  }

  static Object? _decodeBackupValue(Map<String, dynamic> record) {
    final value = record['_backupValue'];
    if (record['_backupValueType'] == 'DateTime' && value is String) {
      return DateTime.tryParse(value) ?? value;
    }
    return value;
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
    final record = Map<String, dynamic>.of(json)
      ..remove(backupRecordTypeKey);
    return MasteryImprovementMetric.fromJson(record);
  }

  static bool _isSettingsBoxPayload(Map<String, dynamic> record) =>
      _settingsBoxSentinels.any(record.containsKey);
}

class _BackupBox<T> {
  const _BackupBox(this.box);

  final Box<T> box;

  bool accepts(Object? value) => value is T;

  Future<void> putAll(Map<dynamic, dynamic> records) =>
      box.putAll(Map<dynamic, T>.from(records));
}

/// Minimal writable surface used while applying a restore.
///
/// Production code adapts Hive boxes ([_HiveRestoreTarget]); tests implement
/// this interface directly to inject a throwing box and verify rollback.
abstract interface class RestoreTarget {
  bool accepts(Object? value);
  bool containsKey(Object? key);
  Map<dynamic, dynamic> readAll();
  Future<void> writeAll(Map<dynamic, dynamic> records);
  Future<void> deleteKeys(Iterable<dynamic> keys);
}

class _HiveRestoreTarget implements RestoreTarget {
  const _HiveRestoreTarget(this._box);

  final _BackupBox<dynamic> _box;

  @override
  bool accepts(Object? value) => _box.accepts(value);

  @override
  bool containsKey(Object? key) => _box.box.containsKey(key);

  @override
  Map<dynamic, dynamic> readAll() =>
      Map<dynamic, dynamic>.from(_box.box.toMap());

  @override
  Future<void> writeAll(Map<dynamic, dynamic> records) =>
      _box.putAll(records);

  @override
  Future<void> deleteKeys(Iterable<dynamic> keys) =>
      _box.box.deleteAll(keys.toList());
}

class _RestoreWrite {
  const _RestoreWrite(this.target, this.records);

  final RestoreTarget target;
  final Map<dynamic, dynamic> records;
}
