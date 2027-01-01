// ignore_for_file: discarded_futures, unawaited_futures

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/prep_budget_providers.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/services/prep_budget_repository.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/secure_api_key_provider.dart';
import 'package:studyking/core/providers/study_progress_provider.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdServiceProvider;
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/services/engagement_scheduler.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/settings/presentation/settings_screen.dart';
import 'package:studyking/features/settings/providers/settings_providers.dart';
import 'package:studyking/features/settings/services/auto_backup_settings.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'package:studyking/features/onboarding/services/onboarding_service.dart';
import 'package:studyking/features/onboarding/providers/onboarding_providers.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/questions/providers/question_providers.dart' show sourceRepositoryProvider;
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart' show subjectListProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/navigator_observer_helper.dart';

class FakeSettingsRepository implements SettingsRepository {
  /// Holds back the next settings writes until it completes.
  Completer<void>? writeGate;

  @override
  Result<({DateTime? date, String? path})> lastAutoBackup() {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) {
      return Result.failure('the settings box is closed');
    }
    final box = Hive.box(HiveBoxNames.settings);
    return Result.success((
      date: AutoBackupSettings.lastBackupDate(box),
      path: AutoBackupSettings.lastBackupPath(box),
    ));
  }

  SettingsBox settings = SettingsBox();
  final Map<String, dynamic> auxiliaryValues = {};
  bool failAuxiliaryWrite = false;
  bool failAuxiliaryRead = false;
  bool _shouldThrow = false;
  bool failUpdateSettings = false;

  /// Counts [getSettings] calls so tests can observe a provider invalidation
  /// (a new controller instance loads the settings again).
  int getSettingsCalls = 0;

  @override
  Future<Result<void>> saveApiKeyBannerDismissal(
    String key,
    Object value,
  ) async =>
      Result.success(null);

  /// When set, an update that touches the daily reminder time persists this
  /// time instead of the requested one, simulating a repository that
  /// normalizes or rejects the value (#1430).
  TimeOfDay? forcedDailyReminderTime;

  @override
  void attachBoxes({Box<dynamic>? settings, Box<dynamic>? profile}) {}

  void setThrowOnGetSettings(bool shouldThrow) {
    _shouldThrow = shouldThrow;
  }

  void setFailUpdateSettings(bool shouldFail) {
    failUpdateSettings = shouldFail;
  }

  @override
  Future<Result<SettingsBox>> getSettings() async {
    getSettingsCalls++;
    if (_shouldThrow) return Result.failure('Simulated error');
    return Result.success(settings);
  }

  @override
  Future<Result<LlmProvider>> getProvider() async {
    final provider = LlmProvider.tryParse(settings.llmProviderName);
    if (provider == null) {
      return Result.failure(
        'Unknown stored LLM provider: ${settings.llmProviderName}',
      );
    }
    return Result.success(provider);
  }

  @override
  Future<Result<void>> saveProvider(LlmProvider provider) async {
    settings = settings.copyWith(llmProviderName: provider.name);
    return Result.success(null);
  }

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    if (failUpdateSettings) return Result.failure('Simulated update failure');
    await writeGate?.future;
    settings = update.applyTo(settings);
    final forced = forcedDailyReminderTime;
    if (forced != null &&
        (update.dailyReminderHour != null || update.dailyReminderMinute != null)) {
      settings = settings.copyWith(
        dailyReminderHour: forced.hour,
        dailyReminderMinute: forced.minute,
      );
    }
    return Result.success(null);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);
  @override
  Future<Result<void>> updateStats({int? sessionCount, int? studyTimeMs, int? questions}) async => Result.success(null);
  @override
  Future<Result<void>> saveApiKey({required String service, required String key}) async => Result.success(null);
  @override
  Future<Result<String?>> getApiKey({required String service}) async => Result.success(settings.apiKey);
  @override
  Future<Result<void>> saveProfileData(UserProfile profile) async => Result.success(null);
  @override
  Future<Result<UserProfile?>> getProfileData() async => Result.success(null);
  @override
  Future<Result<UserProfile>> updateProfileLanguage(String language, {UserProfile? fallback}) async =>
      Result.success((fallback ?? UserProfile(id: 'default_profile', name: '')).copyWith(language: language));

  @override
  Future<Result<void>> migrateCredentials(Box<dynamic> box) async => Result.success(null);
  @override
  Future<Result<void>> clearSettings() async => Result.success(null);
  @override
  Future<Result<void>> clearProfile() async => Result.success(null);

  @override
  Result<T> readAuxiliaryValue<T>(String key, {required T defaultValue}) {
    if (failAuxiliaryRead) {
      return Result.failure('Simulated auxiliary read failure');
    }
    final stored = auxiliaryValues[key];
    return Result.success(stored is T ? stored : defaultValue);
  }

  @override
  Future<Result<void>> saveAuxiliaryValue(String key, dynamic value) async {
    if (failAuxiliaryWrite) return Result.failure('Simulated auxiliary write failure');
    auxiliaryValues[key] = value;
    return Result.success(null);
  }
}

/// Ready, Hive-free identity for import/restore tests that read the current
/// student id before applying a backup (#588).
class ReadyStudentIdService extends StudentIdService {
  ReadyStudentIdService([this.id = 'current-student']);

  final String id;
  @override
  Future<Result<void>> init() async => Result.success(null);
  @override
  Result<String> getStudentId() => Result.success(id);
  @override
  Future<Result<void>> setStudentId(String value) async => Result.success(null);
}

final fakeRepo = FakeSettingsRepository();

/// Records what the settings screen asks the shared notification service to
/// do, instead of touching the local-notifications plugin.
class FakeNotificationService extends NotificationService {
  final List<TimeOfDay> dailyReminderTimes = [];
  bool failInit = false;

  @override
  Future<Result<void>> cancelAll() async => Result.success(null);

  @override
  Future<Result<void>> init({Function(String?)? onNotificationTap}) async {
    if (failInit) return Result.failure('Simulated init failure');
    return Result.success(null);
  }

  @override
  Future<Result<void>> showDailyReminder({
    required int id,
    required String title,
    required String body,
    required TimeOfDay remindAt,
    String? payload,
    tz.Location? location,
  }) async {
    dailyReminderTimes.add(remindAt);
    return Result.success(null);
  }
}

class FakeLlmTaskManager extends LlmTaskManager {
  final List<LlmTask> _overrideTasks;
  final List<LlmTask> _overrideActiveTasks;
  final List<VoidCallback> _fakeListeners = [];

  FakeLlmTaskManager({List<LlmTask>? tasks, List<LlmTask>? activeTasks})
      : _overrideTasks = tasks ?? [],
        _overrideActiveTasks = activeTasks ?? [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  List<LlmTask> get tasks => _overrideTasks;

  @override
  List<LlmTask> get activeTasks => _overrideActiveTasks;

  int get listenerCount => _fakeListeners.length;

  @override
  void addListener(VoidCallback listener) => _fakeListeners.add(listener);

  @override
  void removeListener(VoidCallback listener) => _fakeListeners.remove(listener);

  /// Replaces the task lists and notifies listeners like a real lifecycle
  /// change would, so widget tests can assert reactive UI updates (#1559).
  void setTasks({List<LlmTask>? tasks, List<LlmTask>? activeTasks}) {
    if (tasks != null) {
      _overrideTasks
        ..clear()
        ..addAll(tasks);
    }
    if (activeTasks != null) {
      _overrideActiveTasks
        ..clear()
        ..addAll(activeTasks);
    }
    for (final listener in List<VoidCallback>.of(_fakeListeners)) {
      listener();
    }
  }
}

class FakeLlmUsageMeter extends LlmUsageMeter {
  final int _totalTokens;
  final double _totalCost;
  final Map<String, int> _perFeature;
  final Map<String, int> _perTaskTypeTokens;
  final Map<String, double> _perTaskTypeCost;

  FakeLlmUsageMeter({
    int totalTokens = 0,
    double totalCost = 0.0,
    Map<String, int> perFeature = const {},
    Map<String, int> perTaskTypeTokens = const {},
    Map<String, double> perTaskTypeCost = const {},
  })  : _totalTokens = totalTokens,
        _totalCost = totalCost,
        _perFeature = perFeature,
        _perTaskTypeTokens = perTaskTypeTokens,
        _perTaskTypeCost = perTaskTypeCost;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  List<LlmUsageRecord> getRecords({String? feature, int? limit, String? sessionId}) => [];

  @override
  int getTotalTokens() => _totalTokens;

  @override
  double getTotalCost() => _totalCost;

  @override
  Map<String, int> getTotalTokensPerFeature() => _perFeature;

  @override
  Map<String, int> getTotalTokensPerTaskType() => _perTaskTypeTokens;

  // Timeless fake: injected spend counts as inside any rolling window.
  @override
  Map<String, int> getTotalTokensPerTaskTypeSince(DateTime since) =>
      _perTaskTypeTokens;

  @override
  Map<String, double> getTotalCostPerTaskType() => _perTaskTypeCost;

  @override
  Map<String, double> getTotalCostPerTaskTypeSince(DateTime since) =>
      _perTaskTypeCost;
}

class FakeSourceRepository extends SourceRepository {
  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// Sources the next [getFailed] call reports as failed.
  List<Source> failed = [];

  /// When set, [getFailed] returns this instead of [failed] (#1433 tests).
  Result<List<Source>>? failedResultOverride;
  int getFailedCalls = 0;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Source>>> getFailed() async {
    getFailedCalls++;
    return failedResultOverride ?? Result.success(List<Source>.of(failed));
  }

  @override
  Stream<void> watchChanges() => _changes.stream;

  /// Simulates a source box mutation (an upload failing, a retry, a delete).
  void emitChange() => _changes.add(null);
}

class FakeSecureApiKeyService extends SecureApiKeyService {
  bool clearAllCalled = false;
  String? savedApiKey;
  String? savedBackupApiKey;
  bool failSaves = false;

  FakeSecureApiKeyService() : super();

  @override
  Future<Result<void>> clearAll() async {
    clearAllCalled = true;
    return Result.success(null);
  }

  @override
  Future<Result<void>> saveApiKey(String key) async {
    savedApiKey = key;
    return failSaves
        ? Result.failure('Simulated secure save failure')
        : Result.success(null);
  }
  @override
  Future<Result<String>> getApiKey() async => Result.success('');
  @override
  Future<Result<void>> saveBackupApiKey(String key) async {
    savedBackupApiKey = key;
    return failSaves
        ? Result.failure('Simulated secure backup save failure')
        : Result.success(null);
  }
  @override
  Future<Result<String>> getBackupApiKey() async => Result.success('');
}

class FakeDataBackupService extends DataBackupService {
  bool exportAllDataCalled = false;
  List<String> skippedBoxes = const [];
  bool clearStudyDataCalled = false;
  bool failClearStudyData = false;

  @override
  Future<Result<void>> clearStudyData() async {
    clearStudyDataCalled = true;
    if (failClearStudyData) return Result.failure('Simulated clear study data error');
    return Result.success(null);
  }

  /// Local generations returned by [listLocalBackupGenerations].
  List<LocalBackupFile> localBackups = const [];

  /// Paths passed to [restoreData], in call order.
  final List<String> restoredPaths = [];

  /// When set, [restoreData] returns it instead of reading the file.
  Result<Map<String, List<Map<String, dynamic>>>>? restoreResultOverride;

  @override
  Future<Result<List<LocalBackupFile>>> listLocalBackupGenerations({
    Directory? directory,
  }) async => Result.success(localBackups);

  @override
  Future<Result<Map<String, List<Map<String, dynamic>>>>> restoreData(
    String filePath, {
    String? encryptionPassword,
  }) async {
    restoredPaths.add(filePath);
    final override = restoreResultOverride;
    if (override != null) return override;
    return super.restoreData(filePath, encryptionPassword: encryptionPassword);
  }

  @override
  Result<BackupSnapshot> collectAllBoxData({bool excludeSensitive = false}) =>
      Result.success(
        BackupSnapshot(boxData: {}, skippedBoxes: skippedBoxes),
      );

  @override
  Future<Result<String>> exportAllData({
    required Map<String, List<Map<String, dynamic>>> boxData,
    String? filename,
    BackupDirectory outputDir = BackupDirectory.temporary,
    bool compress = true,
    String? encryptionPassword,
  }) async {
    exportAllDataCalled = true;
    return Result.success('/tmp/test_backup.skbak');
  }
}

class FakePrepBudgetRepository implements PrepBudgetRepository {
  PrepBudget current = PrepBudget.defaults;
  bool shouldFail = false;
  int saveCallCount = 0;
  PrepBudget? lastSaved;

  /// When set, [init] waits on it so a test can hold the initial load in
  /// flight and assert the UI disables its controls meanwhile.
  Completer<void>? initGate;

  @override
  Future<Result<void>> init() async {
    final gate = initGate;
    if (gate != null) await gate.future;
    if (shouldFail) return Result.failure('Simulated init failure');
    return Result.success(null);
  }

  @override
  Result<PrepBudget> load() {
    if (shouldFail) return Result.failure('Simulated load failure');
    return Result.success(current);
  }

  @override
  Future<Result<void>> save(PrepBudget budget) async {
    saveCallCount++;
    lastSaved = budget;
    if (shouldFail) return Result.failure('Simulated save failure');
    current = budget;
    return Result.success(null);
  }

  /// Convenience for tests: updates the quiet-hours window on [current]
  /// without going through the controller, so a test can set up a
  /// pre-existing quiet-hours configuration before pumping.
  void setQuietHours(int? start, int? end) {
    current = current.copyWith(quietHoursStart: start, quietHoursEnd: end);
  }

  /// Convenience for tests: toggles per-subject prep opt-in on [current]
  /// directly.
  void setSubjectPrepEnabled(String subjectId, bool enabled) {
    final updated = Set<String>.of(current.disabledSubjects);
    if (enabled) {
      updated.remove(subjectId);
    } else {
      updated.add(subjectId);
    }
    current = current.copyWith(disabledSubjects: updated);
  }
}

class _TestSettingsNotifier extends SettingsController {
  _TestSettingsNotifier(SettingsBox initial, SettingsRepository repo) : super(repo) {
    state = initial;
  }
}

class _ThrowingSettingsNotifier extends SettingsController {
  _ThrowingSettingsNotifier() : super(fakeRepo);

  @override
  RemoveListener addListener(void Function(SettingsBox) listener, {bool fireImmediately = true}) {
    return () {};
  }

  @override
  SettingsBox get state => throw Exception('Test settings error');
}

Widget buildSettingsScreen({
  SettingsBox? initialSettings,
  String apiKey = '',
  String selectedModel = '',
  LlmProvider provider = LlmProvider.openRouter,
  LlmTaskManager? taskManager,
  LlmUsageMeter? usageMeter,
  SecureApiKeyService? secureApiKeyService,
  DataBackupService? backupService,
  StudentIdService? studentIdService,
  bool useThrowingNotifier = false,
  TestNavigatorObserver? navigatorObserver,
  Locale locale = const Locale('en'),
  PrepBudget? initialPrepBudget,
  FakePrepBudgetRepository? prepBudgetRepository,
  List<Subject>? subjects,
  EngagementScheduler? engagementScheduler,
  bool openBackupImport = false,
  SourceRepository? sourceRepository,
  OnboardingService? onboardingService,
  NotificationService? notificationService,
  bool realNotificationService = false,
  Future<StudyTotals?> Function()? readStudyTotals,
}) {
  if (initialSettings != null) {
    fakeRepo.settings = initialSettings;
  }
  final effectiveTaskManager = taskManager ?? FakeLlmTaskManager();
  final effectiveUsageMeter = usageMeter ?? FakeLlmUsageMeter();
  final effectivePrepBudgetRepository = prepBudgetRepository ?? FakePrepBudgetRepository();
  if (initialPrepBudget != null) {
    effectivePrepBudgetRepository.current = initialPrepBudget;
  }
  final effectivePrepBudgetService = PrepBudgetService(
    meter: effectiveUsageMeter,
    budget: effectivePrepBudgetRepository.current,
  );
  return ProviderScope(
    overrides: [
      settingsRepositoryProvider.overrideWith((ref) => fakeRepo),
      studyTotalsProvider.overrideWith((ref) => readStudyTotals != null
          ? readStudyTotals()
          : (sessions: 0, questions: 0, time: Duration.zero)),
      if (useThrowingNotifier)
        settingsProvider.overrideWith((ref) => _ThrowingSettingsNotifier())
      else
        settingsProvider.overrideWith((ref) => _TestSettingsNotifier(fakeRepo.settings, fakeRepo)),
      apiKeyProvider.overrideWith((ref) => ApiCredential(apiKey)),
      selectedModelProvider.overrideWith((ref) => selectedModel),
      llmProviderProvider.overrideWith((ref) => provider),
      llmTaskManagerProvider.overrideWith((ref) => effectiveTaskManager),
      llmUsageMeterProvider.overrideWith((ref) => effectiveUsageMeter),
      prepBudgetRepositoryProvider.overrideWith((ref) => effectivePrepBudgetRepository),
      prepBudgetSettingsProvider.overrideWith((ref) =>
          PrepBudgetSettingsController(effectivePrepBudgetRepository)),
      prepBudgetServiceProvider.overrideWithValue(effectivePrepBudgetService),
      // Always override the subject list provider to avoid Hive I/O in tests.
      // When [subjects] is null, provide an empty list (same as no subjects).
      subjectListProvider.overrideWith((ref) async => subjects ?? []),
      if (secureApiKeyService != null)
        secureApiKeyServiceProvider.overrideWith((ref) => secureApiKeyService),
      if (backupService != null)
        dataBackupServiceProvider.overrideWith((ref) => backupService),
      if (studentIdService != null)
        studentIdServiceProvider.overrideWithValue(studentIdService),
      if (engagementScheduler != null)
        engagementSchedulerProvider.overrideWith((ref) => engagementScheduler),
      if (sourceRepository != null)
        sourceRepositoryProvider.overrideWith((ref) => sourceRepository),
      // The real service is opted into by tests that watch its platform channel.
      if (!realNotificationService)
        notificationServiceProvider.overrideWith(
            (ref) => notificationService ?? FakeNotificationService()),
      if (onboardingService != null)
        onboardingServiceProvider.overrideWithValue(onboardingService),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      onGenerateRoute: (settings) => MaterialPageRoute(
        builder: (_) => Scaffold(body: Text('Route: ${settings.name}')),
        settings: settings,
      ),
      home: SettingsScreen(openBackupImport: openBackupImport),
    ),
  );
}

Future<void> pumpWithSettings(WidgetTester tester, {
  SettingsBox? initialSettings,
  String apiKey = '',
  String selectedModel = '',
  LlmProvider provider = LlmProvider.openRouter,
  LlmTaskManager? taskManager,
  LlmUsageMeter? usageMeter,
  SecureApiKeyService? secureApiKeyService,
  DataBackupService? backupService,
  StudentIdService? studentIdService,
  bool useThrowingNotifier = false,
  TestNavigatorObserver? navigatorObserver,
  Locale locale = const Locale('en'),
  PrepBudget? initialPrepBudget,
  FakePrepBudgetRepository? prepBudgetRepository,
  List<Subject>? subjects,
  EngagementScheduler? engagementScheduler,
  bool openBackupImport = false,
  SourceRepository? sourceRepository,
  OnboardingService? onboardingService,
  NotificationService? notificationService,
  bool realNotificationService = false,
  Future<StudyTotals?> Function()? readStudyTotals,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(800, 3700);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(buildSettingsScreen(
    initialSettings: initialSettings,
    apiKey: apiKey,
    selectedModel: selectedModel,
    provider: provider,
    taskManager: taskManager,
    usageMeter: usageMeter,
    secureApiKeyService: secureApiKeyService,
    backupService: backupService,
    studentIdService: studentIdService,
    useThrowingNotifier: useThrowingNotifier,
    navigatorObserver: navigatorObserver,
    locale: locale,
    initialPrepBudget: initialPrepBudget,
    prepBudgetRepository: prepBudgetRepository,
    subjects: subjects,
    engagementScheduler: engagementScheduler,
    openBackupImport: openBackupImport,
    sourceRepository: sourceRepository,
    onboardingService: onboardingService,
    notificationService: notificationService,
    realNotificationService: realNotificationService,
    readStudyTotals: readStudyTotals,
  ));
  await tester.pumpAndSettle();
}

Future<void> scrollToWidget(WidgetTester tester, Finder target) async {
  await tester.dragUntilVisible(
    target,
    find.byType(Scrollable).first,
    const Offset(0, -300),
    // The default of 50 steps stops short of the end of this page at 2x text.
    maxIteration: 80,
  );
  await tester.pump();
}

class _FakeHttpHeaders implements HttpHeaders {
  final Map<String, List<String>> _values = {};
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) =>
      (_values.putIfAbsent(name, () => [])..add(value.toString()));
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      _values[name] = [value.toString()];
  @override
  void remove(String name, Object value) => _values[name]?.remove(value.toString());
  @override
  void removeAll(String name) => _values.remove(name);
  @override
  void clear() => _values.clear();
  @override
  void forEach(void Function(String name, List<String> values) action) =>
      _values.forEach(action);
  @override
  String? value(String name) => _values[name]?.first;
  @override
  List<String>? operator [](String name) => _values[name];
  @override
  DateTime? date;
  @override
  DateTime? expires;
  @override
  DateTime? ifModifiedSince;
  @override
  ContentType? contentType;
  @override
  int contentLength = -1;
  @override
  bool persistentConnection = true;
  @override
  void noFolding(String name) {}
  @override
  bool chunkedTransferEncoding = false;
  @override
  String? host;
  @override
  int? port;
}

class _FakeHttpClientRequest implements HttpClientRequest {
  _FakeHttpClientRequest(this._client, this.method, this.uri);
  final _FakeHttpClient _client;
  @override
  final String method;
  @override
  final Uri uri;
  @override
  final HttpHeaders headers = _FakeHttpHeaders();
  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  bool persistentConnection = true;
  @override
  int contentLength = -1;
  @override
  bool bufferOutput = true;
  @override
  Encoding encoding = utf8;
  @override
  List<Cookie> cookies = [];
  @override
  HttpConnectionInfo? connectionInfo;
  @override
  Future<HttpClientResponse> get done => close();
  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}
  @override
  void add(List<int> data) {}
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future<void> addStream(Stream<List<int>> stream) => stream.drain<void>();
  @override
  Future<HttpClientResponse> close() => _client._respond(this);
  @override
  Future<void> flush() async {}
  @override
  void write(Object? obj) {}
  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) {}
  @override
  void writeCharCode(int charCode) {}
  @override
  void writeln([Object? obj = '']) {}
}

class _FakeHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _FakeHttpClientResponse(this.statusCode, this._bodyBytes, this._headers);
  @override
  final int statusCode;
  final List<int> _bodyBytes;
  final HttpHeaders _headers;
  @override
  final String reasonPhrase = 'OK';
  @override
  final bool isRedirect = false;
  @override
  final bool persistentConnection = false;
  @override
  final HttpClientResponseCompressionState compressionState =
      HttpClientResponseCompressionState.notCompressed;
  @override
  final List<Cookie> cookies = const [];
  @override
  final HttpConnectionInfo? connectionInfo = null;
  @override
  final X509Certificate? certificate = null;
  @override
  int get contentLength => _bodyBytes.length;
  @override
  HttpHeaders get headers => _headers;
  @override
  List<RedirectInfo> get redirects => const [];
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final controller = StreamController<List<int>>();
    controller.add(_bodyBytes);
    controller.close();
    return controller.stream.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  Future<Socket> detachSocket({bool? writeHeaders = true}) =>
      throw UnimplementedError();
  @override
  Future<HttpClientResponse> redirect([
    String? method,
    Uri? url,
    bool? followLoops,
  ]) =>
      throw UnimplementedError();
}

class _FakeHttpClient implements HttpClient {
  _FakeHttpClient(
    this.statusCode,
    this.body, {
    this.hang = false,
    this.throwsError = false,
    this.responseProvider,
    this.gate,
  });
  final int statusCode;
  final String body;
  final bool hang;
  final bool throwsError;

  /// Optional per-request response override. Used by sequence fakes so a
  /// client created before the request (e.g. a lazily-watched service) does
  /// not consume an entry before any HTTP call is actually made.
  final MapEntry<int, String> Function()? responseProvider;

  /// When set, the response waits for it, so a test can hold a request in
  /// flight and assert the UI's loading state deterministically.
  final Completer<void>? gate;

  Future<HttpClientResponse> _respond(_FakeHttpClientRequest request) async {
    if (hang) return Completer<HttpClientResponse>().future;
    final gate = this.gate;
    if (gate != null) await gate.future;
    final provided = responseProvider?.call();
    final status = provided?.key ?? statusCode;
    final responseBody = provided?.value ?? body;
    return _FakeHttpClientResponse(
      status,
      utf8.encode(responseBody),
      _FakeHttpHeaders()..set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8'),
    );
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    if (throwsError) {
      throw const SocketException('Connection refused (fake)');
    }
    return Future.value(_FakeHttpClientRequest(this, method, url));
  }
  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);
  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('DELETE', url);
  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('HEAD', url);
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('PATCH', url);
  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      openUrl('GET', Uri(scheme: 'http', host: host, port: port, path: path));
  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      openUrl('POST', Uri(scheme: 'http', host: host, port: port, path: path));
  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      openUrl('PUT', Uri(scheme: 'http', host: host, port: port, path: path));
  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      openUrl('DELETE', Uri(scheme: 'http', host: host, port: port, path: path));
  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      openUrl('HEAD', Uri(scheme: 'http', host: host, port: port, path: path));
  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      openUrl('PATCH', Uri(scheme: 'http', host: host, port: port, path: path));
  @override
  Future<HttpClientRequest> open(
    String method,
    String host,
    int port,
    String path,
  ) =>
      openUrl(method, Uri(scheme: 'http', host: host, port: port, path: path));
  @override
  void close({bool force = false}) {}
  @override
  bool autoUncompress = true;
  @override
  String? userAgent;
  @override
  Duration idleTimeout = Duration.zero;
  @override
  int? maxConnectionsPerHost;
  @override
  String Function(Uri url)? findProxy = (Uri url) => 'DIRECT';
  @override
  void Function(String line)? keyLog;
  @override
  Future<bool> Function(Uri url, String scheme, String realm)? authenticate;
  @override
  Future<bool> Function(String host, int port, String scheme, String? realm)?
      authenticateProxy;
  @override
  void addCredentials(
    Uri url,
    String realm,
    HttpClientCredentials credentials,
  ) {}
  @override
  void addProxyCredentials(
    String host,
    int port,
    String realm,
    HttpClientCredentials credentials,
  ) {}
  @override
  bool Function(X509Certificate cert, String host, int port)?
      badCertificateCallback;
  @override
  Future<ConnectionTask<Socket>> Function(
    Uri url,
    String? proxyHost,
    int? proxyPort,
  )? connectionFactory;
  @override
  Duration? connectionTimeout;
}

/// Installs [overrides] as the global HTTP override for the current test and
/// restores the previous one on teardown.
///
/// Restoring (instead of setting `HttpOverrides.global = null`) keeps
/// flutter_test's mock HTTP client active for later tests in the same file:
/// clearing it lets a following test reach the real network, and a hanging
/// request now leaves the model-catalog timeout timer pending at teardown.
void useHttpOverrides(HttpOverrides overrides) {
  final previous = HttpOverrides.current;
  HttpOverrides.global = overrides;
  addTearDown(() => HttpOverrides.global = previous);
}

class FakeSettingsHttpOverride extends HttpOverrides {
  final int responseStatusCode;
  final String responseBody;
  final bool throwsError;

  /// When set, the fake response waits for it before completing.
  final Completer<void>? gate;

  FakeSettingsHttpOverride({
    required this.responseStatusCode,
    required this.responseBody,
    this.throwsError = false,
    this.gate,
  });

  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeHttpClient(
        responseStatusCode,
        responseBody,
        throwsError: throwsError,
        gate: gate,
      );
}

class TimeoutSettingsHttpOverride extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _FakeHttpClient(200, '', hang: true);
}

/// Serves [responses] in order, one per created [HttpClient], repeating the
/// last response once exhausted. Useful for testing retry flows where the
/// first request fails and the next one must succeed.
class SequenceSettingsHttpOverride extends HttpOverrides {
  SequenceSettingsHttpOverride(this.responses);

  final List<MapEntry<int, String>> responses;
  int _next = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _FakeHttpClient(0, '', responseProvider: () {
      final index = _next < responses.length ? _next : responses.length - 1;
      final response = responses[index];
      _next++;
      return response;
    });
  }
}

/// Serves one scripted response per created [HttpClient], in order, so a
/// test can drive a failing request followed by a succeeding retry. The last
/// response is reused once the script is exhausted.
class SequencedSettingsHttpOverride extends HttpOverrides {
  SequencedSettingsHttpOverride(this._responses);

  final List<({int statusCode, String body, bool throwsError})> _responses;
  int _next = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    // Consume the script entry at request time, not creation time: a
    // client created before the request (e.g. a lazily-watched service)
    // must not eat the failing first entry. A throwsError entry surfaces
    // as a 500 response, which the listing service treats as a failure.
    return _FakeHttpClient(500, '', responseProvider: () {
      final index = _next < _responses.length ? _next : _responses.length - 1;
      _next++;
      final response = _responses[index];
      return MapEntry(
        response.throwsError ? 500 : response.statusCode,
        response.body,
      );
    });
  }
}
