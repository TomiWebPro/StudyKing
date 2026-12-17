import 'dart:async';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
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
    show Flashcard;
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
import '../utils/logger.dart';
import 'database_migration.dart';
import 'hive_box_names.dart';
import 'hive_type_ids.dart';

/// The Hive data key is missing, unreadable, or cannot decrypt the
/// existing boxes.
///
/// [message] is user-facing: the startup error screen shows it next to a
/// retry action, because a Keystore error is often transient (device still
/// locked, key temporarily invalidated) and retrying after the device is
/// unlocked can succeed. Encrypted boxes are never deleted in this state
/// (#1698).
class HiveKeyUnavailableException implements Exception {
  final String message;
  final Object? cause;

  const HiveKeyUnavailableException(this.message, [this.cause]);

  const HiveKeyUnavailableException.missingKey()
    : this(
        'Your encrypted study data cannot be opened because its storage '
        'key is missing from this device. Retry after unlocking the '
        'device. If the key was lost, restore the app data from a device '
        'backup.',
      );

  HiveKeyUnavailableException.unreadable(Object cause)
    : this(
        'Your encrypted study data cannot be opened because its storage '
        'key is unavailable. Retry after unlocking the device.',
        cause,
      );

  const HiveKeyUnavailableException.unwritable()
    : this(
        'The storage key for your study data could not be saved on this '
        'device. Retry after unlocking the device.',
      );

  @override
  String toString() => '$message${cause == null ? '' : ' ($cause)'}';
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
    visit<StudyGuide>(HiveBoxNames.studyGuides);
    visit<ConceptMap>(HiveBoxNames.conceptMaps);
    visit<LearningPreference>(HiveBoxNames.learningPreferences);
    visit<Map>(HiveBoxNames.llmResponseCache);
    visit<LessonFeedbackModel>(HiveBoxNames.lessonFeedback);
    visit<LessonRecapModel>(HiveBoxNames.lessonRecaps);
    visit<dynamic>(HiveBoxNames.idleTasks);
    visit<dynamic>(HiveBoxNames.bulkIngestionJobs);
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
  static Future<Box<T>> _open<T>(String name, HiveCipher? encryptionCipher) {
    final result = Completer<Box<T>>();
    final parent = Zone.current;
    Object? reported;
    void fail(Object error, StackTrace stack) {
      if (!result.isCompleted) {
        reported = error;
        result.completeError(error, stack);
      } else if (!identical(error, reported)) {
        parent.handleUncaughtError(error, stack);
      }
    }

    runZonedGuarded(() async {
      try {
        result.complete(
          await Hive.openBox<T>(
            name,
            encryptionCipher: encryptionCipher,
            crashRecovery: false,
          ),
        );
      } catch (error, stack) {
        fail(error, stack);
      }
    }, fail);
    return result.future;
  }

  static const _manifestName = 'sk_cipher_v1';
  static const _keyName = 'studyking_data_key_v1';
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
  static Future<String?> _readDataKey() async {
    try {
      final current = await dataKeyStorage.read(key: _keyName);
      if (current != null) return current;
    } catch (e) {
      _logger.w('Failed to read the Hive data key from secure storage', e);
      throw HiveKeyUnavailableException.unreadable(e);
    }
    try {
      final legacy = await _legacyDataKeyStorage.read(key: _keyName);
      if (legacy == null) return null;
      await dataKeyStorage.write(key: _keyName, value: legacy);
      final migrated = await dataKeyStorage.read(key: _keyName);
      if (migrated == legacy) {
        // Verified copy: drop the unprotected original so an API-key
        // storage reset can no longer take the data key with it.
        await _legacyDataKeyStorage.delete(key: _keyName);
      }
      return migrated ?? legacy;
    } catch (e) {
      _logger.w('Failed to migrate the Hive data key to isolated storage', e);
      throw HiveKeyUnavailableException.unreadable(e);
    }
  }

  static Future<({Box<int> manifest, List<int> key})> _unlock() async {
    var encoded = await _readDataKey();
    if (encoded == null) {
      if (await Hive.boxExists(_manifestName)) {
        throw const HiveKeyUnavailableException.missingKey();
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
    }
    final key = base64Decode(encoded);
    // Hive recovery can truncate undecodable frames on a key mismatch.
    try {
      final manifest = await _open<int>(_manifestName, HiveAesCipher(key));
      return (manifest: manifest, key: key);
    } catch (e) {
      _logger.w('Failed to open the encrypted Hive manifest', e);
      throw HiveKeyUnavailableException.unreadable(e);
    }
  }

  static Future<Box<T>> _openEncrypted<T>(String name) async {
    if (!Hive.isBoxOpen(_manifestName) && _opening.isEmpty) _unlocking = null;
    final vault = await (_unlocking ??= _unlock());
    final manifest = vault.manifest;
    final cipher = HiveAesCipher(vault.key);
    final staging = '${name}_sk_staging';
    var phase = manifest.get(name);
    if (phase == null) {
      if (await Hive.boxExists(name)) {
        // Only the pre-encryption upgrade reads plaintext. Never open a
        // failed encrypted box as plaintext, or allow recovery to truncate it.
        final old = await _open<T>(name, null);
        try {
          if (await Hive.boxExists(staging)) {
            await Hive.deleteBoxFromDisk(staging);
          }
          final copy = await _open<List>(staging, cipher);
          try {
            // Wrapping each value lets HiveObject instances be rehydrated
            // without attaching them to a second box.
            await copy.putAll({
              for (final e in old.toMap().entries)
                e.key: [
                  if (e.value case final SettingsBox settings)
                    {
                      ...settings.toJson(),
                      'apiKey': settings.apiKey,
                      'backupApiKey': settings.backupApiKey,
                    }
                  else
                    e.value,
                ],
            });
            await copy.flush();
          } finally {
            await copy.close();
          }
          await manifest.put(name, 1);
          await manifest.flush();
          phase = 1;
        } finally {
          await old.close();
        }
      } else {
        await manifest.put(name, 2);
        await manifest.flush();
      }
    }
    if (phase == 1) {
      if (!await Hive.boxExists(staging)) {
        throw StateError('Missing storage migration data');
      }
      final copy = await _open<List>(staging, cipher);
      try {
        final data = {
          for (final e in copy.toMap().entries) e.key: e.value.single as T,
        };
        await Hive.deleteBoxFromDisk(name);
        final target = await _open<T>(name, cipher);
        try {
          await target.putAll(data);
          await target.flush();
          await manifest.put(name, 2);
          await manifest.flush();
        } finally {
          await target.close();
        }
      } finally {
        await copy.close();
      }
    }
    if (await Hive.boxExists(staging)) await Hive.deleteBoxFromDisk(staging);
    return _open<T>(name, cipher);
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
    await Future.wait(opens.entries.map((entry) async {
      try {
        await entry.value();
      } catch (error, stack) {
        failed.add(entry.key);
        _logger.w('Failed to open box "${entry.key}"', error, stack);
      }
    }));
    var migrationFailed = false;
    try {
      await migrate(failed);
    } catch (error, stack) {
      migrationFailed = true;
      _logger.w('Database migration failed', error, stack);
    }
    if (failed.isNotEmpty || migrationFailed) {
      throw StateError(
        'Hive initialization incomplete: failed boxes '
        '[${failed.join(', ')}]'
        '${migrationFailed ? '; migrations failed' : ''}',
      );
    }
  }

  static Future<void> _initialize() async {
    registerAdapters();
    final opens = <String, Future<dynamic> Function()>{};
    visitBoxes(<T>(String name) {
      opens[name] = () => box<T>(name);
    });
    await openIsolatedlyAndMigrate(opens, migrate: (failed) async {
      bool healthy(String name) =>
          !failed.contains(name) && Hive.isBoxOpen(name);
      if (kIsWeb && healthy(HiveBoxNames.llmResponseCache)) {
        await Hive.box<Map>(HiveBoxNames.llmResponseCache).clear();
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
        final recaps = Hive.box<LessonRecapModel>(HiveBoxNames.lessonRecaps);
        final versions = Hive.box<int>(HiveBoxNames.dbVersion);
        if (versions.get('recaps45') != 1) {
          if (recaps.isNotEmpty) {
            await recaps.putAll(recaps.toMap());
            await recaps.compact();
          }
          await versions.put('recaps45', 1);
        }
      } else {
        _logger.w(
          'Skipping recaps45 rewrite; unavailable box(es): '
          '${[HiveBoxNames.lessonRecaps, HiveBoxNames.dbVersion].where((name) => !healthy(name)).join(', ')}',
        );
      }
      if (migrationError != null) {
        Error.throwWithStackTrace(migrationError, migrationStack!);
      }
    });
    _logger.i('Hive initialized successfully with migrations');
  }

  /// Repositories borrow shared handles. Close only after all users have
  /// stopped, e.g. on sign-out or during test teardown.
  static Future<void> closeAll() async {
    await _starting;
    await Future.wait(_opening.values.toList());
    await Hive.close();
    _unlocking = null;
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
