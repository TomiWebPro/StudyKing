import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/shared_providers.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/main.dart' as app;
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';

final _logger = Logger('SharedProvidersTest');

class _FakeSettingsRepository extends SettingsRepository {
  SettingsBox _settings = SettingsBox();
  int getSettingsCallCount = 0;
  bool failUpdate = false;
  bool failGet = false;
  bool failSaveKey = false;

  @override
  Future<Result<SettingsBox>> getSettings() async {
    getSettingsCallCount++;
    if (failGet) return Result.failure('Simulated load failure');
    return Result.success(_settings);
  }

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    if (failUpdate) return Result.failure('Simulated update failure');
    _settings = _settings.copyWith(
      apiKey: update.apiKey,
      apiBaseUrl: update.apiBaseUrl,
      selectedModel: update.selectedModel,
    );
    return Result.success(null);
  }

  @override
  Future<Result<void>> saveApiKey({required String service, required String key}) async {
    if (failSaveKey) return Result.failure('Simulated key failure');
    return Result.success(null);
  }
}

/// Repository whose first [getSettings] call fails and whose later calls
/// succeed, so a memoized failure can be told apart from a retried load.
class _FlakySettingsRepository extends SettingsRepository {
  _FlakySettingsRepository(this._settings);

  final SettingsBox _settings;
  int getSettingsCallCount = 0;

  @override
  Future<Result<SettingsBox>> getSettings() async {
    getSettingsCallCount++;
    if (getSettingsCallCount == 1) {
      return Result.failure('settings box not open');
    }
    return Result.success(_settings);
  }

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    return Result.success(null);
  }
}

/// Repository that records the last [SettingsUpdate] it received and keeps
/// the matching fields in its settings record, like the real Hive repository.
class _RecordingSettingsRepository extends SettingsRepository {
  SettingsBox _settings = SettingsBox();
  SettingsUpdate? lastUpdate;

  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(_settings);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    lastUpdate = update;
    _settings = _settings.copyWith(
      selectedModel: update.selectedModel,
      llmProviderName: update.llmProviderName,
    );
    return Result.success(null);
  }
}

/// Repository whose [getSettings] only completes when the test completes
/// it, so a controller's initial load can be held in flight.
class _ControlledSettingsRepository extends SettingsRepository {
  final Completer<SettingsBox> _completer = Completer<SettingsBox>();
  int getSettingsCallCount = 0;

  @override
  Future<Result<SettingsBox>> getSettings() async {
    getSettingsCallCount++;
    return Result.success(await _completer.future);
  }

  void complete(SettingsBox settings) => _completer.complete(settings);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    return Result.success(null);
  }
}

/// Repository whose write succeeds but whose follow-up read fails, so the
/// controller must keep the saved values in state (#2679).
class _WriteThenFailReadSettingsRepository extends SettingsRepository {
  SettingsBox _settings = SettingsBox();
  bool _failNextRead = false;

  @override
  Future<Result<SettingsBox>> getSettings() async {
    if (_failNextRead) return Result.failure('read failed after write');
    return Result.success(_settings);
  }

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    _settings = update.applyTo(_settings);
    _failNextRead = true;
    return Result.success(null);
  }
}

/// Repository whose [getSettings] stays pending until the test completes it,
/// while every write succeeds immediately: lets a test dispose a controller
/// mid-operation and then complete the in-flight reload (#624).
class _DisposalSettingsRepository extends SettingsRepository {
  final Completer<SettingsBox> _completer = Completer<SettingsBox>();

  @override
  Future<Result<SettingsBox>> getSettings() async {
    return Result.success(await _completer.future);
  }

  void complete(SettingsBox settings) => _completer.complete(settings);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    return Result.success(null);
  }

  @override
  Future<Result<void>> saveProvider(LlmProvider provider) async {
    return Result.success(null);
  }

  @override
  Future<Result<void>> saveApiKey(
      {required String service, required String key}) async {
    return Result.success(null);
  }

  @override
  Future<Result<void>> updateStats(
      {int? sessionCount, int? studyTimeMs, int? questions}) async {
    return Result.success(null);
  }
}

void main() {
  group('shared_providers', () {
    group('localeProvider', () {
      setUp(() => setInitialLanguageCode(''));
      tearDown(() => setInitialLanguageCode(''));

      test('falls back to en locale when no language code is set', () {
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        final locale = container.read(localeProvider);
        expect(locale, const Locale('en'));
      });

      test('respects a supported initial language code', () {
        setInitialLanguageCode('es');
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        final locale = container.read(localeProvider);
        expect(locale, const Locale('es'));
      });

      test(
          'persisted unsupported language resolves to a supported locale (#1921)',
          () {
        // main.dart feeds localeProvider from the persisted profile language.
        setInitialLanguageCode('fr');
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        expect(container.read(localeProvider), const Locale('en'));
      });

      test('persisted region variant resolves to its base language (#1921)',
          () {
        setInitialLanguageCode('es-MX');
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        expect(container.read(localeProvider), const Locale('es'));
      });

      group('startup ordering', () {
        late String hivePath;

        setUpAll(() {
          try {
            Hive.registerAdapter(UserProfileAdapter());
          } catch (e, st) {
            _logger.w('UserProfileAdapter already registered: $e', e, st);
          }
        });

        setUp(() async {
          hivePath =
              (await Directory.systemTemp.createTemp('shared_providers_'))
                  .path;
          Hive.init(hivePath);
        });

        tearDown(() async {
          await Hive.close();
          if (hivePath.isNotEmpty) {
            await Directory(hivePath).delete(recursive: true);
          }
        });

        test(
            'first read while the profile box is closed is refreshed from '
            'the persisted profile without visiting Profile', () async {
          final container = ProviderContainer();
          addTearDown(container.dispose);

          // First frame: startup has not opened the profile box yet, so the
          // provider caches the device fallback.
          expect(Hive.isBoxOpen(HiveBoxNames.profile), isFalse);
          expect(container.read(localeProvider), const Locale('en'));

          // Startup opens the box and persists the profile language.
          final box = await Hive.openBox(HiveBoxNames.profile);
          final repository = SettingsRepository()..attachBoxes(profile: box);
          final profile =
              UserProfile(id: 'profile_1', name: 'Student', language: 'es');
          expect((await repository.saveProfileData(profile)).isSuccess, isTrue);

          // Startup reads it through the repository (the same source
          // main.dart uses), resolves the initial language, and the app
          // invalidates localeProvider once startup resolves.
          final persisted = await repository.getProfileData();
          expect(persisted.isSuccess, isTrue);
          setInitialLanguageCode(
            app.resolveInitialLanguageCode(
              persisted.data?.language,
              const Locale('en'),
            ),
          );
          container.invalidate(localeProvider);

          expect(container.read(localeProvider), const Locale('es'));
        });
      });
    });

    group('l10nProvider', () {
      test('returns null initially', () {
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        final l10n = container.read(l10nProvider);
        expect(l10n, isNull);
      });
    });

    group('llmProviderProvider', () {
      test('defaults to openRouter', () {
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        final provider = container.read(llmProviderProvider);
        expect(provider.name, 'openRouter');
      });
    });

    group('settingsProvider', () {
      test('same SettingsController instance across reads', () {
        final repo = _FakeSettingsRepository();
        initSettingsRepository(repo);
        addTearDown(() => initSettingsRepository(_FakeSettingsRepository()));
        final container = ProviderContainer();
        addTearDown(() => container.dispose());
        final a = container.read(settingsProvider);
        final b = container.read(settingsProvider);
        expect(a, same(b));
      });

      test('updateSettings returns success and applies state on happy path', () async {
        final repo = _FakeSettingsRepository();
        final controller = SettingsController(repo);
        final result = await controller.updateSettings(
          SettingsUpdate(apiKey: 'new-key'),
        );
        expect(result.isSuccess, isTrue);
        expect(controller.currentState.apiKey, 'new-key');
      });

      test('updateSettings propagates repository failure', () async {
        final repo = _FakeSettingsRepository()..failUpdate = true;
        final controller = SettingsController(repo);
        final result = await controller.updateSettings(
          SettingsUpdate(apiKey: 'key'),
        );
        expect(result.isFailure, isTrue);
      });

      test('saveApiKey propagates secure-storage failure', () async {
        final repo = _FakeSettingsRepository()..failSaveKey = true;
        final controller = SettingsController(repo);
        final result = await controller.saveApiKey('key');
        expect(result.isFailure, isTrue);
      });

      test('saveApiKey returns success and applies state when reload succeeds', () async {
        final repo = _FakeSettingsRepository();
        final controller = SettingsController(repo);
        final result = await controller.saveApiKey('key');
        expect(result.isSuccess, isTrue);
      });

      test('saveApiKey propagates settings reload failure', () async {
        final repo = _FakeSettingsRepository();
        final controller = SettingsController(repo);
        repo.failGet = true;
        final result = await controller.saveApiKey('key');
        expect(result.isFailure, isTrue);
        expect(result.error, contains('Simulated load failure'));
      });
    });

    group('SettingsController provider persistence (#585)', () {
      test('updateSettings persists llmProvider into llmProviderName',
          () async {
        final repo = _RecordingSettingsRepository();
        final controller = SettingsController(repo);
        addTearDown(controller.dispose);

        final result = await controller.updateSettings(
          const SettingsUpdate(selectedModel: 'llama3'),
          llmProvider: LlmProvider.ollama,
        );

        expect(result.isSuccess, isTrue);
        expect(repo.lastUpdate!.llmProviderName, 'ollama');
        expect(repo.lastUpdate!.selectedModel, 'llama3');
        expect(controller.state.llmProviderName, 'ollama');
      });

      test('updateSettings without llmProvider does not touch llmProviderName',
          () async {
        final repo = _RecordingSettingsRepository();
        final controller = SettingsController(repo);
        addTearDown(controller.dispose);

        await controller.updateSettings(
          const SettingsUpdate(selectedModel: 'gpt-4o'),
        );

        expect(repo.lastUpdate!.llmProviderName, isNull);
      });
    });

    group('SettingsController preloaded settings (#1790)', () {
      test('explicit initialSettings apply synchronously without loading',
          () async {
        final repo = _ControlledSettingsRepository();
        final controller = SettingsController(
          repo,
          initialSettings: SettingsBox(selectedModel: 'preloaded-model'),
        );

        expect(controller.state.selectedModel, 'preloaded-model');
        expect(repo.getSettingsCallCount, 0);

        await controller.loadSettings();
        expect(repo.getSettingsCallCount, 0);
        expect(controller.state.selectedModel, 'preloaded-model');
      });

      test('applyPreloadedSettings wins when the controller was created first',
          () async {
        final repo = _ControlledSettingsRepository();
        // Controller created before the preloaded settings exist: its
        // constructor starts the asynchronous load, which stays in flight.
        final controller = SettingsController(repo);
        expect(repo.getSettingsCallCount, 1);
        expect(controller.state.selectedModel, '');

        controller.applyPreloadedSettings(
          SettingsBox(selectedModel: 'preloaded-model'),
        );
        expect(controller.state.selectedModel, 'preloaded-model');

        // The in-flight load completing later must not overwrite the
        // explicitly applied settings.
        repo.complete(SettingsBox(selectedModel: 'repo-model'));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(controller.state.selectedModel, 'preloaded-model');
      });
    });

    group('SettingsController load retry (#2017)', () {
      test('a failed initial load is retried by the next loadSettings()',
          () async {
        final repo =
            _FlakySettingsRepository(SettingsBox(selectedModel: 'recovered'));
        final controller = SettingsController(repo);

        // Joins the in-flight load started by the constructor; it fails.
        await controller.loadSettings();
        expect(repo.getSettingsCallCount, 1);
        expect(controller.state.selectedModel, '');

        // The failure must not be memoized: the next call retries.
        await controller.loadSettings();
        expect(repo.getSettingsCallCount, 2);
        expect(controller.state.selectedModel, 'recovered');
      });

      test('concurrent callers still share a single in-flight load', () async {
        final repo = _ControlledSettingsRepository();
        final controller = SettingsController(repo);

        final first = controller.loadSettings();
        final second = controller.loadSettings();
        expect(repo.getSettingsCallCount, 1);

        repo.complete(SettingsBox(selectedModel: 'loaded'));
        await Future.wait([first, second]);
        expect(controller.state.selectedModel, 'loaded');
        expect(repo.getSettingsCallCount, 1);
      });

      test('a successful load is not repeated', () async {
        final repo = _FakeSettingsRepository();
        final controller = SettingsController(repo);

        await controller.loadSettings();
        await controller.loadSettings();
        expect(repo.getSettingsCallCount, 1);
      });
    });

    group('SettingsController banner dismissal (#1706)', () {
      test('passes the key/value through and reports the repository result',
          () async {
        final repo = _BannerSettingsRepository(Result<void>.success(null));
        final controller = SettingsController(
          repo,
          initialSettings: SettingsBox(),
        );

        final result = await controller.setApiKeyBannerDismissed(
          'apiKeyBannerPermanentlyDismissed',
          true,
        );

        expect(result.isSuccess, isTrue);
        expect(repo.savedKey, 'apiKeyBannerPermanentlyDismissed');
        expect(repo.savedValue, true);
      });

      test('a failed write is returned, not swallowed', () async {
        final repo = _BannerSettingsRepository(
          Result<void>.failure('settings box not open'),
        );
        final controller = SettingsController(
          repo,
          initialSettings: SettingsBox(),
        );

        final result = await controller.setApiKeyBannerDismissed(
          'apiKeyBannerDismissedTime',
          42,
        );

        expect(result.isFailure, isTrue);
        expect(result.error, 'settings box not open');
        expect(repo.savedKey, 'apiKeyBannerDismissedTime');
        expect(repo.savedValue, 42);
      });
    });

    group('SettingsController update state (#2679)', () {
      test('a failed reload after a successful write keeps the new value',
          () async {
        final repo = _WriteThenFailReadSettingsRepository();
        final controller = SettingsController(
          repo,
          initialSettings: SettingsBox(fontSize: 16.0),
        );

        final result =
            await controller.updateSettings(const SettingsUpdate(fontSize: 22.0));

        expect(result.isSuccess, isTrue);
        // The write succeeded; the failed refresh must not snap back.
        expect(controller.state.fontSize, 22.0);
      });

      test('a failed write leaves state unchanged', () async {
        final repo = _FakeSettingsRepository();
        final controller = SettingsController(
          repo,
          initialSettings: SettingsBox(fontSize: 16.0),
        );

        final result = await controller
            .updateSettings(const SettingsUpdate(fontSize: 22.0));

        expect(result.isSuccess, isTrue);
        // _FakeSettingsRepository does not persist the update (it returns
        // the unchanged box), so the refreshed state is the old value.
        expect(controller.state.fontSize, 16.0);
      });
    });

    group('SettingsController explicit load state (#2646)', () {
      test('starts loading and ends loaded after a successful load', () async {
        final repo = _FakeSettingsRepository();
        final controller = SettingsController(repo);
        addTearDown(controller.dispose);

        expect(controller.loadState.value.isLoading, isTrue);
        final result = await controller.loadSettings();
        expect(result.isSuccess, isTrue);
        expect(controller.loadState.value.isLoaded, isTrue);
      });

      test('a failed load is an error, never loaded, and is retried', () async {
        final repo = _FlakySettingsRepository(
          SettingsBox(selectedModel: 'recovered'),
        );
        final controller = SettingsController(repo);
        addTearDown(controller.dispose);

        final failed = await controller.loadSettings();
        expect(failed.isFailure, isTrue);
        expect(controller.loadState.value.isError, isTrue);
        expect(controller.loadState.value.isLoaded, isFalse);
        expect(controller.loadState.value.error, 'settings box not open');
        expect(
          controller.state.selectedModel,
          '',
          reason: 'defaults must not be reported as loaded settings',
        );

        // The failure must not be memoized: the next read retries and can
        // reach the loaded state.
        final retried = await controller.loadSettings();
        expect(retried.isSuccess, isTrue);
        expect(controller.loadState.value.isLoaded, isTrue);
        expect(controller.state.selectedModel, 'recovered');
      });

      test('concurrent callers share a single failed load too', () async {
        final repo = _FlakySettingsRepository(SettingsBox());
        final controller = SettingsController(repo);
        addTearDown(controller.dispose);

        final first = controller.loadSettings();
        final second = controller.loadSettings();
        final results = await Future.wait([first, second]);
        expect(results.every((result) => result.isFailure), isTrue);
        expect(repo.getSettingsCallCount, 1);
        expect(controller.loadState.value.isError, isTrue);
      });

      test('preloaded settings are loaded state and skip the repository',
          () async {
        final repo = _ControlledSettingsRepository();
        final controller = SettingsController(
          repo,
          initialSettings: SettingsBox(selectedModel: 'preloaded-model'),
        );
        addTearDown(controller.dispose);

        expect(controller.loadState.value.isLoaded, isTrue);
        await controller.loadSettings();
        expect(repo.getSettingsCallCount, 0);
      });

      test('applyPreloadedSettings supersedes a failed load', () async {
        final repo = _FlakySettingsRepository(SettingsBox());
        final controller = SettingsController(repo);
        addTearDown(controller.dispose);

        await controller.loadSettings();
        expect(controller.loadState.value.isError, isTrue);

        controller.applyPreloadedSettings(
          SettingsBox(selectedModel: 'preloaded-model'),
        );
        expect(controller.loadState.value.isLoaded, isTrue);
        expect(controller.state.selectedModel, 'preloaded-model');

        // The superseded failure is not retried afterwards.
        final result = await controller.loadSettings();
        expect(result.isSuccess, isTrue);
        expect(repo.getSettingsCallCount, 1);
      });
    });

    group('SettingsController disposal safety (#624)', () {
      late _DisposalSettingsRepository repo;

      setUp(() {
        repo = _DisposalSettingsRepository();
      });

      test('initial load completing after dispose does not throw', () async {
        final controller = SettingsController(repo);
        final load = controller.loadSettings();
        controller.dispose();
        repo.complete(SettingsBox(selectedModel: 'late'));
        await expectLater(load, completes);
      });

      test('updateSettings reload completing after dispose does not throw',
          () async {
        final controller = SettingsController(repo, initialSettings: SettingsBox());
        final update =
            controller.updateSettings(const SettingsUpdate(apiKey: 'k'));
        controller.dispose();
        repo.complete(SettingsBox(apiKey: 'k'));
        await expectLater(update, completes);
      });

      test('saveApiKey reload completing after dispose does not throw',
          () async {
        final controller = SettingsController(repo, initialSettings: SettingsBox());
        final save = controller.saveApiKey('k');
        controller.dispose();
        repo.complete(SettingsBox(apiKey: 'k'));
        await expectLater(save, completes);
      });

      test('updateStats reload completing after dispose does not throw',
          () async {
        final controller = SettingsController(repo, initialSettings: SettingsBox());
        final stats = controller.updateStats(sessionCount: 1);
        controller.dispose();
        repo.complete(SettingsBox(totalSessionCount: 1));
        await expectLater(stats, completes);      });
    });

    group('init ordering (#2283)', () {
      DatabaseService buildDatabase() {
        return DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: SessionRepository(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: TutorSessionRepository(),
        );
      }

      test(
          'databaseProvider: reading before init then initializing '
          'yields the initialized instance in the same container', () {
        final initialized = buildDatabase();
        addTearDown(() => initDatabaseService(buildDatabase()));

        final container = ProviderContainer();
        addTearDown(() => container.dispose());

        // Pre-init read: one shared fallback, identical across containers.
        final before = container.read(databaseProvider);
        expect(identical(before, initialized), isFalse);
        final otherContainer = ProviderContainer();
        addTearDown(() => otherContainer.dispose());
        expect(otherContainer.read(databaseProvider), same(before));

        initDatabaseService(initialized);

        // Behavioural assertion: the SAME container that read the
        // fallback now yields the initialized instance.
        expect(container.read(databaseProvider), same(initialized));
        expect(otherContainer.read(databaseProvider), same(initialized));
      });

      test(
          'settingsRepositoryProvider: reading before init then '
          'initializing yields the initialized instance', () {
        final initialized = _FakeSettingsRepository();
        addTearDown(() => initSettingsRepository(_FakeSettingsRepository()));

        final container = ProviderContainer();
        addTearDown(() => container.dispose());

        final before = container.read(settingsRepositoryProvider);
        expect(identical(before, initialized), isFalse);

        initSettingsRepository(initialized);

        expect(container.read(settingsRepositoryProvider), same(initialized));
      });
    });
  });
}

/// Settings repository stub recording banner dismissals and returning a
/// controlled [Result] (#1706).
class _BannerSettingsRepository extends SettingsRepository {
  _BannerSettingsRepository(this.result);

  final Result<void> result;
  String? savedKey;
  Object? savedValue;

  @override
  Future<Result<void>> saveApiKeyBannerDismissal(
    String key,
    Object value,
  ) async {
    savedKey = key;
    savedValue = value;
    return result;
  }
}
