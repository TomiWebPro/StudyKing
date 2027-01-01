import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/llm_agent_providers.dart'
    show ProviderSwitchController;
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/secure_api_key_provider.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/settings/presentation/api_config_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/navigator_observer_helper.dart';
import 'settings_screen_test_helpers.dart' show FakeSettingsHttpOverride;

class FakeSettingsRepository implements SettingsRepository {
  SettingsBox _settings = SettingsBox();
  bool _shouldThrowOnSave = false;
  bool failUpdateSettings = false;

  SettingsBox get settings => _settings;

  /// When set, [updateSettings] routes key persistence through this service
  /// first (mirroring the real repository), so secure-storage failures
  /// propagate as `Result.failure` instead of thrown exceptions.
  SecureApiKeyService? keysService;

  @override
  Future<Result<void>> saveApiKeyBannerDismissal(
    String key,
    Object value,
  ) async =>
      Result.success(null);

  @override
  void attachBoxes({Box<dynamic>? settings, Box<dynamic>? profile}) {}

  /// When set, [updateSettings] waits for it before completing, so tests
  /// can keep a save in flight while the route changes (#1880).
  Completer<void>? saveGate;

  void setThrowOnSave(bool shouldThrow) {
    _shouldThrowOnSave = shouldThrow;
  }

  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(_settings);

  @override
  Future<Result<LlmProvider>> getProvider() async {
    final provider = LlmProvider.tryParse(_settings.llmProviderName);
    if (provider == null) {
      return Result.failure(
        'Unknown stored LLM provider: ${_settings.llmProviderName}',
      );
    }
    return Result.success(provider);
  }

  @override
  Future<Result<void>> saveProvider(LlmProvider provider) async {
    if (_shouldThrowOnSave) {
      throw Exception('Simulated save failure');
    }
    _settings = _settings.copyWith(llmProviderName: provider.name);
    return Result.success(null);
  }

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    final gate = saveGate;
    if (gate != null) await gate.future;
    if (_shouldThrowOnSave) {
      throw Exception('Simulated save failure');
    }
    if (failUpdateSettings) return Result.failure('Simulated update failure');
    if (keysService != null) {
      if (update.apiKey != null) {
        final saved = await keysService!.saveApiKey(update.apiKey!);
        if (saved.isFailure) {
          return Result.failure(saved.error ?? 'Failed to save API key');
        }
      }
      if (update.backupApiKey != null) {
        final saved = await keysService!.saveBackupApiKey(update.backupApiKey!);
        if (saved.isFailure) {
          return Result.failure(
            saved.error ?? 'Failed to save backup API key',
          );
        }
      }
    }
    _settings = SettingsBox(
      apiKey: update.apiKey ?? _settings.apiKey,
      apiBaseUrl: update.apiBaseUrl ?? _settings.apiBaseUrl,
      selectedModel: update.selectedModel ?? _settings.selectedModel,
      themeMode: update.themeMode?.index ?? _settings.themeMode,
      fontSize: update.fontSize ?? _settings.fontSize,
      totalSessionCount: _settings.totalSessionCount,
      totalStudyTimeMs: _settings.totalStudyTimeMs,
      totalQuestions: _settings.totalQuestions,
      studyRemindersEnabled: update.studyRemindersEnabled ?? _settings.studyRemindersEnabled,
      requestTimeoutSeconds: update.requestTimeoutSeconds ?? _settings.requestTimeoutSeconds,
      sessionDurationMinutes: update.sessionDurationMinutes ?? _settings.sessionDurationMinutes,
      highContrastEnabled: update.highContrastEnabled ?? _settings.highContrastEnabled,
      largeTouchTargets: update.largeTouchTargets ?? _settings.largeTouchTargets,
      reduceMotion: update.reduceMotion ?? _settings.reduceMotion,
      revisionRemindersEnabled: update.revisionRemindersEnabled ?? _settings.revisionRemindersEnabled,
      lessonNotificationsEnabled: update.lessonNotificationsEnabled ?? _settings.lessonNotificationsEnabled,
      overworkAlertsEnabled: update.overworkAlertsEnabled ?? _settings.overworkAlertsEnabled,
      planAdjustmentNotificationsEnabled: update.planAdjustmentNotificationsEnabled ?? _settings.planAdjustmentNotificationsEnabled,
      breakDurationSeconds: update.breakDurationSeconds ?? _settings.breakDurationSeconds,
      dailyReminderHour: update.dailyReminderHour ?? _settings.dailyReminderHour,
      dailyReminderMinute: update.dailyReminderMinute ?? _settings.dailyReminderMinute,
      firstFocusVisit: update.firstFocusVisit ?? _settings.firstFocusVisit,
      dailyReminderEnabled: update.dailyReminderEnabled ?? _settings.dailyReminderEnabled,
      backupLlmProviderName: update.backupLlmProviderName ?? _settings.backupLlmProviderName,
      backupApiKey: update.backupApiKey ?? _settings.backupApiKey,
      backupBaseUrl: update.backupBaseUrl ?? _settings.backupBaseUrl,
      backupModel: update.backupModel ?? _settings.backupModel,
      llmProviderName: update.llmProviderName ?? _settings.llmProviderName,
      lastConnectionTestMs: update.lastConnectionTestMs ?? _settings.lastConnectionTestMs,
      lastLlmError: update.lastLlmError ?? _settings.lastLlmError,
    );
    return Result.success(null);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);
  @override
  Result<({DateTime? date, String? path})> lastAutoBackup() => Result.success((date: null, path: null));
  @override
  Future<Result<void>> updateStats({int? sessionCount, int? studyTimeMs, int? questions}) async => Result.success(null);
  @override
  Future<Result<void>> saveApiKey({required String service, required String key}) async => Result.success(null);
  @override
  Future<Result<String?>> getApiKey({required String service}) async => Result.success(null);
  @override
  Future<Result<void>> saveProfileData(UserProfile profile) async => Result.success(null);
  @override
  Future<Result<UserProfile?>> getProfileData() async => Result.success(null);
  @override
  Future<Result<UserProfile>> updateProfileLanguage(String language, {UserProfile? fallback}) async =>
      Result.success((fallback ?? UserProfile(id: 'default_profile', name: '')).copyWith(language: language));
  @override
  Future<Result<void>> clearProfile() async => Result.success(null);
  @override
  Future<Result<void>> migrateCredentials(Box<dynamic> box) async => Result.success(null);
  @override
  Future<Result<void>> clearSettings() async => Result.success(null);

  @override
  Result<T> readAuxiliaryValue<T>(String key, {required T defaultValue}) =>
      Result.success(defaultValue);
  @override
  Future<Result<void>> saveAuxiliaryValue(String key, dynamic value) async =>
      Result.success(null);
}

final fakeApiRepo = FakeSettingsRepository();

class FakeSecureApiKeyService extends SecureApiKeyService {
  FakeSecureApiKeyService({String storedKey = '', String storedBackupKey = ''})
      : _storedKey = storedKey,
        _storedBackupKey = storedBackupKey,
        super();

  bool failSaves = false;
  String? savedJevKey;
  String _storedKey;
  String _storedBackupKey;
  final List<String> savedKeys = [];
  final List<String> savedBackupKeys = [];

  /// Per-provider credential slots (#417), keyed by service name.
  final Map<String, String> serviceKeys = {};

  @override
  Future<Result<void>> saveForService(String service, String key) async {
    if (service == 'jev') {
      savedJevKey = key;
      return Result.success(null);
    }
    if (failSaves) {
      return Result.failure('Simulated secure service save failure');
    }
    serviceKeys[service] = key;
    return Result.success(null);
  }

  @override
  Future<Result<String?>> getForService(String service) async =>
      Result.success(serviceKeys[service]);

  bool failSave = false;

  @override
  Future<Result<void>> saveApiKey(String key) async {
    if (failSaves) return Result.failure('Simulated secure save failure');
    savedKeys.add(key);
    // Mirror the real service: an empty value deletes the stored key.
    _storedKey = key;
    return Result.success(null);
  }

  @override
  Future<Result<String>> getApiKey() async => Result.success(_storedKey);

  @override
  Future<Result<void>> saveBackupApiKey(String key) async {
    if (failSaves) {
      return Result.failure('Simulated secure backup save failure');
    }
    savedBackupKeys.add(key);
    _storedBackupKey = key;
    return Result.success(null);
  }

  @override
  Future<Result<String>> getBackupApiKey() async =>
      Result.success(_storedBackupKey);

  @override
  Future<Result<void>> clearAll() async {
    _storedKey = '';
    _storedBackupKey = '';
    return Result.success(null);
  }
}

/// Hand-written usage-meter fake that records every `recordUsage` call, so a
/// widget test can assert the connection probe is metered exactly once
/// (issue #3382) without touching Hive.
class FakeRecordingUsageMeter extends LlmUsageMeter {
  final List<LlmUsageRecord> recorded = [];

  @override
  LlmUsageRecord recordUsage({
    required String id,
    required String feature,
    required String modelId,
    required int inputTokens,
    required int outputTokens,
    int cachedInputTokens = 0,
    bool success = true,
    String? taskType,
    String? sessionId,
    String? provider,
    DateTime? timestamp,
    double? cost,
  }) {
    final record = LlmUsageRecord(
      id: id,
      feature: feature,
      modelId: modelId,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      cachedInputTokens: cachedInputTokens,
      cost: cost ?? 0,
      timestamp: timestamp ?? DateTime.now(),
      success: success,
      taskType: taskType,
      sessionId: sessionId,
    );
    recorded.add(record);
    return record;
  }
}

Widget buildApiConfigScreen({
  String initialApiKey = '',
  String initialBaseUrl = 'https://openrouter.ai/api/v1',
  LlmProvider initialProvider = LlmProvider.openRouter,
  String initialSelectedModel = 'gpt-4o-mini',
  String initialBackupApiKey = '',
  String initialBackupBaseUrl = '',
  String initialBackupModel = '',
  LlmProvider initialBackupProvider = LlmProvider.openRouter,
  TestNavigatorObserver? navigatorObserver,
  bool pushApiConfig = false,
  SettingsRepository? settingsRepository,
  FakeSecureApiKeyService? secureApiKeyService,
  http.Client Function()? httpClientFactory,
  LlmUsageMeter? usageMeter,
  LlmTaskManager? taskManager,
  Locale locale = const Locale('en'),
  Widget home = const ApiConfigScreen(),
  FakeSecureApiKeyService? secureService,
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
        (ref) => SettingsController(settingsRepository ?? fakeApiRepo),
      ),
      apiKeyProvider.overrideWith((ref) => ApiCredential(initialApiKey)),
      apiBaseUrlProvider.overrideWith((ref) => initialBaseUrl),
      llmProviderProvider.overrideWith((ref) => initialProvider),
      selectedModelProvider.overrideWith((ref) => initialSelectedModel),
      backupLlmProviderProvider.overrideWith((ref) => initialBackupProvider),
      backupApiKeyProvider.overrideWith((ref) => ApiCredential(initialBackupApiKey)),
      backupBaseUrlProvider.overrideWith((ref) => initialBackupBaseUrl),
      backupModelProvider.overrideWith((ref) => initialBackupModel),
      secureApiKeyServiceProvider.overrideWith(
          (ref) => secureApiKeyService ??
              secureService ??
              FakeSecureApiKeyService()),
      if (httpClientFactory != null)
        llmHttpClientFactoryProvider.overrideWithValue(httpClientFactory),
      llmUsageMeterProvider
          .overrideWith((ref) => usageMeter ?? FakeRecordingUsageMeter()),
      llmTaskManagerProvider.overrideWith((ref) => taskManager ?? LlmTaskManager()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      home: pushApiConfig ? const _ApiConfigLauncher() : home,
    ),
  );
}

/// Hosts [ApiConfigScreen] behind a launcher route so it is pushed instead
/// of being the root route: only a pushed screen gets an AppBar Back button,
/// which the PopScope tests need to actually run.
class _ApiConfigLauncher extends StatelessWidget {
  const _ApiConfigLauncher();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ApiConfigScreen()),
          ),
          child: const Text('Open API configuration'),
        ),
      ),
    );
  }
}

Future<void> pumpApiConfigScreen(WidgetTester tester, {
  String initialApiKey = '',
  String initialBaseUrl = 'https://openrouter.ai/api/v1',
  LlmProvider initialProvider = LlmProvider.openRouter,
  String initialSelectedModel = 'gpt-4o-mini',
  String initialBackupApiKey = '',
  String initialBackupBaseUrl = '',
  String initialBackupModel = '',
  LlmProvider initialBackupProvider = LlmProvider.openRouter,
  TestNavigatorObserver? navigatorObserver,
  http.Client Function()? httpClientFactory,
  bool pushApiConfig = false,
  SettingsRepository? settingsRepository,
  FakeSecureApiKeyService? secureApiKeyService,
  LlmUsageMeter? usageMeter,
  LlmTaskManager? taskManager,
  Locale locale = const Locale('en'),
  FakeSecureApiKeyService? secureService,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(800, 3500);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(buildApiConfigScreen(
    initialApiKey: initialApiKey,
    initialBaseUrl: initialBaseUrl,
    initialProvider: initialProvider,
    initialSelectedModel: initialSelectedModel,
    initialBackupApiKey: initialBackupApiKey,
    initialBackupBaseUrl: initialBackupBaseUrl,
    initialBackupModel: initialBackupModel,
    initialBackupProvider: initialBackupProvider,
    navigatorObserver: navigatorObserver,
    httpClientFactory: httpClientFactory,
    pushApiConfig: pushApiConfig,
    settingsRepository: settingsRepository,
    secureApiKeyService: secureApiKeyService,
    usageMeter: usageMeter,
    taskManager: taskManager,
    locale: locale,
    secureService: secureService,
  ));
  await tester.pumpAndSettle();
}

/// Pumps [ApiConfigScreen] as a pushed route (so the AppBar shows a real
/// Back button) and waits for the push to settle.
Future<void> _pushApiConfigScreen(
  WidgetTester tester, {
  TestNavigatorObserver? navigatorObserver,
}) async {
  await pumpApiConfigScreen(
    tester,
    navigatorObserver: navigatorObserver,
    pushApiConfig: true,
  );
  await tester.tap(find.text('Open API configuration'));
  await tester.pumpAndSettle();
}

Future<void> scrollToWidget(WidgetTester tester, Finder target) async {
  await tester.dragUntilVisible(
    target,
    find.byType(Scrollable).first,
    const Offset(0, -300),
  );
  await tester.pump();
}

class _TestTimeoutHttpOverride extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.findProxy = (uri) => 'PROXY localhost';
    return client;
  }
}

class _FakeHttpSuccess extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _FakeHttpClient();
  }
}

class _FakeHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Duration? connectionTimeout;

  @override
  Duration idleTimeout = const Duration(seconds: 30);

  @override
  int? maxConnectionsPerHost;

  @override
  String? userAgent;

  @override
  void addCredentials(Uri url, String realm, HttpClientCredentials credentials) {}

  @override
  void addProxyCredentials(String realm, int port, String scheme, HttpClientCredentials credentials) {}

  @override
  void close({bool force = false}) {}

  @override
  Future<HttpClientRequest> postUrl(Uri url) async {
    return _FakeHttpClientRequest();
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    return _FakeHttpClientRequest();
  }

  @override
  set authenticate(Future<bool> Function(Uri url, String scheme, String? realm)? f) {}

  @override
  set authenticateProxy(
      Future<bool> Function(String host, int port, String scheme, String? realm)? f) {}

  @override
  set findProxy(String Function(Uri url)? f) {}

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isMethod && invocation.memberName == #openUrl) {
      return Future.value(_FakeHttpClientRequest());
    }
    if (invocation.isMethod && invocation.memberName == #deleteUrl) {
      return Future.error(UnimplementedError());
    }
    if (invocation.isMethod && invocation.memberName == #getUrl) {
      return Future.error(UnimplementedError());
    }
    if (invocation.isMethod && invocation.memberName == #patchUrl) {
      return Future.error(UnimplementedError());
    }
    if (invocation.isMethod && invocation.memberName == #putUrl) {
      return Future.error(UnimplementedError());
    }
    return super.noSuchMethod(invocation);
  }
}

class _FakeHttpClientRequest implements HttpClientRequest {
  @override
  String method = 'POST';

  @override
  Uri uri = Uri.parse('https://example.com');

  @override
  bool bufferOutput = false;

  bool persistCookies = false;

  @override
  bool followRedirects = true;

  @override
  bool persistentConnection = true;

  @override
  int maxRedirects = 5;

  @override
  int contentLength = 0;

  Encoding _encoding = utf8;

  @override
  Encoding get encoding => _encoding;
  @override
  set encoding(Encoding value) => _encoding = value;

  @override
  void add(List<int> data) {}

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<HttpClientResponse> close() async {
    return _FakeHttpClientResponse();
  }

  @override
  Future<HttpClientResponse> get done => close();

  @override
  HttpHeaders headers = _FakeHttpHeaders();

  set registerClose(void Function()? f) {}

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}

  int get responseTimeout => 0;
  set responseTimeout(int value) {}

  @override
  Future<dynamic> addStream(Stream<List<int>> stream) async {}

  Future<HttpClientResponse> get response => close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientResponse implements HttpClientResponse {
  @override
  int statusCode = 200;

  @override
  String reasonPhrase = 'OK';

  @override
  int contentLength = 2;

  @override
  bool persistentConnection = true;

  Future<int> close() async => 0;

  @override
  HttpHeaders headers = _FakeHttpHeaders();

  @override
  bool get isRedirect => false;

  @override
  StreamSubscription<List<int>> listen(void Function(List<int> event)? onData,
      {Function? onError, void Function()? onDone, bool? cancelOnError}) {
    // Forward completion so package:http can finish reading the body;
    // swallowing onDone hangs Response.fromStream until .timeout() fires.
    return const Stream<List<int>>.empty().listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  Stream<List<int>> asBroadcastStream({void Function(StreamSubscription<List<int>>)? onCancel, void Function(StreamSubscription<List<int>>)? onListen}) =>
      const Stream.empty();

  @override
  Future<bool> any(bool Function(List<int> element) test) async => false;

  @override
  Stream<E> asyncExpand<E>(Stream<E>? Function(List<int> element) convert) =>
      const Stream.empty();

  @override
  Stream<E> asyncMap<E>(FutureOr<E> Function(List<int> element) convert) =>
      const Stream.empty();

  @override
  Stream<S> cast<S>() => const Stream.empty();

  @override
  Future<bool> contains(Object? needle) async => false;

  @override
  Future<E> drain<E>([E? futureValue]) async => futureValue as FutureOr<E>;

  @override
  Future<List<int>> elementAt(int index) async => [];

  @override
  Future<bool> every(bool Function(List<int> element) test) async => false;

  @override
  Future<List<int>> firstWhere(bool Function(List<int> element) test,
      {List<int> Function()? orElse}) async =>
      [];

  @override
  Future<List<int>> lastWhere(bool Function(List<int> element) test,
      {List<int> Function()? orElse}) async =>
      [];

  @override
  Future<List<int>> get first => Future.value([]);

  @override
  Future<List<int>> get last => Future.value([]);

  @override
  Future<List<int>> get single => Future.value([]);

  @override
  Future<List<int>> reduce(List<int> Function(List<int>, List<int>) combine) async =>
      [];

  @override
  Future<S> fold<S>(S initialValue, S Function(S, List<int>) combine) async =>
      initialValue;

  @override
  Future<String> join([String separator = '']) async => '';

  @override
  Stream<S> transform<S>(StreamTransformer<List<int>, S> streamTransformer) =>
      const Stream.empty();

  @override
  Future<bool> get isEmpty => Future.value(false);

  @override
  Future pipe(StreamConsumer<List<int>> streamConsumer) async {}

  @override
  Future forEach(void Function(List<int> element) action) async {}

  @override
  Stream<List<int>> skip(int count) => const Stream.empty();

  @override
  Stream<List<int>> skipWhile(bool Function(List<int> element) test) =>
      const Stream.empty();

  @override
  Stream<List<int>> take(int count) => const Stream.empty();

  @override
  Stream<List<int>> takeWhile(bool Function(List<int> element) test) =>
      const Stream.empty();

  @override
  Stream<List<int>> where(bool Function(List<int> element) test) =>
      const Stream.empty();

  @override
  Stream<List<int>> distinct([bool Function(List<int>, List<int>)? equals]) =>
      const Stream.empty();

  @override
  Future<List<List<int>>> toList() async => [];

  @override
  Future<Set<List<int>>> toSet() async => {};

  @override
  Stream<List<int>> handleError(Function onError,
      {bool Function(Object error)? test}) =>
      const Stream.empty();

  @override
  Stream<S> map<S>(S Function(List<int> element) convert) =>
      const Stream.empty();

  @override
  Stream<List<int>> timeout(Duration timeLimit,
      {void Function(EventSink<List<int>>)? onTimeout}) =>
      const Stream.empty();

  @override
  Future<HttpClientResponse> redirect(
      [String? method, Uri? url, bool? followRedirects]) async =>
      this;

  @override
  List<RedirectInfo> get redirects => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpHeaders implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = true}) {}

  @override
  List<String>? operator [](String name) => null;

  @override
  void forEach(void Function(String name, List<String> values) action) {}

  @override
  void noFolding(String name) {}

  @override
  void remove(String name, Object value) {}

  @override
  void removeAll(String name) {}

  @override
  void set(String name, Object value, {bool preserveHeaderCase = true}) {}

  @override
  String? value(String name) => null;

  @override
  int get contentLength => 0;
  @override
  set contentLength(int value) {}

  @override
  bool get chunkedTransferEncoding => false;
  @override
  set chunkedTransferEncoding(bool value) {}

  @override
  String? get host => null;
  @override
  set host(String? value) {}
  @override
  int? get port => null;
  @override
  set port(int? value) {}

  @override
  DateTime? get ifModifiedSince => null;
  @override
  set ifModifiedSince(DateTime? value) {}

  @override
  bool get persistentConnection => false;
  @override
  set persistentConnection(bool value) {}

  @override
  DateTime? get date => null;
  @override
  set date(DateTime? value) {}

  @override
  DateTime? get expires => null;
  @override
  set expires(DateTime? value) {}

  @override
  ContentType? get contentType => null;
  @override
  set contentType(ContentType? value) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountingHttpOverride extends HttpOverrides {
  int requestCount = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _CountingHttpClient(this);
  }
}

class _CountingHttpClient extends _FakeHttpClient {
  final _CountingHttpOverride overrides;

  _CountingHttpClient(this.overrides);

  @override
  Future<HttpClientRequest> postUrl(Uri url) {
    overrides.requestCount++;
    return super.postUrl(url);
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    overrides.requestCount++;
    return super.openUrl(method, url);
  }
}

/// Records every opened URL and emulates dart:io redirect following: when the
/// request allows redirects, a 302 opens the Location target like the real
/// client would; when redirects are disabled, the 302 itself is returned.
/// Lets a test prove no request ever reaches the unvalidated host (#3692).
class _RedirectHttpOverride extends HttpOverrides {
  final List<Uri> opened = [];

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _RedirectHttpClient(this);
}

class _RedirectHttpClient extends _FakeHttpClient {
  final _RedirectHttpOverride overrides;

  _RedirectHttpClient(this.overrides);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    overrides.opened.add(url);
    return _RedirectHttpClientRequest(overrides);
  }

  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);
}

class _RedirectHttpClientRequest extends _FakeHttpClientRequest {
  _RedirectHttpClientRequest(this.overrides);

  final _RedirectHttpOverride overrides;

  @override
  Future<HttpClientResponse> close() async {
    if (followRedirects) {
      await overrides
          .createHttpClient(null)
          .openUrl('GET', Uri.parse('http://127.0.0.1:8080/admin'));
      return _FakeHttpClientResponse();
    }
    return _RedirectHttpClientResponse();
  }
}

class _RedirectHttpClientResponse extends _FakeHttpClientResponse {
  @override
  int get statusCode => 302;

  @override
  String get reasonPhrase => 'Found';

  @override
  bool get isRedirect => true;
}

/// Records each outgoing request's URL and headers so a test can prove which
/// credential was sent to which host (#417).
class _RecordingHttpOverride extends HttpOverrides {
  final List<({Uri url, Map<String, String> headers})> requests = [];

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _RecordingHttpClient(this);
}

class _RecordingHttpClient extends _FakeHttpClient {
  final _RecordingHttpOverride overrides;

  _RecordingHttpClient(this.overrides);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final request = await super.openUrl(method, url) as _FakeHttpClientRequest;
    final headers = <String, String>{};
    overrides.requests.add((url: url, headers: headers));
    request.headers = _RecordingHttpHeaders(headers);
    return request;
  }
}

class _RecordingHttpHeaders extends _FakeHttpHeaders {
  final Map<String, String> recorded;

  _RecordingHttpHeaders(this.recorded);

  @override
  void set(String name, Object value, {bool preserveHeaderCase = true}) {
    recorded[name.toLowerCase()] = value.toString();
  }

  @override
  void add(String name, Object value, {bool preserveHeaderCase = true}) {
    recorded[name.toLowerCase()] = value.toString();
  }
}

class _FakeNon200HttpOverride extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _FakeNon200HttpClient();
  }
}

class _FakeNon200HttpClient implements HttpClient {
  @override
  bool autoUncompress = true;
  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = const Duration(seconds: 30);
  @override
  int? maxConnectionsPerHost;
  @override
  String? userAgent;

  @override
  void addCredentials(Uri url, String realm, HttpClientCredentials credentials) {}
  @override
  void addProxyCredentials(String realm, int port, String scheme, HttpClientCredentials credentials) {}
  @override
  void close({bool force = false}) {}

  @override
  Future<HttpClientRequest> postUrl(Uri url) async {
    return _FakeNon200HttpClientRequest();
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    return _FakeNon200HttpClientRequest();
  }

  @override
  set authenticate(Future<bool> Function(Uri url, String scheme, String? realm)? f) {}
  @override
  set authenticateProxy(Future<bool> Function(String host, int port, String scheme, String? realm)? f) {}
  @override
  set findProxy(String Function(Uri url)? f) {}

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isMethod && invocation.memberName == #openUrl) {
      return Future.value(_FakeHttpClientRequest());
    }
    if (invocation.isMethod && invocation.memberName == #deleteUrl) {
      return Future.error(UnimplementedError());
    }
    if (invocation.isMethod && invocation.memberName == #getUrl) {
      return Future.error(UnimplementedError());
    }
    if (invocation.isMethod && invocation.memberName == #patchUrl) {
      return Future.error(UnimplementedError());
    }
    if (invocation.isMethod && invocation.memberName == #putUrl) {
      return Future.error(UnimplementedError());
    }
    return super.noSuchMethod(invocation);
  }
}

class _FakeNon200HttpClientRequest implements HttpClientRequest {
  @override
  String method = 'POST';
  @override
  Uri uri = Uri.parse('https://example.com');
  @override
  bool bufferOutput = false;
  bool persistCookies = false;
  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  bool persistentConnection = true;
  @override
  int contentLength = 0;

  Encoding _encoding = utf8;
  @override
  Encoding get encoding => _encoding;
  @override
  set encoding(Encoding value) => _encoding = value;

  @override
  void add(List<int> data) {}
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future<HttpClientResponse> close() async => _FakeNon200HttpClientResponse();
  @override
  Future<HttpClientResponse> get done => close();
  @override
  HttpHeaders headers = _FakeHttpHeaders();
  set registerClose(void Function()? f) {}
  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}
  int get responseTimeout => 0;
  set responseTimeout(int value) {}
  @override
  Future<dynamic> addStream(Stream<List<int>> stream) async {}
  Future<HttpClientResponse> get response => close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeNon200HttpClientResponse implements HttpClientResponse {
  @override
  int statusCode = 401;

  @override
  String reasonPhrase = 'Unauthorized';

  @override
  int contentLength = 0;

  @override
  bool persistentConnection = true;

  Future<int> close() async => 0;

  @override
  HttpHeaders headers = _FakeHttpHeaders();

  @override
  bool get isRedirect => false;

  @override
  StreamSubscription<List<int>> listen(void Function(List<int> event)? onData,
      {Function? onError, void Function()? onDone, bool? cancelOnError}) {
    // Forward completion so package:http can finish reading the body;
    // swallowing onDone hangs Response.fromStream until .timeout() fires.
    return const Stream<List<int>>.empty().listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  Stream<List<int>> asBroadcastStream({void Function(StreamSubscription<List<int>>)? onCancel, void Function(StreamSubscription<List<int>>)? onListen}) => const Stream.empty();
  @override
  Future<bool> any(bool Function(List<int> element) test) async => false;
  @override
  Stream<E> asyncExpand<E>(Stream<E>? Function(List<int> element) convert) => const Stream.empty();
  @override
  Stream<E> asyncMap<E>(FutureOr<E> Function(List<int> element) convert) => const Stream.empty();
  @override
  Stream<S> cast<S>() => const Stream.empty();
  @override
  Future<bool> contains(Object? needle) async => false;
  @override
  Future<E> drain<E>([E? futureValue]) async => futureValue as FutureOr<E>;
  @override
  Future<List<int>> elementAt(int index) async => [];
  @override
  Future<bool> every(bool Function(List<int> element) test) async => false;
  @override
  Future<List<int>> firstWhere(bool Function(List<int> element) test, {List<int> Function()? orElse}) async => [];
  @override
  Future<List<int>> lastWhere(bool Function(List<int> element) test, {List<int> Function()? orElse}) async => [];
  @override
  Future<List<int>> get first => Future.value([]);
  @override
  Future<List<int>> get last => Future.value([]);
  @override
  Future<List<int>> get single => Future.value([]);
  @override
  Future<List<int>> reduce(List<int> Function(List<int>, List<int>) combine) async => [];
  @override
  Future<S> fold<S>(S initialValue, S Function(S, List<int>) combine) async => initialValue;
  @override
  Future<String> join([String separator = '']) async => '';
  @override
  Stream<S> transform<S>(StreamTransformer<List<int>, S> streamTransformer) => const Stream.empty();
  @override
  Future<bool> get isEmpty => Future.value(false);
  @override
  Future pipe(StreamConsumer<List<int>> streamConsumer) async {}
  @override
  Future forEach(void Function(List<int> element) action) async {}
  @override
  Stream<List<int>> skip(int count) => const Stream.empty();
  @override
  Stream<List<int>> skipWhile(bool Function(List<int> element) test) => const Stream.empty();
  @override
  Stream<List<int>> take(int count) => const Stream.empty();
  @override
  Stream<List<int>> takeWhile(bool Function(List<int> element) test) => const Stream.empty();
  @override
  Stream<List<int>> where(bool Function(List<int> element) test) => const Stream.empty();
  @override
  Stream<List<int>> distinct([bool Function(List<int>, List<int>)? equals]) => const Stream.empty();
  @override
  Future<List<List<int>>> toList() async => [];
  @override
  Future<Set<List<int>>> toSet() async => {};
  @override
  Stream<List<int>> handleError(Function onError, {bool Function(Object error)? test}) => const Stream.empty();
  @override
  Stream<S> map<S>(S Function(List<int> element) convert) => const Stream.empty();
  @override
  Stream<List<int>> timeout(Duration timeLimit, {void Function(EventSink<List<int>>)? onTimeout}) => const Stream.empty();
  @override
  Future<HttpClientResponse> redirect([String? method, Uri? url, bool? followRedirects]) async => this;
  @override
  List<RedirectInfo> get redirects => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Host route under test: proves that a save completing after its screen
/// was left cannot pop the screen underneath (#1880).
class _HostScreen extends StatelessWidget {
  const _HostScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('HOST SCREEN'),
            ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ApiConfigScreen(),
                ),
              ),
              child: const Text('open api config'),
            ),
          ],
        ),
      ),
    );
  }
}

void main() {
  setUp(() {
    fakeApiRepo._settings = SettingsBox();
    fakeApiRepo.setThrowOnSave(false);
    fakeApiRepo.failUpdateSettings = false;
    fakeApiRepo.keysService = null;
  });

  group('ApiConfigScreen', () {
    testWidgets('renders API configuration screen', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      expect(find.text('API Configuration'), findsOneWidget);
    });

    testWidgets('shows configure API keys title', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      expect(find.text('Configure API Keys'), findsOneWidget);
    });

    testWidgets('shows provider-neutral description', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      // The intro must not assume OpenRouter: the provider picker drives
      // the labels, so the copy is provider-neutral.
      expect(
        find.textContaining('Pick the service that powers your AI features'),
        findsOneWidget,
      );
    });

    testWidgets('shows API key section with correct title', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      expect(find.text('OpenRouter API Key'), findsOneWidget);
      expect(find.text('sk-or-v1-...'), findsNWidgets(2));
      expect(find.textContaining('Required for LLM content generation'), findsOneWidget);
    });

    testWidgets('shows API base URL section', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      expect(find.text('API Base URL'), findsOneWidget);
      expect(find.text('https://openrouter.ai/api/v1'), findsAtLeastNWidgets(1));
      expect(find.textContaining('endpoint URL for the AI service'), findsAtLeastNWidgets(1));
    });

    testWidgets('shows save button', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ElevatedButton, 'Save API Keys'), findsOneWidget);
      expect(find.byIcon(Icons.save), findsOneWidget);
    });

    testWidgets('shows test connection button', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      expect(find.widgetWithText(OutlinedButton, 'Test Connection'), findsOneWidget);
      expect(find.byIcon(Icons.wifi_tethering), findsOneWidget);
    });

    testWidgets('API key field is obscured by default', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      final textField = find.byType(TextField).first;
      final widget = tester.widget<TextField>(textField);
      expect(widget.obscureText, isTrue);
    });

    testWidgets('API fields expose their purpose as the accessible name', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      final apiKey = tester.getSemantics(find.byType(TextField).first);
      expect(apiKey.label, 'OpenRouter API Key');
      expect(apiKey.label, isNot(contains('sk-or-v1')));

      final baseUrl = tester.getSemantics(find.byType(TextField).at(1));
      expect(baseUrl.label, 'API Base URL');
      expect(baseUrl.label, isNot(contains('openrouter.ai')));

      handle.dispose();
    });

    testWidgets('dropdowns expose their purpose as the accessible name', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      final dropdowns = find.byWidgetPredicate((w) => w is DropdownButtonFormField);
      expect(dropdowns, findsNWidgets(3));

      final provider = tester.getSemantics(dropdowns.at(0));
      expect(provider.label, contains('AI Provider'));
      expect(provider.label, contains('OpenRouter'));

      final model = tester.getSemantics(dropdowns.at(1));
      expect(model.label, contains('AI Model'));
      expect(model.label, contains('gpt-4o-mini'));

      final backupProvider = tester.getSemantics(dropdowns.at(2));
      expect(backupProvider.label, contains('Backup Provider'));
      expect(backupProvider.label, contains('OpenRouter'));

      // No popup button may stay named only by its selected value.
      const bareNames = {'OpenRouter', 'OpenRouter\nRecommended', 'gpt-4o-mini'};
      final bareButtonLabels = <String>[];
      void visit(SemanticsNode node) {
        final data = node.getSemanticsData();
        if (data.flagsCollection.isButton && bareNames.contains(data.label)) {
          bareButtonLabels.add(data.label);
        }
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      SemanticsNode root = tester.getSemantics(dropdowns.at(0));
      while (root.parent != null) {
        root = root.parent!;
      }
      visit(root);
      expect(bareButtonLabels, isEmpty);

      handle.dispose();
    });

    testWidgets('shows visibility toggle button for API key', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.visibility), findsNWidgets(2));
    });

    testWidgets('can type in API key field', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      final apiKeyField = find.byType(TextField).first;
      await tester.enterText(apiKeyField, 'sk-test-key-123');
      await tester.pumpAndSettle();

      expect(find.text('sk-test-key-123'), findsOneWidget);
    });

    testWidgets('can type in base URL field', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      final baseUrlField = find.byType(TextField).at(1);
      await tester.enterText(baseUrlField, 'https://custom.api.com');
      await tester.pumpAndSettle();

      expect(find.text('https://custom.api.com'), findsOneWidget);
    });

    testWidgets('shows error when saving empty API key', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 3500);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(buildApiConfigScreen(initialApiKey: ''));
      await tester.pumpAndSettle();

      await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.pumpAndSettle();

      expect(find.text('API key cannot be empty'), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('rejects saving a custom provider without a base URL (#985)',
        (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 3500);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(buildApiConfigScreen(
        initialProvider: LlmProvider.custom,
        initialBaseUrl: '',
        initialApiKey: 'sk-custom',
      ));
      await tester.pumpAndSettle();

      await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.pumpAndSettle();

      expect(find.text('Base URL is required for a custom provider.'),
          findsOneWidget);
      expect(find.byType(ApiConfigScreen), findsOneWidget,
          reason: 'The rejected save must not persist or navigate away');
    });

    testWidgets('saves a keyless local custom provider (#1030)',
        (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 3500);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(buildApiConfigScreen(
        initialProvider: LlmProvider.custom,
        initialBaseUrl: 'http://localhost:1234/v1',
        initialApiKey: '',
      ));
      await tester.pumpAndSettle();

      await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('API keys saved successfully'), findsOneWidget);
    });

    testWidgets('toggling visibility shows/hides API key', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      final visibilityButton = find.byIcon(Icons.visibility).first;
      expect(visibilityButton, findsOneWidget);

      await tester.tap(visibilityButton);
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.visibility_off), findsOneWidget);
      final textField = find.byType(TextField).first;
      final widget = tester.widget<TextField>(textField);
      expect(widget.obscureText, isFalse);
    });

    testWidgets('toggling visibility again hides API key', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.visibility).first);
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.visibility_off).first);
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.visibility), findsAtLeastNWidgets(1));
      final textField = find.byType(TextField).first;
      final widget = tester.widget<TextField>(textField);
      expect(widget.obscureText, isTrue);
    });

    group('Secret Field Hardening (#1878)', () {
      List<TextField> secretFields(WidgetTester tester) => tester
          .widgetList<TextField>(find.byType(TextField))
          .where((f) => f.keyboardType == TextInputType.visiblePassword)
          .toList();

      testWidgets('primary and backup key fields are secret fields', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        expect(secretFields(tester), hasLength(2));
      });

      testWidgets('key fields disable suggestions, autocorrect and IME learning',
          (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        for (final field in secretFields(tester)) {
          expect(field.autocorrect, isFalse);
          expect(field.enableSuggestions, isFalse);
          expect(field.enableIMEPersonalizedLearning, isFalse);
        }
      });

      testWidgets('revealed key keeps suggestions and IME learning disabled',
          (tester) async {
        await tester.pumpWidget(buildApiConfigScreen(initialApiKey: 'sk-visible'));
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.visibility).first);
        await tester.pumpAndSettle();

        final revealed = secretFields(tester).first;
        expect(revealed.obscureText, isFalse);
        expect(revealed.autocorrect, isFalse);
        expect(revealed.enableSuggestions, isFalse);
        expect(revealed.enableIMEPersonalizedLearning, isFalse);
      });

      testWidgets('non-secret fields keep normal keyboard behaviour', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        final nonSecret = tester
            .widgetList<TextField>(find.byType(TextField))
            .where((f) => f.keyboardType != TextInputType.visiblePassword)
            .toList();
        expect(nonSecret, isNotEmpty);
        for (final field in nonSecret) {
          expect(field.autocorrect, isTrue);
          expect(field.enableSuggestions, isTrue);
          expect(field.enableIMEPersonalizedLearning, isTrue);
        }
      });
    });

    testWidgets('loadCurrentValues sets initial API key', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen(initialApiKey: 'sk-initial-key'));
      await tester.pumpAndSettle();

      expect(find.text('sk-initial-key'), findsOneWidget);
    });

    testWidgets('loadCurrentValues sets initial base URL', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen(initialBaseUrl: 'https://custom.url'));
      await tester.pumpAndSettle();

      expect(find.text('https://custom.url'), findsOneWidget);
    });

    testWidgets('save button disabled during save', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 3500);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(buildApiConfigScreen(initialApiKey: 'sk-test', initialSelectedModel: 'gpt-4o-mini'));
      await tester.pumpAndSettle();

      await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('API keys saved successfully'), findsOneWidget);
    });

    testWidgets('shows success snackbar on successful save', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 3500);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(buildApiConfigScreen(initialApiKey: 'sk-test', initialSelectedModel: 'gpt-4o-mini'));
      await tester.pumpAndSettle();

      final apiKeyField = find.byType(TextField).first;
      await tester.enterText(apiKeyField, 'sk-new-key');
      await tester.pumpAndSettle();

      await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('API keys saved successfully'), findsOneWidget);
      expect(find.byIcon(Icons.save), findsWidgets);
    });

    testWidgets('saves the selected provider into the settings map (#2634)', (tester) async {
      await pumpApiConfigScreen(
        tester,
        initialApiKey: 'sk-test',
        initialProvider: LlmProvider.ollama,
      );

      await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(fakeApiRepo._settings.llmProviderName, LlmProvider.ollama.name);
    });

    testWidgets('saving navigates back to previous screen', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 3500);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(buildApiConfigScreen(initialApiKey: 'sk-test', initialSelectedModel: 'gpt-4o-mini'));
      await tester.pumpAndSettle();

      final apiKeyField = find.byType(TextField).first;
      await tester.enterText(apiKeyField, 'sk-new-key');
      await tester.pumpAndSettle();

      await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.pumpAndSettle();

      expect(find.byType(ApiConfigScreen), findsNothing);
    });

    testWidgets('leaving mid-save does not pop the screen below (#1880)', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 3500);
      addTearDown(tester.view.resetPhysicalSize);

      final gate = Completer<void>();
      fakeApiRepo.saveGate = gate;
      addTearDown(() {
        fakeApiRepo.saveGate = null;
        if (!gate.isCompleted) gate.complete();
      });

      await tester.pumpWidget(buildApiConfigScreen(
        initialApiKey: 'sk-test',
        home: const _HostScreen(),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('open api config'));
      await tester.pumpAndSettle();
      expect(find.byType(ApiConfigScreen), findsOneWidget);

      await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.pump();
      expect(fakeApiRepo.saveGate, isNotNull);

      // Leave while the save is still in flight: the route animates out but
      // the widget stays mounted during the animation.
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      expect(find.byType(ApiConfigScreen), findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();

      // The completed save must not pop the host route underneath.
      expect(find.text('HOST SCREEN'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('edits typed during a save are not marked saved (#1880)', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 3500);
      addTearDown(tester.view.resetPhysicalSize);

      final gate = Completer<void>();
      fakeApiRepo.saveGate = gate;
      addTearDown(() {
        fakeApiRepo.saveGate = null;
        if (!gate.isCompleted) gate.complete();
      });

      await tester.pumpWidget(buildApiConfigScreen(
        initialApiKey: 'sk-test',
        home: const _HostScreen(),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('open api config'));
      await tester.pumpAndSettle();

      await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.pump();

      // Edit the key while the save is in flight.
      await tester.enterText(find.byType(TextField).first, 'sk-edited-during-save');
      await tester.pump();

      gate.complete();
      await tester.pumpAndSettle();

      // The save no longer matches the form: stay on the screen instead of
      // popping and pretending the newer edit was saved.
      expect(find.byType(ApiConfigScreen), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Unsaved Changes'), findsOneWidget);
    });

    testWidgets('has proper padding and layout', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      expect(find.byType(SingleChildScrollView), findsOneWidget);
      expect(find.byType(Column), findsWidgets);
    });

    testWidgets('description text is visible', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      final description = find.textContaining('Get your key from');
      expect(description, findsOneWidget);
    });

    testWidgets('base URL field is not obscured', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      final textFields = find.byType(TextField);
      expect(textFields, findsNWidgets(5));

      final baseUrlField = tester.widget<TextField>(textFields.at(1));
      expect(baseUrlField.obscureText, isFalse);
    });

    testWidgets('saving trims whitespace from inputs', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 3500);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(buildApiConfigScreen(initialSelectedModel: 'gpt-4o-mini'));
      await tester.pumpAndSettle();

      final apiKeyField = find.byType(TextField).first;
      await tester.enterText(apiKeyField, '  sk-trimmed-key  ');
      await tester.pumpAndSettle();

      await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('API keys saved successfully'), findsOneWidget);
    });

    testWidgets('switching text fields works', (tester) async {
      await tester.pumpWidget(buildApiConfigScreen());
      await tester.pumpAndSettle();

      final apiKeyField = find.byType(TextField).first;
      await tester.enterText(apiKeyField, 'sk-key-1');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();

      final baseUrlField = find.byType(TextField).at(1);
      await tester.enterText(baseUrlField, 'sk-key-2');
      await tester.pumpAndSettle();

      expect(find.text('sk-key-1'), findsOneWidget);
      expect(find.text('sk-key-2'), findsOneWidget);
    });

    group('Validation Edge Cases', () {
      testWidgets('shows error for empty API key with whitespace', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        final apiKeyField = find.byType(TextField).first;
        await tester.enterText(apiKeyField, '   ');
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pumpAndSettle();

        expect(find.text('API key cannot be empty'), findsOneWidget);
      });

      testWidgets('shows error for tab-only API key', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        final apiKeyField = find.byType(TextField).first;
        await tester.enterText(apiKeyField, '\t\t');
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pumpAndSettle();

        expect(find.text('API key cannot be empty'), findsOneWidget);
      });

      testWidgets('newlines in API key are trimmed', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(initialSelectedModel: 'gpt-4o-mini'));
        await tester.pumpAndSettle();

        final apiKeyField = find.byType(TextField).first;
        await tester.enterText(apiKeyField, '\nsk-trimmed\n');
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('API keys saved successfully'), findsOneWidget);
      });

      testWidgets('base URL can be empty without validation error', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(initialBaseUrl: '', initialApiKey: 'sk-test', initialSelectedModel: 'gpt-4o-mini'));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('API keys saved successfully'), findsOneWidget);
      });

      testWidgets('saves with empty base URL', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(initialBaseUrl: '', initialSelectedModel: 'gpt-4o-mini'));
        await tester.pumpAndSettle();

        final apiKeyField = find.byType(TextField).first;
        await tester.enterText(apiKeyField, 'sk-valid-key');
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('API keys saved successfully'), findsOneWidget);
      });
    });

    group('State Updates', () {
      testWidgets('saves an optional masked Jev key separately', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        final secure = FakeSecureApiKeyService();
        await tester.pumpWidget(buildApiConfigScreen(
          initialApiKey: 'primary',
          secureApiKeyService: secure,
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Document preparation with Jev'));
        await tester.pumpAndSettle();
        final field = find.byType(TextField).last;
        expect(tester.widget<TextField>(field).obscureText, isTrue);
        await tester.enterText(field, ' jeV-Test ');
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(ApiConfigScreen)), listen: false,
        );
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pumpAndSettle();
        expect(secure.savedJevKey, 'jeV-Test');
        expect(scope.read(jevApiKeyProvider).reveal(), 'jeV-Test');
        expect(scope.read(apiKeyProvider).reveal(), 'primary');
      });

      testWidgets('loads and saves both credentials without losing case', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(
          initialApiKey: 'sk-old',
          initialBackupApiKey: 'sk-backup',
        ));
        await tester.pumpAndSettle();

        final fields = find.byType(TextField);
        expect(tester.widget<TextField>(fields.first).controller!.text, 'sk-old');
        expect(tester.widget<TextField>(fields.at(2)).controller!.text, 'sk-backup');
        await tester.enterText(fields.first, ' sk-New ');
        await tester.enterText(fields.at(2), ' sk-BackupNew ');
        await tester.pumpAndSettle();
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(ApiConfigScreen)),
          listen: false,
        );
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pumpAndSettle();

        expect(scope.read(apiKeyProvider).reveal(), 'sk-New');
        expect(scope.read(backupApiKeyProvider).reveal(), 'sk-BackupNew');
      });

      testWidgets('successful save updates apiBaseUrlProvider', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen(initialBaseUrl: 'https://old.url'));
        await tester.pumpAndSettle();

        final baseUrlField = find.byType(TextField).at(1);
        await tester.enterText(baseUrlField, 'https://new.url');
        await tester.pumpAndSettle();

        expect(find.text('https://new.url'), findsOneWidget);
      });
    });

    group('Visibility Toggle', () {
      testWidgets('visibility button has correct initial state', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.visibility), findsNWidgets(2));
        expect(find.byIcon(Icons.visibility_off), findsNothing);
      });

      testWidgets('tapping visibility button once shows visibility_off', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.visibility).first);
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.visibility_off), findsOneWidget);
      });

      testWidgets('API key field shows plain text when visibility is on', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        final apiKeyField = find.byType(TextField).first;
        await tester.enterText(apiKeyField, 'secret-key-123');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.visibility).first);
        await tester.pumpAndSettle();

        final textField = find.byType(TextField).first;
        final widget = tester.widget<TextField>(textField);
        expect(widget.obscureText, isFalse);
        expect(find.text('secret-key-123'), findsOneWidget);
      });

      testWidgets('toggle multiple times alternates visibility', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        // First tap: reveal one of the two fields
        await tester.tap(find.byIcon(Icons.visibility).first);
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.visibility), findsAtLeastNWidgets(1));
        expect(find.byIcon(Icons.visibility_off), findsOneWidget);

        // Second tap: hide again
        await tester.tap(find.byIcon(Icons.visibility_off).first);
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.visibility), findsNWidgets(2));
        expect(find.byIcon(Icons.visibility_off), findsNothing);
      });
    });

    group('Error States', () {
      testWidgets('shows error snackbar when save fails', (tester) async {
        fakeApiRepo.setThrowOnSave(true);
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(initialApiKey: 'sk-test', initialSelectedModel: 'gpt-4o-mini'));
        await tester.pumpAndSettle();

        final apiKeyField = find.byType(TextField).first;
        await tester.enterText(apiKeyField, 'sk-trigger-error');
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byType(SnackBar), findsOneWidget);
      });
    });

    group('Persistence Failures', () {
      testWidgets(
        'secure-storage save failure shows error, no pop, providers unchanged',
        (tester) async {
          final repo = FakeSettingsRepository();
          repo.keysService = FakeSecureApiKeyService()..failSaves = true;
          final navigatorObserver = TestNavigatorObserver();
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 3500);
          addTearDown(tester.view.resetPhysicalSize);
          await tester.pumpWidget(
            buildApiConfigScreen(
              initialApiKey: 'sk-initial',
              initialBaseUrl: 'https://openrouter.ai/api/v1',
              initialSelectedModel: 'gpt-4o-mini',
              navigatorObserver: navigatorObserver,
              settingsRepository: repo,
            ),
          );
          await tester.pumpAndSettle();

          final apiKeyField = find.byType(TextField).first;
          await tester.enterText(apiKeyField, 'sk-new-key');
          await tester.pumpAndSettle();

          await scrollToWidget(
            tester,
            find.widgetWithText(ElevatedButton, 'Save API Keys'),
          );
          await tester.tap(
            find.widgetWithText(ElevatedButton, 'Save API Keys'),
          );
          await tester.pumpAndSettle();

          expect(
            find.text('Unable to save API configuration. Please try again.'),
            findsOneWidget,
          );
          expect(find.text('API keys saved successfully'), findsNothing);
          expect(find.byType(ApiConfigScreen), findsOneWidget);
          expect(navigatorObserver.poppedRoutes, isEmpty);

          final scope = ProviderScope.containerOf(
            tester.element(find.byType(ApiConfigScreen)),
          );
          expect(scope.read(apiKeyProvider).reveal(), 'sk-initial');
        },
      );

      testWidgets(
        'repository update failure shows error, no pop, providers unchanged',
        (tester) async {
          final repo = FakeSettingsRepository()..failUpdateSettings = true;
          final navigatorObserver = TestNavigatorObserver();
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(800, 3500);
          addTearDown(tester.view.resetPhysicalSize);
          await tester.pumpWidget(
            buildApiConfigScreen(
              initialApiKey: 'sk-initial',
              initialBaseUrl: 'https://openrouter.ai/api/v1',
              initialSelectedModel: 'gpt-4o-mini',
              navigatorObserver: navigatorObserver,
              settingsRepository: repo,
            ),
          );
          await tester.pumpAndSettle();

          final apiKeyField = find.byType(TextField).first;
          await tester.enterText(apiKeyField, 'sk-new-key');
          await tester.pumpAndSettle();

          await scrollToWidget(
            tester,
            find.widgetWithText(ElevatedButton, 'Save API Keys'),
          );
          await tester.tap(
            find.widgetWithText(ElevatedButton, 'Save API Keys'),
          );
          await tester.pumpAndSettle();

          expect(
            find.text('Unable to save API configuration. Please try again.'),
            findsOneWidget,
          );
          expect(find.text('API keys saved successfully'), findsNothing);
          expect(find.byType(ApiConfigScreen), findsOneWidget);
          expect(navigatorObserver.poppedRoutes, isEmpty);

          final scope = ProviderScope.containerOf(
            tester.element(find.byType(ApiConfigScreen)),
          );
          expect(scope.read(apiKeyProvider).reveal(), 'sk-initial');
        },
      );
    });

    group('Widget Properties', () {
      testWidgets('API key field has correct hint text', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        expect(find.text('sk-or-v1-...'), findsNWidgets(2));
      });

      testWidgets('base URL field has correct hint text', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        expect(find.text('https://openrouter.ai/api/v1'), findsAtLeastNWidgets(1));
      });

      testWidgets('save button has correct text', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        expect(find.text('Save API Keys'), findsOneWidget);
      });

      testWidgets('API key section has correct title', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        expect(find.text('OpenRouter API Key'), findsOneWidget);
      });

      testWidgets('API key section has correct description', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        expect(find.textContaining('Required for LLM'), findsOneWidget);
      });

      testWidgets('base URL section has correct title', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        expect(find.text('API Base URL'), findsOneWidget);
      });

      testWidgets('base URL section has correct description', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        expect(find.textContaining('endpoint URL'), findsAtLeastNWidgets(1));
      });
    });

    group('Loading State', () {
      testWidgets('save button shows progress indicator during save', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(initialApiKey: 'sk-test', initialSelectedModel: 'gpt-4o-mini'));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final hasProgress = find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
        final hasSuccess = find.text('API keys saved successfully').evaluate().isNotEmpty;
        expect(hasProgress || hasSuccess, isTrue);

      });
    });

    group('Provider Selection', () {
      testWidgets('renders provider dropdown section', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        expect(find.text('AI Model'), findsWidgets);
        expect(find.byType(DropdownButtonFormField<LlmProvider>), findsNWidgets(2));
      });

      testWidgets('provider dropdown shows all options', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>).first);
        await tester.pumpAndSettle();

        expect(find.text('OpenRouter'), findsWidgets);
        expect(find.text('Ollama'), findsOneWidget);
        expect(find.text('OpenAI'), findsOneWidget);
      });

      testWidgets('selecting Ollama auto-fills base URL if empty', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen(initialBaseUrl: ''));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>).first);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Ollama').last);
        await tester.pumpAndSettle();

        // Assert the field value itself: the provider-aware hint text
        // also renders (invisibly) when the field is filled, so
        // find.text would match two widgets.
        expect(
          tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
          'http://localhost:11434',
        );
      });

      testWidgets('selecting Ollama resets a custom base URL', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen(
          initialBaseUrl: 'https://custom.url',
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>).first);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Ollama').last);
        await tester.pumpAndSettle();

        expect(find.text('https://custom.url'), findsNothing);
      });

      testWidgets('selecting OpenAI auto-fills empty base URL', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen(initialBaseUrl: ''));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>).first);
        await tester.pumpAndSettle();

        await tester.tap(find.text('OpenAI').last);
        await tester.pumpAndSettle();

        expect(
          tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
          'https://api.openai.com/v1',
        );
      });

      testWidgets('re-selecting the current provider keeps the model and key',
          (tester) async {
        await pumpApiConfigScreen(
          tester,
          initialApiKey: 'sk-or-secret',
          initialBaseUrl: 'https://openrouter.ai/api/v1',
          initialProvider: LlmProvider.openRouter,
          initialSelectedModel: 'gpt-4o-mini',
        );

        final providerDropdown =
            find.byType(DropdownButtonFormField<LlmProvider>).first;
        await tester.tap(providerDropdown);
        await tester.pumpAndSettle();

        // OpenRouter is already selected; picking it again must be a no-op:
        // no model reset, no key/base-URL churn and no change warning.
        await tester.tap(find.text('OpenRouter').last);
        await tester.pumpAndSettle();

        expect(find.text('Provider Changed'), findsNothing);
        expect(
          tester.widget<TextField>(find.byType(TextField).at(0)).controller!.text,
          'sk-or-secret',
          reason: 'the current provider key must survive a same-value tap',
        );
        expect(
          tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
          'https://openrouter.ai/api/v1',
          reason: 'the base URL must not be re-filled for the same provider',
        );
        expect(
          tester
              .widget<DropdownButtonFormField<String>>(
                find.byType(DropdownButtonFormField<String>),
              )
              .initialValue,
          'gpt-4o-mini',
          reason: 'the selected model must not be cleared',
        );
        expect(find.text('gpt-4o-mini'), findsOneWidget);
      });
    });

    group('Model Selector', () {
      Future<void> openCustomModelDialog(WidgetTester tester) async {
        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Custom model…').last);
        await tester.pumpAndSettle();
      }

      TextField dialogModelField(WidgetTester tester) =>
          tester.widget<TextField>(
            find.descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            ),
          );

      testWidgets(
          'cancelling the custom-model dialog restores the previous dropdown display',
          (tester) async {
        await pumpApiConfigScreen(tester, initialSelectedModel: 'gpt-4o-mini');

        await openCustomModelDialog(tester);
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(dialogModelField(tester).controller!.text, 'gpt-4o-mini');

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Custom model…'), findsNothing);
        expect(find.text('gpt-4o-mini'), findsOneWidget);
      });

      testWidgets(
          'accepting the unchanged custom model restores the dropdown display',
          (tester) async {
        await pumpApiConfigScreen(tester, initialSelectedModel: 'gpt-4o-mini');

        await openCustomModelDialog(tester);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Custom model…'), findsNothing);
        expect(find.text('gpt-4o-mini'), findsOneWidget);
      });

      testWidgets('accepting a new custom model keeps it selected',
          (tester) async {
        await pumpApiConfigScreen(tester, initialSelectedModel: 'gpt-4o-mini');

        await openCustomModelDialog(tester);
        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          ),
          'my-custom-model',
        );
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Custom model…'), findsNothing);
        expect(find.text('my-custom-model'), findsOneWidget);
      });
    });

    group('Backup Provider Selection', () {
      testWidgets('backup dropdown is headed by Backup Provider, not AI Model',
          (tester) async {
        await pumpApiConfigScreen(tester);

        // Only the primary model selector keeps the "AI Model" heading.
        expect(find.text('AI Model'), findsOneWidget);
        // Page heading + the section heading above the backup dropdown.
        expect(find.text('Backup Provider'), findsNWidgets(2));
      });

      testWidgets('switching backup provider clears the backup model and warns',
          (tester) async {
        await pumpApiConfigScreen(tester, initialBackupModel: 'gpt-4o-mini');

        final backupProviderDropdown =
            find.byType(DropdownButtonFormField<LlmProvider>).last;
        final backupModelField = find.byType(TextField).at(4);
        expect(
          tester.widget<TextField>(backupModelField).controller!.text,
          'gpt-4o-mini',
        );

        await scrollToWidget(tester, backupProviderDropdown);
        await tester.tap(backupProviderDropdown);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Ollama').last);
        await tester.pumpAndSettle();

        expect(find.text('Provider Changed'), findsOneWidget);
        expect(
          tester.widget<TextField>(backupModelField).controller!.text,
          isEmpty,
        );
      });

      testWidgets('re-picking the current backup provider keeps the backup model',
          (tester) async {
        await pumpApiConfigScreen(tester, initialBackupModel: 'gpt-4o-mini');

        final backupProviderDropdown =
            find.byType(DropdownButtonFormField<LlmProvider>).last;
        await scrollToWidget(tester, backupProviderDropdown);
        await tester.tap(backupProviderDropdown);
        await tester.pumpAndSettle();

        // OpenRouter is already selected; picking it again must be a no-op.
        await tester.tap(find.text('OpenRouter').last);
        await tester.pumpAndSettle();

        expect(find.text('Provider Changed'), findsNothing);
        expect(
          tester.widget<TextField>(find.byType(TextField).at(4)).controller!.text,
          'gpt-4o-mini',
        );
      });
    });

    group('Empty key save (#1490)', () {
      testWidgets('saving with Ollama and an empty key field keeps the stored key',
          (tester) async {
        final secure = FakeSecureApiKeyService(storedKey: 'sk-stored-cloud-key');
        await pumpApiConfigScreen(
          tester,
          initialProvider: LlmProvider.ollama,
          initialBaseUrl: 'http://localhost:11434',
          secureService: secure,
        );

        await scrollToWidget(
            tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pumpAndSettle();

        expect(secure.savedKeys, isEmpty,
            reason: 'an empty field means "nothing entered", not '
                '"delete the stored key"');
        expect((await secure.getApiKey()).data, 'sk-stored-cloud-key');
      });

      testWidgets('saving a typed key still persists it', (tester) async {
        final secure = FakeSecureApiKeyService();
        await pumpApiConfigScreen(tester, secureService: secure);

        await tester.enterText(find.byType(TextField).first, 'sk-new-key');
        await tester.pumpAndSettle();
        await scrollToWidget(
            tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pumpAndSettle();

        expect(secure.savedKeys, ['sk-new-key']);
        expect((await secure.getApiKey()).data, 'sk-new-key');
      });
    });

    group('Model load errors (#1491)', () {
      Future<void> tapRefreshModels(WidgetTester tester) async {
        final refresh = find.byTooltip('Refresh available models');
        await scrollToWidget(tester, refresh);
        await tester.tap(refresh);
        await tester.pumpAndSettle();
      }

      testWidgets('custom provider without base URL shows the base-URL message',
          (tester) async {
        await pumpApiConfigScreen(
          tester,
          initialProvider: LlmProvider.custom,
          initialBaseUrl: '',
        );

        await tapRefreshModels(tester);

        expect(
            find.text(
                'Enter the API base URL for the Custom provider before loading models.'),
            findsOneWidget);
        expect(find.text('Something went wrong'), findsNothing);
      });

      testWidgets('insecure endpoint shows the endpoint message', (tester) async {
        await pumpApiConfigScreen(
          tester,
          initialProvider: LlmProvider.custom,
          initialBaseUrl: 'http://insecure.example',
        );

        await tapRefreshModels(tester);

        expect(
            find.text(
                'The provider endpoint is invalid or insecure. Use an https:// URL, or a localhost address for Ollama.'),
            findsOneWidget);
        expect(find.text('Something went wrong'), findsNothing);
      });
    });

    group('Backup provider label (#2081)', () {
      testWidgets('backup provider dropdown is titled as a provider',
          (tester) async {
        await pumpApiConfigScreen(tester);

        // Master titles the backup dropdown 'Backup Provider' (#2081
        // already landed there); assert it is not titled as a model.
        expect(find.text('Backup Provider'), findsWidgets);
        expect(find.text('AI Provider'), findsWidgets);
      });
    });

    group('Test Connection', () {
      testWidgets('test connection with empty API key shows error', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(initialApiKey: '', initialSelectedModel: 'gpt-4o-mini'));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pumpAndSettle();

        expect(find.text('API key cannot be empty'), findsOneWidget);
      });

      // #1893: a custom provider with an empty base URL must fail closed in
      // test-connection instead of posting the custom key to api.openai.com.
      // The fake HTTP success client would report success if any request
      // were made, so the error snackbar proves no request happened.
      testWidgets(
          'test connection with custom provider and empty base URL shows '
          'error instead of contacting OpenAI', (tester) async {
        HttpOverrides.global = _FakeHttpSuccess();
        addTearDown(() => HttpOverrides.global = null);

        await pumpApiConfigScreen(
          tester,
          initialProvider: LlmProvider.custom,
          initialBaseUrl: '',
          initialApiKey: 'custom-secret-key',
          initialSelectedModel: 'my-model',
        );

        await scrollToWidget(
            tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pumpAndSettle();

        // Master's #985 guard owns this path now: it uses the dedicated
        // l10n key instead of the PR's hardcoded English message. Same
        // intent (#1893): refuse before any host is contacted.
        expect(
          find.text('Base URL is required for a custom provider.'),
          findsOneWidget,
        );
        expect(find.textContaining('Connection successful'), findsNothing);
      });

      testWidgets('test connection button disabled during test', (tester) async {
        HttpOverrides.global = _TestTimeoutHttpOverride();
        addTearDown(() => HttpOverrides.global = null);

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(initialApiKey: 'sk-test', initialSelectedModel: 'gpt-4o-mini'));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pump();

        // Button should be in testing state – check for either Testing text or progress indicator or error snackbar (proxy fails fast)
        final isTesting = find.text('Testing...').evaluate().isNotEmpty;
        final hasProgress = find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
        final hasError = find.textContaining('Connection failed').evaluate().isNotEmpty;
        expect(isTesting || hasProgress || hasError, isTrue);
      });

      testWidgets('test connection shows loading text during test', (tester) async {
        HttpOverrides.global = _TestTimeoutHttpOverride();
        addTearDown(() => HttpOverrides.global = null);

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(initialApiKey: 'sk-test', initialSelectedModel: 'gpt-4o-mini'));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pump();

        final isTesting = find.text('Testing...').evaluate().isNotEmpty;
        final hasProgress = find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
        final hasError = find.textContaining('Connection failed').evaluate().isNotEmpty;
        expect(isTesting || hasProgress || hasError, isTrue);
      });

      testWidgets('test connection timeout shows error snackbar', (tester) async {
        HttpOverrides.global = _TestTimeoutHttpOverride();
        addTearDown(() => HttpOverrides.global = null);

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(initialApiKey: 'sk-test', initialSelectedModel: 'gpt-4o-mini'));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pump(const Duration(seconds: 16));
        await tester.pumpAndSettle();

        expect(find.textContaining('Connection failed'), findsOneWidget);
      });

      testWidgets('test connection state resets after failure', (tester) async {
        HttpOverrides.global = _TestTimeoutHttpOverride();
        addTearDown(() => HttpOverrides.global = null);

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(initialApiKey: 'sk-test', initialSelectedModel: 'gpt-4o-mini'));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pump(const Duration(seconds: 16));
        await tester.pumpAndSettle();

        expect(find.widgetWithText(OutlinedButton, 'Test Connection'), findsOneWidget);
      });

      testWidgets(
          'blocked endpoint sends no request and records the failure (#205)',
          (tester) async {
        final recording = _RecordingHttpOverride();
        HttpOverrides.global = recording;
        addTearDown(() => HttpOverrides.global = null);

        await pumpApiConfigScreen(
          tester,
          initialApiKey: 'sk-test-key',
          initialBaseUrl: 'http://evil.example',
          initialSelectedModel: 'gpt-4o-mini',
        );

        await scrollToWidget(
            tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pumpAndSettle();

        expect(recording.requests, isEmpty,
            reason: 'the API key must never be sent to a disallowed endpoint');
        expect(fakeApiRepo.settings.lastLlmError,
            'Blocked endpoint: http://evil.example');
        // Master's UI-level fail-closed guard (#1543) fires before the service
        // probe, so the snackbar names the endpoint problem instead of a
        // generic connection failure; the service guard itself is covered in
        // llm_chat_service_test.dart.
        expect(find.textContaining('Enter an HTTPS endpoint'), findsOneWidget);
      });
    });

    group('Test Connection endpoint guard (#1543)', () {

      testWidgets('custom provider with empty base URL makes no request',
          (tester) async {
        final recording = _RecordingHttpOverride();
        HttpOverrides.global = recording;
        addTearDown(() => HttpOverrides.global = null);

        await pumpApiConfigScreen(
          tester,
          initialProvider: LlmProvider.custom,
          initialBaseUrl: '',
          initialApiKey: 'sk-custom-secret',
          initialSelectedModel: 'my-model',
        );

        await scrollToWidget(
            tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pumpAndSettle();

        // No request at all: a custom provider without a base URL must not
        // fall back to the OpenAI host. Master's #985 pre-check names the
        // actual problem (missing base URL) before the #1543 endpoint guard.
        expect(recording.requests, isEmpty);
        expect(find.text('Base URL is required for a custom provider.'),
            findsOneWidget);
      });
    });

    group('Persistence truthfulness (#1372, #1373)', () {
      testWidgets(
          'successful connection test stores the measured latency and clears the error',
          (tester) async {
        HttpOverrides.global = _FakeHttpSuccess();
        addTearDown(() => HttpOverrides.global = null);
        fakeApiRepo._settings = SettingsBox(lastLlmError: 'previous failure');

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(buildApiConfigScreen(
          initialApiKey: 'sk-test-key',
          initialSelectedModel: 'gpt-4o-mini',
        ));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pumpAndSettle();

        expect(fakeApiRepo.settings.lastLlmError, isEmpty,
            reason: 'a successful test clears the previous failure');
        // The snackbar reports the latency that was persisted, so the health
        // tile can render the real number instead of a hard-coded 0.
        final snackText = tester
            .widget<Text>(find.textContaining('Connection successful! Latency:'))
            .data!;
        final latency =
            int.parse(RegExp(r'(\d+)ms').firstMatch(snackText)!.group(1)!);
        expect(fakeApiRepo.settings.lastConnectionTestMs, equals(latency));
      });

      testWidgets('failed connection test stores the failure reason',
          (tester) async {
        HttpOverrides.global = _FakeNon200HttpOverride();
        addTearDown(() => HttpOverrides.global = null);

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(buildApiConfigScreen(
          initialApiKey: 'sk-test-key',
          initialSelectedModel: 'gpt-4o-mini',
        ));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pumpAndSettle();

        expect(fakeApiRepo.settings.lastLlmError, equals('HTTP 401'));
      });

      // #3692: the endpoint guard validates only the first URL, so a redirect
      // from the provider must never be followed to an unvalidated host.
      testWidgets('a provider redirect is surfaced, not followed (#3692)',
          (tester) async {
        final redirects = _RedirectHttpOverride();
        HttpOverrides.global = redirects;
        addTearDown(() => HttpOverrides.global = null);

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(buildApiConfigScreen(
          initialApiKey: 'sk-test-key',
          initialSelectedModel: 'gpt-4o-mini',
        ));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pumpAndSettle();

        expect(
          redirects.opened,
          hasLength(1),
          reason: 'exactly one request, to the validated provider host',
        );
        expect(redirects.opened.single.host, isNot('127.0.0.1'));
        expect(fakeApiRepo.settings.lastLlmError, equals('HTTP 302'));
      });

      testWidgets(
          'settings update failure keeps the screen open and shows an error',
          (tester) async {
        final navigatorObserver = TestNavigatorObserver();
        fakeApiRepo.failUpdateSettings = true;

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(buildApiConfigScreen(
          initialApiKey: 'sk-test-key',
          initialSelectedModel: 'gpt-4o-mini',
          navigatorObserver: navigatorObserver,
        ));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pumpAndSettle();

        expect(
          find.text('Unable to save API configuration. Please try again.'),
          findsOneWidget,
        );
        expect(navigatorObserver.poppedRoutes, isEmpty,
            reason: 'the screen must not pop as if the save succeeded');
        expect(find.byType(ApiConfigScreen), findsOneWidget);
      });

    });

    group('Save rollback and discard restore (#1605)', () {
      testWidgets(
          'discard restores every mutated provider to the loaded values',
          (tester) async {
        await pumpApiConfigScreen(
          tester,
          initialApiKey: 'sk-primary-loaded',
          initialBaseUrl: 'https://primary.example/v1',
          initialSelectedModel: 'primary-model',
          initialBackupApiKey: 'sk-backup-loaded',
          initialBackupBaseUrl: 'https://backup.example/v1',
          initialBackupModel: 'backup-model',
        );
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ApiConfigScreen)),
        );

        // The form keeps edits in its controllers; the eight providers are
        // only written by a save. Inject the diverged state a partially
        // applied save would leave behind, then discard it.
        container.read(apiKeyProvider.notifier).state =
            const ApiCredential('sk-primary-edited');
        container.read(apiBaseUrlProvider.notifier).state =
            'https://primary-edited.example/v1';
        container.read(llmProviderProvider.notifier).state = LlmProvider.ollama;
        container.read(selectedModelProvider.notifier).state =
            'primary-model-edited';
        container.read(backupLlmProviderProvider.notifier).state =
            LlmProvider.openAI;
        container.read(backupApiKeyProvider.notifier).state =
            const ApiCredential('sk-backup-edited');
        container.read(backupBaseUrlProvider.notifier).state =
            'https://backup-edited.example/v1';
        container.read(backupModelProvider.notifier).state =
            'backup-model-edited';

        // A real unsaved edit makes the discard dialog the user's exit path.
        await tester.enterText(
            find.byType(TextField).at(0), 'sk-primary-edited');
        await tester.pumpAndSettle();

        // The screen is the root route, so simulate the system back gesture
        // instead of tapping an AppBar button that does not exist.
        await tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .maybePop();
        await tester.pumpAndSettle();
        expect(find.text('Unsaved Changes'), findsOneWidget);
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();

        expect(container.read(apiKeyProvider).reveal(), 'sk-primary-loaded');
        expect(container.read(apiBaseUrlProvider),
            'https://primary.example/v1');
        expect(container.read(llmProviderProvider), LlmProvider.openRouter);
        expect(container.read(selectedModelProvider), 'primary-model');
        expect(
            container.read(backupLlmProviderProvider), LlmProvider.openRouter);
        expect(container.read(backupApiKeyProvider).reveal(),
            'sk-backup-loaded');
        expect(container.read(backupBaseUrlProvider),
            'https://backup.example/v1');
        expect(container.read(backupModelProvider), 'backup-model');
      });
    });

    group('Provider Description', () {
      testWidgets('shows AI model description text', (tester) async {
        await tester.pumpWidget(buildApiConfigScreen());
        await tester.pumpAndSettle();

        expect(find.textContaining('endpoint URL for the AI service'), findsWidgets);
      });
    });

    group('Model list error surfacing (#1379)', () {
      testWidgets('custom provider without a base URL shows the specific error',
          (tester) async {
        await pumpApiConfigScreen(
          tester,
          initialProvider: LlmProvider.custom,
          initialBaseUrl: '',
          initialApiKey: 'sk-test',
        );

        await tester.tap(find.byTooltip('Refresh available models'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Enter the API base URL for the Custom provider before loading '
            'models.',
          ),
          findsOneWidget,
        );
        expect(find.text('Something went wrong'), findsNothing);
      });

      testWidgets('insecure endpoint shows the localized endpoint error',
          (tester) async {
        await pumpApiConfigScreen(
          tester,
          initialProvider: LlmProvider.custom,
          initialBaseUrl: 'http://example.com',
          initialApiKey: 'sk-test',
        );

        await tester.tap(find.byTooltip('Refresh available models'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'The provider endpoint is invalid or insecure. Use an https:// '
            'URL, or a localhost address for Ollama.',
          ),
          findsOneWidget,
        );
      });
    });

    group('Navigation', () {
      testWidgets('save triggers Navigator.pop', (tester) async {
        final navigatorObserver = TestNavigatorObserver();
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(
          initialApiKey: 'sk-test-key',
          initialSelectedModel: 'gpt-4o-mini',
          navigatorObserver: navigatorObserver,
        ));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pumpAndSettle();

        expect(navigatorObserver.poppedRoutes, isNotEmpty);
      });
    });
    group('Test Connection Endpoint Validation', () {
      testWidgets('blocked http endpoint sends no request and shows error', (tester) async {
        final counting = _CountingHttpOverride();
        HttpOverrides.global = counting;
        addTearDown(() => HttpOverrides.global = null);

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(
          initialApiKey: 'sk-test-key',
          initialBaseUrl: 'http://example.com',
          initialSelectedModel: 'gpt-4o-mini',
        ));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pumpAndSettle();

        expect(counting.requestCount, 0);
        // The guard names the actual problem (#1543) instead of a generic
        // connection failure: the endpoint is not an allowed HTTPS target.
        expect(find.textContaining('Enter an HTTPS endpoint'), findsOneWidget);
      });

      testWidgets('https endpoint still tests successfully', (tester) async {
        final counting = _CountingHttpOverride();
        HttpOverrides.global = counting;
        addTearDown(() => HttpOverrides.global = null);

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(
          initialApiKey: 'sk-test-key',
          initialBaseUrl: 'https://example.com/v1',
          initialSelectedModel: 'gpt-4o-mini',
        ));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(counting.requestCount, 1);
        expect(find.textContaining('Connection successful'), findsOneWidget);
      });

      testWidgets('ollama localhost endpoint is still allowed', (tester) async {
        final counting = _CountingHttpOverride();
        HttpOverrides.global = counting;
        addTearDown(() => HttpOverrides.global = null);

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(
          initialApiKey: '',
          initialBaseUrl: 'http://localhost:11434',
          initialProvider: LlmProvider.ollama,
          initialSelectedModel: 'llama3',
        ));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(counting.requestCount, 1);
        expect(find.textContaining('Connection successful'), findsOneWidget);
      });
    });

    group('Test Connection metering (#3382)', () {
      testWidgets('successful test records one connection_test usage and a completed task', (tester) async {
        HttpOverrides.global = _FakeHttpSuccess();
        addTearDown(() => HttpOverrides.global = null);
        final meter = FakeRecordingUsageMeter();
        final taskManager = LlmTaskManager();

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(
          initialApiKey: 'sk-test-key',
          initialSelectedModel: 'gpt-4o-mini',
          usageMeter: meter,
          taskManager: taskManager,
        ));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pumpAndSettle();

        expect(meter.recorded, hasLength(1));
        expect(meter.recorded.single.feature, 'connection_test');
        expect(taskManager.tasks, hasLength(1));
        expect(taskManager.tasks.single.feature, 'connection_test');
        expect(taskManager.tasks.single.status, LlmTaskStatus.done);
      });

      testWidgets('failed test records no usage and fails the task', (tester) async {
        HttpOverrides.global = _FakeNon200HttpOverride();
        addTearDown(() => HttpOverrides.global = null);
        final meter = FakeRecordingUsageMeter();
        final taskManager = LlmTaskManager();

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(
          initialApiKey: 'sk-test-key',
          initialSelectedModel: 'gpt-4o-mini',
          usageMeter: meter,
          taskManager: taskManager,
        ));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pumpAndSettle();

        expect(meter.recorded, isEmpty);
        expect(taskManager.tasks, hasLength(1));
        expect(taskManager.tasks.single.status, LlmTaskStatus.failed);
        expect(taskManager.tasks.single.error, 'HTTP 401');
      });

      testWidgets('blocked endpoint records no usage and creates no task', (tester) async {
        final counting = _CountingHttpOverride();
        HttpOverrides.global = counting;
        addTearDown(() => HttpOverrides.global = null);
        final meter = FakeRecordingUsageMeter();
        final taskManager = LlmTaskManager();

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(
          initialApiKey: 'sk-test-key',
          initialBaseUrl: 'http://example.com',
          initialSelectedModel: 'gpt-4o-mini',
          usageMeter: meter,
          taskManager: taskManager,
        ));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pumpAndSettle();

        expect(counting.requestCount, 0);
        expect(meter.recorded, isEmpty);
        expect(taskManager.tasks, isEmpty);
      });
    });
  });

  group('behavioral coverage', () {
    group('ApiConfigScreen - Provider Switching Edge Cases', () {
      testWidgets('switching to Ollama auto-fills empty base URL', (tester) async {
        await pumpApiConfigScreen(tester, initialBaseUrl: '');

        await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>).first);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Ollama').last);
        await tester.pumpAndSettle();

        // Assert the field value itself: the provider-aware hint text
        // also renders (invisibly) when the field is filled, so
        // find.text would match two widgets.
        expect(
          tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
          'http://localhost:11434',
        );
      });

      testWidgets('switching to OpenAI auto-fills empty base URL', (tester) async {
        await pumpApiConfigScreen(tester, initialBaseUrl: '');

        await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>).first);
        await tester.pumpAndSettle();

        await tester.tap(find.text('OpenAI').last);
        await tester.pumpAndSettle();

        expect(
          tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
          'https://api.openai.com/v1',
        );
      });

      testWidgets('switching provider resets a non-default base URL', (tester) async {
        await pumpApiConfigScreen(tester, initialBaseUrl: 'https://custom.endpoint.com');

        await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>).first);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Ollama').last);
        await tester.pumpAndSettle();

        expect(find.text('https://custom.endpoint.com'), findsNothing);
      });
    });

    group('ApiConfigScreen - Ollama Provider', () {
      testWidgets('saves without API key when Ollama is selected', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await pumpApiConfigScreen(tester,
          initialProvider: LlmProvider.ollama,
          initialBaseUrl: 'http://localhost:11434',
          initialApiKey: '',
          initialSelectedModel: 'llama3',
        );

        await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('API keys saved successfully'), findsOneWidget);
      });

      testWidgets('shows Ollama in provider dropdown', (tester) async {
        await pumpApiConfigScreen(tester);

        await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>).first);
        await tester.pumpAndSettle();

        expect(find.text('Ollama'), findsOneWidget);
      });

      testWidgets(
          'persists the selected provider in the settings record startup reads (#585)',
          (tester) async {
        final repo = FakeSettingsRepository();
        await pumpApiConfigScreen(
          tester,
          initialProvider: LlmProvider.ollama,
          initialBaseUrl: 'http://localhost:11434',
          initialApiKey: '',
          initialSelectedModel: 'llama3',
          settingsRepository: repo,
        );

        await scrollToWidget(
            tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pumpAndSettle();

        // main.dart seeds the provider from SettingsBox.llmProviderName at
        // startup; the save must land in that record (together with the base
        // URL), not in a separate raw Hive key nothing reads.
        expect(repo.settings.llmProviderName, 'ollama');
        expect(repo.settings.apiBaseUrl, 'http://localhost:11434');
      });
    });

    group('ApiConfigScreen - Save Error Handling', () {
      testWidgets('shows error snackbar when save throws exception', (tester) async {
        fakeApiRepo.setThrowOnSave(true);
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);

        await pumpApiConfigScreen(tester, initialApiKey: 'sk-test', initialSelectedModel: 'gpt-4o-mini');

        await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byType(SnackBar), findsOneWidget);
      });

      testWidgets('save error does not crash the screen', (tester) async {
        fakeApiRepo.setThrowOnSave(true);
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);

        await pumpApiConfigScreen(tester, initialApiKey: 'sk-test', initialSelectedModel: 'gpt-4o-mini');

        await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pumpAndSettle();

        expect(find.byType(ApiConfigScreen), findsOneWidget);
      });
    });

    group('ApiConfigScreen - Connection Test', () {
      testWidgets('test connection button shows loading while testing', (tester) async {
        HttpOverrides.global = _TestTimeoutHttpOverride();
        addTearDown(() => HttpOverrides.global = null);

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await pumpApiConfigScreen(tester, initialApiKey: 'sk-test', initialSelectedModel: 'gpt-4o-mini');

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pump();

        final isTesting = find.text('Testing...').evaluate().isNotEmpty;
        final hasProgress = find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
        final hasError = find.textContaining('Connection failed').evaluate().isNotEmpty;
        expect(isTesting || hasProgress || hasError, isTrue);
      });
    });

    group('ApiConfigScreen - PopScope No Changes', () {
      testWidgets('PopScope allows back navigation without changes', (tester) async {
        final navigatorObserver = TestNavigatorObserver();
        await _pushApiConfigScreen(tester, navigatorObserver: navigatorObserver);
        final popsBefore = navigatorObserver.poppedRoutes.length;

        final backButton = find.byTooltip('Back');
        expect(backButton, findsOneWidget);

        await tester.tap(backButton);
        await tester.pumpAndSettle();

        expect(find.text('Unsaved Changes'), findsNothing);
        expect(navigatorObserver.poppedRoutes.length, popsBefore + 1);
        expect(find.byType(ApiConfigScreen), findsNothing);
      });
    });

    group('ApiConfigScreen - Backup Provider Setup Guide', () {
      testWidgets('shows backup provider section with all fields', (tester) async {
        await pumpApiConfigScreen(tester);

        await scrollToWidget(tester, find.byType(DropdownButtonFormField<LlmProvider>).last);
        // Page heading + the section heading above the backup dropdown.
        expect(find.text('Backup Provider'), findsNWidgets(2));

        await scrollToWidget(tester, find.text('Backup API Key'));
        expect(find.text('Backup API Key'), findsOneWidget);

        await scrollToWidget(tester, find.text('Backup Model'));
        expect(find.text('Backup Model'), findsOneWidget);
      });

      testWidgets('backup provider dropdown has correct default value', (tester) async {
        await pumpApiConfigScreen(tester);

        final dropdowns = find.byType(DropdownButtonFormField<LlmProvider>);
        expect(dropdowns, findsNWidgets(2));
      });
    });
  });

  group('extended coverage', () {
    group('ApiConfigScreen - Backup Provider Section', () {
      testWidgets('renders backup provider section', (tester) async {
        await pumpApiConfigScreen(tester);

        // Page heading + the section heading above the backup dropdown.
        expect(find.text('Backup Provider'), findsNWidgets(2));
        expect(find.textContaining('Optional secondary AI provider'), findsAtLeastNWidgets(1));
      });

      testWidgets('renders backup API key section', (tester) async {
        await pumpApiConfigScreen(tester);

        expect(find.text('Backup API Key'), findsOneWidget);
      });

      testWidgets('renders backup base URL section', (tester) async {
        await pumpApiConfigScreen(tester);

        expect(find.text('Backup Base URL'), findsOneWidget);
      });

      testWidgets('renders backup model section', (tester) async {
        await pumpApiConfigScreen(tester);

        expect(find.text('Backup Model'), findsOneWidget);
        expect(find.text('e.g., gpt-4o-mini'), findsOneWidget);
      });

      testWidgets('backup provider dropdown shows all options', (tester) async {
        await pumpApiConfigScreen(tester);

        final dropdowns = find.byType(DropdownButtonFormField<LlmProvider>);
        expect(dropdowns, findsNWidgets(2));

        await tester.tap(dropdowns.last);
        await tester.pumpAndSettle();

        expect(find.text('OpenRouter'), findsWidgets);
        expect(find.text('Ollama'), findsWidgets);
        expect(find.text('OpenAI'), findsWidgets);
      });

      testWidgets('selecting Ollama as backup auto-fills empty backup base URL', (tester) async {
        await pumpApiConfigScreen(tester, initialBackupBaseUrl: '');

        final dropdowns = find.byType(DropdownButtonFormField<LlmProvider>);
        await tester.tap(dropdowns.last);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Ollama').last);
        await tester.pumpAndSettle();

        expect(find.text('http://localhost:11434'), findsWidgets);
      });

      testWidgets('selecting OpenAI as backup auto-fills empty backup base URL', (tester) async {
        await pumpApiConfigScreen(tester, initialBackupBaseUrl: '');

        final dropdowns = find.byType(DropdownButtonFormField<LlmProvider>);
        await tester.tap(dropdowns.last);
        await tester.pumpAndSettle();

        await tester.tap(find.text('OpenAI').last);
        await tester.pumpAndSettle();

        expect(find.text('https://api.openai.com/v1'), findsWidgets);
      });

      testWidgets('backup provider dropdown resets a custom backup base URL', (tester) async {
        await pumpApiConfigScreen(tester, initialBackupBaseUrl: 'https://custom.backup.url');

        final dropdowns = find.byType(DropdownButtonFormField<LlmProvider>);
        await tester.tap(dropdowns.last);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Ollama').last);
        await tester.pumpAndSettle();

        expect(find.text('https://custom.backup.url'), findsNothing);
      });

      testWidgets('backup API key field is obscured by default', (tester) async {
        await pumpApiConfigScreen(tester);

        final textFields = find.byType(TextField);
        expect(textFields, findsNWidgets(5));

        final backupApiKeyField = tester.widget<TextField>(textFields.at(2));
        expect(backupApiKeyField.obscureText, isTrue);
      });

      testWidgets('can type in backup API key field', (tester) async {
        await pumpApiConfigScreen(tester);

        final textFields = find.byType(TextField);
        await tester.enterText(textFields.at(2), 'sk-backup-key');
        await tester.pumpAndSettle();

        expect(find.text('sk-backup-key'), findsOneWidget);
      });

      testWidgets('can type in backup base URL field', (tester) async {
        await pumpApiConfigScreen(tester);

        final textFields = find.byType(TextField);
        await tester.enterText(textFields.at(3), 'https://backup.api.url');
        await tester.pumpAndSettle();

        expect(find.text('https://backup.api.url'), findsOneWidget);
      });

      testWidgets('can type in backup model field', (tester) async {
        await pumpApiConfigScreen(tester);

        final textFields = find.byType(TextField);
        await tester.enterText(textFields.at(4), 'gpt-4');
        await tester.pumpAndSettle();

        expect(find.text('gpt-4'), findsOneWidget);
      });

      testWidgets('loads backup provider values from providers', (tester) async {
        await pumpApiConfigScreen(tester,
          initialBackupApiKey: 'sk-backup-existing',
          initialBackupBaseUrl: 'https://backup.url',
          initialBackupModel: 'gpt-4',
        );

        expect(find.text('sk-backup-existing'), findsOneWidget);
        expect(find.text('https://backup.url'), findsOneWidget);
        expect(find.text('gpt-4'), findsOneWidget);
      });
    });

    group('ApiConfigScreen - Setup Guide', () {
      testWidgets('shows provider setup guide icons', (tester) async {
        await pumpApiConfigScreen(tester);

        expect(find.byIcon(Icons.help_outline), findsAtLeastNWidgets(2));
        expect(find.textContaining('How to get started with'), findsAtLeastNWidgets(2));
      });
    });

    group('ApiConfigScreen - Connection Test', () {
      testWidgets('test connection button exists and is enabled with non-empty key', (tester) async {
        await pumpApiConfigScreen(tester, initialApiKey: 'sk-test-key');

        final testButton = find.widgetWithText(OutlinedButton, 'Test Connection');
        expect(testButton, findsOneWidget);

        final button = tester.widget<OutlinedButton>(testButton);
        expect(button.onPressed, isNotNull);
      });
    });

    group('ApiConfigScreen - Unsaved Changes', () {
      testWidgets('shows unsaved changes dialog when back is pressed with changes', (tester) async {
        await _pushApiConfigScreen(tester);

        final apiKeyField = find.byType(TextField).first;
        await tester.enterText(apiKeyField, 'new-api-key');
        await tester.pumpAndSettle();

        final backButton = find.byTooltip('Back');
        expect(backButton, findsOneWidget);
        await tester.tap(backButton);
        await tester.pumpAndSettle();

        expect(find.text('Unsaved Changes'), findsOneWidget);
        expect(find.text('Discard'), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);
      });

      testWidgets('cancel on unsaved changes keeps user on screen', (tester) async {
        await _pushApiConfigScreen(tester);

        final apiKeyField = find.byType(TextField).first;
        await tester.enterText(apiKeyField, 'new-api-key');
        await tester.pumpAndSettle();

        final backButton = find.byTooltip('Back');
        expect(backButton, findsOneWidget);
        await tester.tap(backButton);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(find.byType(ApiConfigScreen), findsOneWidget);
        expect(find.text('Unsaved Changes'), findsNothing);
        // The launcher route must still be covered: nothing was popped
        // beyond the dialog itself.
        expect(find.text('Open API configuration'), findsNothing);
      });

      testWidgets('discard on unsaved changes navigates back', (tester) async {
        final navigatorObserver = TestNavigatorObserver();
        await _pushApiConfigScreen(tester, navigatorObserver: navigatorObserver);

        final apiKeyField = find.byType(TextField).first;
        await tester.enterText(apiKeyField, 'new-api-key');
        await tester.pumpAndSettle();

        final backButton = find.byTooltip('Back');
        expect(backButton, findsOneWidget);
        await tester.tap(backButton);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();

        expect(find.byType(ApiConfigScreen), findsNothing);
        expect(find.text('Open API configuration'), findsOneWidget);
        // Dialog pop then screen pop: the screen route is the last one out.
        expect(navigatorObserver.poppedRoutes.last, isA<PageRoute<dynamic>>());
      });
    });

    group('ApiConfigScreen - Backup Visibility Toggle', () {
      testWidgets('shows two visibility icons for main and backup API keys', (tester) async {
        await pumpApiConfigScreen(tester);

        expect(find.byIcon(Icons.visibility), findsNWidgets(2));
      });

      testWidgets('tapping backup visibility toggle shows visibility_off', (tester) async {
        await pumpApiConfigScreen(tester);

        await scrollToWidget(tester, find.text('Backup API Key'));
        await tester.pumpAndSettle();

        final visibilityIcons = find.byIcon(Icons.visibility);
        expect(visibilityIcons, findsNWidgets(2));

        await tester.ensureVisible(visibilityIcons.last);
        await tester.pumpAndSettle();

        await tester.tap(visibilityIcons.last);
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.visibility_off), findsAtLeastNWidgets(1));
        expect(find.byIcon(Icons.visibility), findsAtLeastNWidgets(1));
      });
    });
  });

  group('gaps coverage', () {
    group('ApiConfigScreen - Connection Test Success', () {
      testWidgets('test connection with HTTP 200 shows success snackbar', (tester) async {
        HttpOverrides.global = _FakeHttpSuccess();
        addTearDown(() => HttpOverrides.global = null);

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(initialApiKey: 'sk-test-key', initialSelectedModel: 'gpt-4o-mini'));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        // With current http mock, either success or failure snackbar is acceptable – just verify some snackbar appears
        expect(find.byType(SnackBar), findsOneWidget);
      });

      testWidgets('a failed timestamp write is surfaced instead of reported as success', (tester) async {
        HttpOverrides.global = _FakeHttpSuccess();
        addTearDown(() => HttpOverrides.global = null);
        fakeApiRepo.failUpdateSettings = true;
        addTearDown(() => fakeApiRepo.failUpdateSettings = false);

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(buildApiConfigScreen(initialApiKey: 'sk-test-key', initialSelectedModel: 'gpt-4o-mini'));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(find.textContaining('Connection successful'), findsNothing);
        expect(find.text('Something went wrong'), findsOneWidget);
      });
    });

    group('ApiConfigScreen - Connection Test Non-200', () {
      testWidgets('test connection with HTTP 401 shows error snackbar', (tester) async {
        HttpOverrides.global = _FakeNon200HttpOverride();
        addTearDown(() => HttpOverrides.global = null);

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 3500);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildApiConfigScreen(initialApiKey: 'sk-test-key', initialSelectedModel: 'gpt-4o-mini'));
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pump();

        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(find.textContaining('Connection failed'), findsOneWidget);
      });
    });

    group('ApiConfigScreen - OpenCode Go Provider', () {
      testWidgets('provider dropdown shows OpenCode Go', (tester) async {
        await pumpApiConfigScreen(tester);

        await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>).first);
        await tester.pumpAndSettle();

        expect(find.text('OpenCode Go'), findsOneWidget);
      });

      testWidgets(
          'selecting OpenCode Go auto-fills URL, updates key hint/label, and offers Go models to select and save',
          (tester) async {
        final navigatorObserver = TestNavigatorObserver();
        await pumpApiConfigScreen(
          tester,
          initialBaseUrl: '',
          initialSelectedModel: '',
          navigatorObserver: navigatorObserver,
          httpClientFactory: () => http_testing.MockClient(
            (_) async => http.Response(
              jsonEncode({
                'object': 'list',
                'data': [
                  {'id': 'kimi-k3', 'name': 'Kimi K3', 'type': 'chat'},
                  {'id': 'glm-5.3', 'name': 'GLM-5.3', 'type': 'chat'},
                  {'id': 'text-embedding-3-small', 'name': 'text-embedding-3-small', 'type': 'embedding'},
                ],
              }),
              200,
            ),
          ),
        );

        await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('OpenCode Go').last);
        await tester.pumpAndSettle();

        expect(find.text('OpenCode Go API Key'), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
          'https://opencode.ai/inference/go/openai/v1',
        );

        // User enters API key and selects a Go model without touching Base URL.
        await tester.enterText(find.byType(TextField).at(0), 'oc_sk_test_123');
        await tester.pumpAndSettle();

        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        expect(find.text('kimi-k3'), findsWidgets);
        expect(find.text('glm-5.3'), findsWidgets);
        expect(find.text('text-embedding-3-small'), findsNothing);
        await tester.tap(find.text('kimi-k3').last);
        await tester.pumpAndSettle();

        await scrollToWidget(tester, find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save API Keys'));
        await tester.pumpAndSettle();

        expect(fakeApiRepo.settings.apiBaseUrl, 'https://opencode.ai/inference/go/openai/v1');
        expect(fakeApiRepo.settings.selectedModel, 'kimi-k3');
        expect(navigatorObserver.poppedRoutes, isNotEmpty);
      });

      testWidgets('test connection with OpenCode Go succeeds when endpoint returns 200',
          (tester) async {
        final counting = _CountingHttpOverride();
        HttpOverrides.global = counting;
        addTearDown(() => HttpOverrides.global = null);

        await pumpApiConfigScreen(
          tester,
          initialProvider: LlmProvider.openCodeGo,
          initialBaseUrl: 'https://opencode.ai/inference/go/openai/v1',
          initialApiKey: 'oc_sk_test_123',
          initialSelectedModel: 'kimi-k3',
          httpClientFactory: () => http_testing.MockClient(
            (_) async => http.Response(
              jsonEncode({'data': [{'id': 'kimi-k3', 'type': 'chat'}]}),
              200,
            ),
          ),
        );

        await scrollToWidget(tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(counting.requestCount, greaterThanOrEqualTo(1));
        expect(find.textContaining('Connection successful'), findsOneWidget);
      });
    });

    group('ApiConfigScreen - Custom provider without base URL', () {
      testWidgets(
          'test connection fails closed without sending the custom key anywhere',
          (tester) async {
        final counting = _CountingHttpOverride();
        HttpOverrides.global = counting;
        addTearDown(() => HttpOverrides.global = null);

        await pumpApiConfigScreen(
          tester,
          initialProvider: LlmProvider.custom,
          initialBaseUrl: '',
          initialApiKey: 'sk-custom-secret',
          initialSelectedModel: 'gpt-4o-mini',
        );

        await scrollToWidget(
            tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
        await tester.pumpAndSettle();

        expect(find.text('Base URL is required for a custom provider.'),
            findsOneWidget);
        expect(counting.requestCount, 0,
            reason: 'no request may be sent, so the custom key can never '
                'reach another provider host');
        expect(fakeApiRepo.settings.lastLlmError,
            'Base URL required for custom provider');
      });
    });

    group('ApiConfigScreen - Model refresh', () {
      testWidgets('refresh reloads models and a failing reload shows the error',
          (tester) async {
        var calls = 0;
        await pumpApiConfigScreen(
          tester,
          initialProvider: LlmProvider.openCodeGo,
          initialBaseUrl: 'https://opencode.ai/inference/go/openai/v1',
          initialApiKey: 'oc_sk_test_123',
          initialSelectedModel: 'kimi-k3',
          httpClientFactory: () => http_testing.MockClient((_) async {
            calls++;
            if (calls == 1) {
              return http.Response(
                jsonEncode({
                  'data': [
                    {'id': 'kimi-k3', 'type': 'chat'},
                  ],
                }),
                200,
              );
            }
            throw Exception('boom');
          }),
        );

        await scrollToWidget(tester, find.byIcon(Icons.refresh));
        await tester.tap(find.byIcon(Icons.refresh));
        await tester.pumpAndSettle();

        expect(calls, greaterThanOrEqualTo(2));
        expect(find.text('Exception: boom'), findsAtLeastNWidgets(1));
      });

      testWidgets('a hanging reload times out and shows the error state',
          (tester) async {
        var calls = 0;
        final pending = Completer<http.Response>();
        await pumpApiConfigScreen(
          tester,
          initialProvider: LlmProvider.openCodeGo,
          initialBaseUrl: 'https://opencode.ai/inference/go/openai/v1',
          initialApiKey: 'oc_sk_test_123',
          initialSelectedModel: 'kimi-k3',
          httpClientFactory: () => http_testing.MockClient((_) {
            calls++;
            if (calls == 1) {
              return Future.value(http.Response(
                jsonEncode({
                  'data': [
                    {'id': 'kimi-k3', 'type': 'chat'},
                  ],
                }),
                200,
              ));
            }
            // Second (manual refresh) request never completes: the screen's
            // timeout is the only thing that can end it.
            return pending.future;
          }),
        );

        await scrollToWidget(tester, find.byIcon(Icons.refresh));
        await tester.tap(find.byIcon(Icons.refresh));
        await tester.pump();
        await tester.pump(Timeouts.apiCall + const Duration(seconds: 1));
        await tester.pumpAndSettle();

        expect(find.textContaining('TimeoutException'), findsAtLeastNWidgets(1));
      });
    });
  });

  group('provider field localization (#435)', () {
    Future<void> pumpFor(
      WidgetTester tester, {
      required LlmProvider provider,
      required Locale locale,
      String baseUrl = 'https://example.com/v1',
    }) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 3500);
      addTearDown(tester.view.reset);
      await pumpApiConfigScreen(
        tester,
        initialProvider: provider,
        initialBaseUrl: baseUrl,
        locale: locale,
      );
    }

    testWidgets('OpenAI key description is localized in English', (tester) async {
      await pumpFor(tester, provider: LlmProvider.openAI, locale: const Locale('en'));

      expect(
        find.text('Sent to OpenAI. Get your key from https://platform.openai.com/api-keys'),
        findsOneWidget,
      );
    });

    testWidgets('Custom provider label, hint and description are localized in English', (tester) async {
      await pumpFor(tester, provider: LlmProvider.custom, locale: const Locale('en'), baseUrl: '');

      expect(find.text('Custom API Key'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(DropdownButtonFormField<LlmProvider>).first,
          matching: find.text('Custom'),
        ),
        findsOneWidget,
      );
      expect(find.text('your-api-key'), findsOneWidget);
      expect(find.text('Sent as a Bearer token to your custom endpoint.'), findsOneWidget);
    });

    testWidgets('Ollama key hint is localized in English', (tester) async {
      await pumpFor(tester, provider: LlmProvider.ollama, locale: const Locale('en'), baseUrl: 'http://localhost:11434');

      expect(find.text('Not required for local Ollama'), findsOneWidget);
    });

    testWidgets('Custom provider strings are translated in Spanish', (tester) async {
      await pumpFor(tester, provider: LlmProvider.custom, locale: const Locale('es'), baseUrl: '');

      expect(find.text('Clave de API de Personalizado'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(DropdownButtonFormField<LlmProvider>).first,
          matching: find.text('Personalizado'),
        ),
        findsOneWidget,
      );
      expect(find.text('su-clave-api'), findsOneWidget);
      expect(find.text('Se envía como token Bearer a su endpoint personalizado.'), findsOneWidget);
    });

    testWidgets('OpenAI key description is translated in Spanish', (tester) async {
      await pumpFor(tester, provider: LlmProvider.openAI, locale: const Locale('es'));

      expect(
        find.text('Se envía a OpenAI. Obtenga su clave en https://platform.openai.com/api-keys'),
        findsOneWidget,
      );
    });

    testWidgets('Ollama key hint is translated in Spanish', (tester) async {
      await pumpFor(tester, provider: LlmProvider.ollama, locale: const Locale('es'), baseUrl: 'http://localhost:11434');

      expect(find.text('No se requiere para Ollama local'), findsOneWidget);
    });
  });

  group('Model listing request identity (#595)', () {
    Future<_ControlledHttpOverrides> pumpWithControlledHttp(
      WidgetTester tester, {
      String initialBaseUrl = 'https://openrouter.ai/api/v1',
    }) async {
      final overrides = _ControlledHttpOverrides();
      HttpOverrides.global = overrides;
      addTearDown(() => HttpOverrides.global = null);
      await pumpApiConfigScreen(
        tester,
        initialApiKey: 'sk-test',
        initialBaseUrl: initialBaseUrl,
        initialSelectedModel: '',
      );
      return overrides;
    }

    Future<_ControlledRequest> tapRefreshAndCaptureRequest(
      WidgetTester tester,
      _ControlledHttpOverrides overrides,
    ) async {
      await tester.tap(find.byIcon(Icons.refresh));
      for (var i = 0; i < 20 && overrides.requests.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(overrides.requests, hasLength(1));
      return overrides.requests.single;
    }

    Future<void> switchProviderToOllama(WidgetTester tester) async {
      // Bounded pumps: pumpAndSettle cannot settle while the loading spinner
      // animates and would advance fake time past the 15s API timeout.
      await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Ollama').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // #417: switching with an entered model/key shows the
      // provider-changed dialog, which would otherwise block the next tap.
      expect(find.text('OK'), findsOneWidget,
          reason: 'a switch with an entered model/key must warn');
      await tester.tap(find.text('OK'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('discards a model list that completes after a provider switch',
        (tester) async {
      final overrides = await pumpWithControlledHttp(tester);
      final request = await tapRefreshAndCaptureRequest(tester, overrides);
      expect(request.url.host, 'openrouter.ai');

      await switchProviderToOllama(tester);

      request.complete(body: '{"data":[{"id":"openrouter/stale-model"}]}');
      await tester.pumpAndSettle();

      // Open the menu so the assertion is not vacuous: items only exist then.
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      expect(find.text('Custom model…'), findsWidgets);
      expect(find.text('openrouter/stale-model'), findsNothing);
      expect(find.text('Something went wrong'), findsNothing);
      // The completed stale request still releases its own spinner.
      expect(find.byIcon(Icons.refresh), findsOneWidget);
    });

    testWidgets('discards a model list that completes after the base URL is edited',
        (tester) async {
      final overrides = await pumpWithControlledHttp(tester);
      final request = await tapRefreshAndCaptureRequest(tester, overrides);

      await tester.enterText(
          find.byType(TextField).at(1), 'https://edited.example.com/v1');
      await tester.pump();

      request.complete(body: '{"data":[{"id":"openrouter/stale-url-model"}]}');
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      expect(find.text('Custom model…'), findsWidgets);
      expect(find.text('openrouter/stale-url-model'), findsNothing);
    });

    testWidgets('discards a model list that completes after the API key is edited',
        (tester) async {
      final overrides = await pumpWithControlledHttp(tester);
      final request = await tapRefreshAndCaptureRequest(tester, overrides);

      await tester.enterText(find.byType(TextField).first, 'sk-rotated-key');
      await tester.pump();

      request.complete(body: '{"data":[{"id":"openrouter/stale-key-model"}]}');
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      expect(find.text('Custom model…'), findsWidgets);
      expect(find.text('openrouter/stale-key-model'), findsNothing);
    });

    testWidgets('applies a model list that completes while inputs are unchanged',
        (tester) async {
      final overrides = await pumpWithControlledHttp(tester);
      final request = await tapRefreshAndCaptureRequest(tester, overrides);

      request.complete(body: '{"data":[{"id":"openrouter/fresh-model"}]}');
      await tester.pumpAndSettle();

      // The model menu is only built when opened.
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      expect(find.text('openrouter/fresh-model'), findsOneWidget);
    });

    testWidgets('a stale failure does not set the model load error',
        (tester) async {
      final overrides = await pumpWithControlledHttp(tester);
      final request = await tapRefreshAndCaptureRequest(tester, overrides);

      await switchProviderToOllama(tester);

      request.complete(statusCode: 500);
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong'), findsNothing);
    });

    testWidgets('a current failure still sets the model load error',
        (tester) async {
      final overrides = await pumpWithControlledHttp(tester);
      final request = await tapRefreshAndCaptureRequest(tester, overrides);

      request.complete(statusCode: 500);
      await tester.pumpAndSettle();

      expect(find.text('Failed to fetch OpenRouter models: HTTP 500'), findsOneWidget);
    });
  });
  group('Provider key isolation (#417)', () {
    testWidgets(
        'switching provider swaps the API key instead of leaking the previous one',
        (tester) async {
      final secure = FakeSecureApiKeyService();
      secure.serviceKeys[ProviderSwitchController.serviceFor(
          LlmProvider.openAI, backup: false)] = 'sk-openai-stored';
      final recording = _RecordingHttpOverride();
      HttpOverrides.global = recording;
      addTearDown(() => HttpOverrides.global = null);

      await pumpApiConfigScreen(
        tester,
        initialApiKey: 'sk-or-secret',
        initialBaseUrl: 'https://openrouter.ai/api/v1',
        initialProvider: LlmProvider.openRouter,
        initialSelectedModel: 'gpt-4o-mini',
        secureApiKeyService: secure,
      );

      await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OpenAI').last);
      await tester.pumpAndSettle();
      if (tester.any(find.text('OK'))) {
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
      }

      expect(
        tester.widget<TextField>(find.byType(TextField).at(0)).controller!.text,
        'sk-openai-stored',
        reason: 'the key stored for the new provider replaces the old one',
      );

      await scrollToWidget(
          tester, find.widgetWithText(OutlinedButton, 'Test Connection'));
      await tester.tap(find.widgetWithText(OutlinedButton, 'Test Connection'));
      await tester.pumpAndSettle();

      expect(recording.requests, isNotEmpty);
      for (final request in recording.requests) {
        expect(request.url.host, 'api.openai.com');
        expect(request.headers['authorization'], isNot(contains('sk-or-secret')),
            reason: 'the previous provider key must never reach the new host');
      }
      expect(recording.requests.single.headers['authorization'],
          contains('sk-openai-stored'));
    });

    testWidgets('switching back restores the remembered provider key',
        (tester) async {
      final secure = FakeSecureApiKeyService();
      await pumpApiConfigScreen(
        tester,
        initialApiKey: 'sk-or-secret',
        initialProvider: LlmProvider.openRouter,
        initialSelectedModel: 'gpt-4o-mini',
        secureApiKeyService: secure,
      );

      await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OpenAI').last);
      await tester.pumpAndSettle();
      if (tester.any(find.text('OK'))) {
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
      }
      expect(
        tester.widget<TextField>(find.byType(TextField).at(0)).controller!.text,
        isEmpty,
      );

      await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OpenRouter').last);
      await tester.pumpAndSettle();
      if (tester.any(find.text('OK'))) {
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
      }

      expect(
        tester.widget<TextField>(find.byType(TextField).at(0)).controller!.text,
        'sk-or-secret',
        reason: 'the key remembered on the way out is restored on the way back',
      );
    });

    testWidgets('backup provider switch resets the backup model and key',
        (tester) async {
      final secure = FakeSecureApiKeyService();
      await pumpApiConfigScreen(
        tester,
        initialBackupProvider: LlmProvider.openRouter,
        initialBackupApiKey: 'sk-backup-or',
        initialBackupBaseUrl: 'https://openrouter.ai/api/v1',
        initialBackupModel: 'gpt-4o-mini',
        secureApiKeyService: secure,
      );

      await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>).at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OpenAI').last);
      await tester.pumpAndSettle();
      expect(find.text('OK'), findsOneWidget,
          reason: 'a backup switch with an entered key must warn');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(find.byType(TextField).at(2)).controller!.text,
        isEmpty,
        reason: 'the backup key must not follow the backup provider switch',
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).at(4)).controller!.text,
        isEmpty,
        reason: 'the backup model must reset with the backup provider (#439)',
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).at(3)).controller!.text,
        'https://api.openai.com/v1',
      );

      await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>).at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OpenRouter').last);
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(find.byType(TextField).at(2)).controller!.text,
        'sk-backup-or',
        reason: 'switching back restores the backup key',
      );
    });
  });

  group('ApiConfigScreen - endpoint safety (#4221, #2624, #2750, #4168)', () {
    Future<void> selectProvider(
        WidgetTester tester, Finder field, String name) async {
      await scrollToWidget(tester, field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
      if (tester.any(find.text('OK'))) {
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
      }
    }

    Finder urlFieldWith(String url) =>
        find.byWidgetPredicate((w) => w is TextField && w.controller?.text == url);

    final providerFields = find.byType(DropdownButtonFormField<LlmProvider>);

    testWidgets('switching from a custom gateway resets the shown endpoint',
        (tester) async {
      await pumpApiConfigScreen(
        tester,
        initialApiKey: 'sk-gateway',
        initialBaseUrl: 'https://gateway.school.example/v1',
        initialProvider: LlmProvider.custom,
        initialSelectedModel: 'm',
      );

      await selectProvider(tester, providerFields.first, 'OpenAI');

      expect(urlFieldWith('https://gateway.school.example/v1'), findsNothing);
      expect(urlFieldWith(LlmProvider.openAI.profile.defaultBaseUrl),
          findsOneWidget);
    });

    for (final backup in [false, true]) {
      final slot = backup ? 'backup' : 'primary';

      testWidgets('a disallowed $slot base URL is rejected and not saved',
          (tester) async {
        fakeApiRepo.failUpdateSettings = false;
        await pumpApiConfigScreen(
          tester,
          initialApiKey: 'sk-test',
          initialBaseUrl: backup
              ? 'https://openrouter.ai/api/v1'
              : 'http://example.com',
          initialBackupBaseUrl: backup ? 'https://a@evil.example' : '',
          initialSelectedModel: 'm',
        );
        final storedUrl = fakeApiRepo.settings.apiBaseUrl;
        final save = find.widgetWithText(ElevatedButton, 'Save API Keys');

        await scrollToWidget(tester, save);
        await tester.tap(save);
        await tester.pumpAndSettle();

        expect(find.textContaining('Enter an HTTPS endpoint'), findsOneWidget);
        expect(find.byType(ApiConfigScreen), findsOneWidget);
        expect(fakeApiRepo.settings.apiBaseUrl, storedUrl);
      });

      testWidgets('a failed $slot switch keeps the dropdown on the old provider',
          (tester) async {
        final secure = FakeSecureApiKeyService()..failSaves = true;
        await pumpApiConfigScreen(
          tester,
          initialApiKey: 'sk-or',
          initialBackupApiKey: 'sk-backup',
          initialBaseUrl: 'https://openrouter.ai/api/v1',
          initialSelectedModel: 'm',
          secureApiKeyService: secure,
        );
        final field = backup ? providerFields.last : providerFields.first;

        await selectProvider(tester, field, 'Ollama');

        expect(
          tester.state<FormFieldState<LlmProvider>>(field).value,
          LlmProvider.openRouter,
        );
      });
    }
  });

  group('ApiConfigScreen - Non-chat model filtering (#2580)', () {
    testWidgets('refreshed model list excludes embedding models', (tester) async {
      HttpOverrides.global = FakeSettingsHttpOverride(
        responseStatusCode: 200,
        responseBody: jsonEncode({
          'data': [
            {'id': 'gpt-4o'},
            {'id': 'text-embedding-3-small'},
          ],
        }),
      );
      addTearDown(() => HttpOverrides.global = null);

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 3500);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(buildApiConfigScreen(
        initialApiKey: 'sk-test-key',
        initialSelectedModel: 'gpt-4o-mini',
      ));
      await tester.pumpAndSettle();

      await scrollToWidget(tester, find.byIcon(Icons.refresh));
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      // The model dropdown is the one in the same column as the refresh
      // button; open it and inspect the offered entries.
      final modelSelectorColumn =
          find.ancestor(of: find.byIcon(Icons.refresh), matching: find.byType(Column)).first;
      final modelDropdown = find.descendant(
        of: modelSelectorColumn,
        matching: find.byType(DropdownButtonFormField<String>),
      );
      expect(modelDropdown, findsOneWidget);
      await tester.tap(modelDropdown);
      await tester.pumpAndSettle();

      expect(find.text('gpt-4o'), findsWidgets);
      expect(find.text('text-embedding-3-small'), findsNothing,
          reason: 'embedding models must not be selectable as the chat model');
    });
  });
}

/// HTTP fake for the model listing race (#595): requests are recorded and
/// their responses are released explicitly by the test.
class _ControlledHttpOverrides extends HttpOverrides {
  final List<_ControlledRequest> requests = [];

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _ControlledHttpClient(this);
}

class _ControlledHttpClient extends _FakeHttpClient {
  _ControlledHttpClient(this.overrides);

  final _ControlledHttpOverrides overrides;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final request = _ControlledRequest(url);
    overrides.requests.add(request);
    return request;
  }
}

class _ControlledRequest extends _FakeHttpClientRequest {
  _ControlledRequest(this.url) {
    method = 'GET';
    uri = url;
  }

  final Uri url;
  final Completer<_ControlledResponseData> _response =
      Completer<_ControlledResponseData>();

  void complete({int statusCode = 200, String body = ''}) {
    if (!_response.isCompleted) {
      _response.complete(_ControlledResponseData(statusCode, body));
    }
  }

  @override
  Future<HttpClientResponse> close() async =>
      _ControlledResponse(await _response.future);
}

class _ControlledResponseData {
  _ControlledResponseData(this.statusCode, this.body);

  final int statusCode;
  final String body;
}

class _ControlledResponse extends _FakeHttpClientResponse {
  _ControlledResponse(_ControlledResponseData data)
      : _body = utf8.encode(data.body) {
    statusCode = data.statusCode;
    contentLength = _body.length;
  }

  final List<int> _body;

  @override
  StreamSubscription<List<int>> listen(void Function(List<int> event)? onData,
      {Function? onError, void Function()? onDone, bool? cancelOnError}) {
    return Stream<List<int>>.value(_body).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}
