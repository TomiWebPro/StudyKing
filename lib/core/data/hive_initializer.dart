import 'dart:async';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart'
    show UserProfile;
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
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

  static Future<({Box<int> manifest, List<int> key})> _unlock() async {
    const storage = FlutterSecureStorage();
    var encoded = await storage.read(key: _keyName);
    if (encoded == null) {
      if (await Hive.boxExists(_manifestName)) {
        throw StateError(
          'Storage key unavailable. Restore the original device key.',
        );
      }
      encoded = base64Encode(Hive.generateSecureKey());
      await storage.write(key: _keyName, value: encoded);
      if (await storage.read(key: _keyName) != encoded) {
        throw StateError('Failed to provision storage key');
      }
    }
    final key = base64Decode(encoded);
    // Hive recovery can truncate undecodable frames on a key mismatch.
    final manifest = await _open<int>(_manifestName, HiveAesCipher(key));
    return (manifest: manifest, key: key);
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

  static Future<void> _initialize() async {
    registerAdapters();
    final opens = <Future<Box<dynamic>>>[];
    visitBoxes(<T>(String name) => opens.add(box<T>(name)));
    await Future.wait(opens);
    if (kIsWeb) await Hive.box<Map>(HiveBoxNames.llmResponseCache).clear();
    await DatabaseMigration.runMigrations();
    final recaps = Hive.box<LessonRecapModel>(HiveBoxNames.lessonRecaps);
    final versions = Hive.box<int>(HiveBoxNames.dbVersion);
    if (versions.get('recaps45') != 1) {
      if (recaps.isNotEmpty) {
        await recaps.putAll(recaps.toMap());
        await recaps.compact();
      }
      await versions.put('recaps45', 1);
    }
    await _rewriteLegacyType5Frames(versions);
    _logger.i('Hive initialized successfully with migrations');
  }

  /// One-shot rewrite of frames written under the reused Hive typeId 5
  /// (legacy `ProfileData` in the profile box, old pending actions in
  /// the pending_actions box) and of profiles whose field 8 still holds
  /// the legacy accessibility String. The compat adapters decode all of
  /// these; re-putting fresh copies persists them under their current
  /// typeIds (10 and 46). Frames that still fail to decode are deleted
  /// instead of aborting startup. Failures leave the flag unset so the
  /// rewrite retries on the next launch.
  static Future<void> _rewriteLegacyType5Frames(Box<int> versions) async {
    if (versions.get('legacy_type5_v1') == 1) return;
    try {
      final profileBox = Hive.box<dynamic>(HiveBoxNames.profile);
      final profiles = <dynamic, UserProfile>{};
      final staleProfiles = <dynamic>[];
      for (final key in profileBox.keys.toList()) {
        try {
          final value = profileBox.get(key);
          if (value is UserProfile) profiles[key] = value.copyWith();
        } catch (e) {
          _logger.w(
            'Deleting undecodable legacy profile frame for key $key',
            e,
          );
          staleProfiles.add(key);
        }
      }
      if (staleProfiles.isNotEmpty) {
        await profileBox.deleteAll(staleProfiles);
      }
      if (profiles.isNotEmpty) await profileBox.putAll(profiles);
      if (profiles.isNotEmpty || staleProfiles.isNotEmpty) {
        await profileBox.compact();
      }

      final pendingBox = Hive.box<PendingActionModel>(
        HiveBoxNames.pendingActions,
      );
      final pending = <dynamic, PendingActionModel>{};
      final stalePending = <dynamic>[];
      for (final key in pendingBox.keys.toList()) {
        try {
          final value = pendingBox.get(key);
          if (value != null) pending[key] = value.copyWith();
        } catch (e) {
          _logger.w(
            'Deleting undecodable legacy pending-action frame for key $key',
            e,
          );
          stalePending.add(key);
        }
      }
      if (stalePending.isNotEmpty) await pendingBox.deleteAll(stalePending);
      if (pending.isNotEmpty) await pendingBox.putAll(pending);
      if (pending.isNotEmpty || stalePending.isNotEmpty) {
        await pendingBox.compact();
      }

      await versions.put('legacy_type5_v1', 1);
    } catch (e) {
      _logger.w(
        'Legacy type-5 frame rewrite failed; will retry on next launch',
        e,
      );
    }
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
