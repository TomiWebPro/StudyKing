// ignore_for_file: discarded_futures, unawaited_futures
import 'package:studyking/core/services/jev_document_service.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/llm_model_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/no_redirect_http_client.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show apiBaseUrlProvider, apiKeyProvider, llmProviderProvider, selectedModelProvider, settingsProvider;
import 'package:studyking/core/providers/llm_providers.dart'
    show
        jevApiKeyProvider,
        backupLlmProviderProvider,
        backupApiKeyProvider,
        backupBaseUrlProvider,
        backupModelProvider,
        llmTaskManagerProvider,
        llmUsageMeterProvider;
import 'package:studyking/core/providers/llm_agent_providers.dart'
    show providerSwitchControllerProvider;
import 'package:studyking/core/providers/secure_api_key_provider.dart';
import 'package:studyking/core/constants/app_api_config.dart';
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/constants/llm_defaults.dart';

class ApiConfigScreen extends ConsumerStatefulWidget {
  const ApiConfigScreen({super.key});

  @override
  ConsumerState<ApiConfigScreen> createState() => _ApiConfigScreenState();
}

class _ApiConfigScreenState extends ConsumerState<ApiConfigScreen> {
  static final Logger _logger = const Logger('ApiConfigScreen');
  final TextEditingController _apiKeyController = TextEditingController();
  final TextEditingController _baseUrlController = TextEditingController();

  final _jevApiKeyController = TextEditingController();
  String _initialJevApiKey = '';
  bool _obscureJevApiKey = true;
  final TextEditingController _backupApiKeyController = TextEditingController();
  final TextEditingController _backupBaseUrlController = TextEditingController();
  final TextEditingController _backupModelController = TextEditingController();

  LlmProvider _selectedProvider = LlmProvider.openRouter;
  LlmProvider _selectedBackupProvider = LlmProvider.openRouter;
  bool _isSaving = false;
  bool _isTesting = false;
  bool _obscureApiKey = true;
  bool _obscureBackupApiKey = true;

  String _initialApiKey = '';
  String _initialBaseUrl = '';
  LlmProvider _initialProvider = LlmProvider.openRouter;
  String _initialBackupApiKey = '';
  String _initialBackupBaseUrl = '';
  String _initialBackupModel = '';
  LlmProvider _initialBackupProvider = LlmProvider.openRouter;
  String _selectedModel = '';
  String _initialSelectedModel = '';
  bool _hasUnsavedChanges = false;
  final GlobalKey<FormFieldState<String>> _modelFieldKey =
      GlobalKey<FormFieldState<String>>();

  List<AiModel> _availableModels = const [];
  bool _isLoadingModels = false;
  String? _modelLoadError;

  /// Monotonic id of the latest model listing request: a completion from an
  /// older request must not touch state owned by a newer one.
  int _modelRequestId = 0;

  static String _providerLabel(LlmProvider provider, AppLocalizations l10n) {
    switch (provider) {
      case LlmProvider.openRouter:
        return 'OpenRouter';
      case LlmProvider.openAI:
        return 'OpenAI';
      case LlmProvider.ollama:
        return 'Ollama';
      case LlmProvider.custom:
        return l10n.providerLabelCustom;
    }
  }

  static String _defaultUrlFor(LlmProvider provider) {
    switch (provider) {
      case LlmProvider.openRouter:
        return ApiConfig.openRouterBaseUrlString;
      case LlmProvider.ollama:
        return ApiConfig.ollamaDefaultUrl;
      case LlmProvider.openAI:
        return ApiConfig.openAIDefaultUrl;
      case LlmProvider.custom:
        return '';
    }
  }

  static String _keyHintFor(LlmProvider provider, AppLocalizations l10n) {
    switch (provider) {
      case LlmProvider.openRouter:
        return 'sk-or-v1-...';
      case LlmProvider.openAI:
        return 'sk-...';
      case LlmProvider.ollama:
        return l10n.localProviderNoKeyHint;
      case LlmProvider.custom:
        return l10n.apiKeyHintCustom;
    }
  }

  String _keyDescriptionFor(LlmProvider provider, AppLocalizations l10n) {
    switch (provider) {
      case LlmProvider.openRouter:
        return l10n.apiKeyDescription;
      case LlmProvider.openAI:
        return l10n.openAiKeyDescription;
      case LlmProvider.ollama:
        return l10n.localProviderNoKeyNeeded('Ollama');
      case LlmProvider.custom:
        return l10n.customEndpointKeyDescription;
    }
  }

  String _urlHintFor(LlmProvider provider) {
    final url = _defaultUrlFor(provider);
    return url.isEmpty ? 'https://your-endpoint/v1' : url;
  }

  String _setupGuideFor(LlmProvider provider, AppLocalizations l10n) {
    switch (provider) {
      case LlmProvider.openRouter:
        return l10n.openRouterSetupGuide;
      case LlmProvider.openAI:
        return l10n.openAiSetupGuide;
      case LlmProvider.ollama:
        return l10n.ollamaSetupGuide;
      case LlmProvider.custom:
        return l10n.apiBaseUrlDescription;
    }
  }

  @override
  void initState() {
    super.initState();
    _loadCurrentValues();
    _apiKeyController.addListener(_onFieldChanged);
    _baseUrlController.addListener(_onFieldChanged);
    _jevApiKeyController.addListener(_onFieldChanged);
    _backupApiKeyController.addListener(_onFieldChanged);
    _backupBaseUrlController.addListener(_onFieldChanged);
    _backupModelController.addListener(_onFieldChanged);
  }

  @override
  void dispose() {
    _apiKeyController.removeListener(_onFieldChanged);
    _baseUrlController.removeListener(_onFieldChanged);
    _jevApiKeyController.removeListener(_onFieldChanged);
    _backupApiKeyController.removeListener(_onFieldChanged);
    _backupBaseUrlController.removeListener(_onFieldChanged);
    _backupModelController.removeListener(_onFieldChanged);
    _apiKeyController.dispose();
    _baseUrlController.dispose();
    _jevApiKeyController.dispose();
    _backupApiKeyController.dispose();
    _backupBaseUrlController.dispose();
    _backupModelController.dispose();
    super.dispose();
  }

  void _onFieldChanged() {
    _updateUnsavedChanges();
  }

  void _updateUnsavedChanges() {
    setState(() {
      _hasUnsavedChanges = _apiKeyController.text != _initialApiKey ||
          _baseUrlController.text != _initialBaseUrl ||
          _selectedProvider != _initialProvider ||
          _selectedModel != _initialSelectedModel ||
          _jevApiKeyController.text != _initialJevApiKey ||
          _backupApiKeyController.text != _initialBackupApiKey ||
          _backupBaseUrlController.text != _initialBackupBaseUrl ||
          _backupModelController.text != _initialBackupModel ||
          _selectedBackupProvider != _initialBackupProvider;
    });
  }

  void _loadCurrentValues() {
    final apiKey = ref.read(apiKeyProvider).reveal();
    final baseUrl = ref.read(apiBaseUrlProvider);
    final provider = ref.read(llmProviderProvider);
    final backupProvider = ref.read(backupLlmProviderProvider);
    final backupApiKey = ref.read(backupApiKeyProvider).reveal();
    final backupBaseUrl = ref.read(backupBaseUrlProvider);
    final backupModel = ref.read(backupModelProvider);
    final model = ref.read(selectedModelProvider);
    setState(() {
      _apiKeyController.text = apiKey;
      _baseUrlController.text = baseUrl;
      _selectedProvider = provider;
      _selectedModel = model;
      _initialApiKey = apiKey;
      _initialBaseUrl = baseUrl;
      _initialProvider = provider;
      _initialSelectedModel = model;
      _selectedBackupProvider = backupProvider;
      _initialJevApiKey = ref.read(jevApiKeyProvider).reveal();
      _jevApiKeyController.text = _initialJevApiKey;
      _backupApiKeyController.text = backupApiKey;
      _backupBaseUrlController.text = backupBaseUrl;
      _backupModelController.text = backupModel;
      _initialBackupProvider = backupProvider;
      _initialBackupApiKey = backupApiKey;
      _initialBackupBaseUrl = backupBaseUrl;
      _initialBackupModel = backupModel;
      _hasUnsavedChanges = false;
    });
  }

  Future<void> _saveKeys() async {
    final l10n = AppLocalizations.of(context)!;
    final errorColor = Theme.of(context).colorScheme.error;
    final successColor = Theme.of(context).colorScheme.primary;
    if (_apiKeyController.text.trim().isEmpty &&
        !LlmConfiguration.isKeylessEndpoint(
            _selectedProvider, _baseUrlController.text.trim())) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.apiKeyCannotBeEmpty),
          backgroundColor: errorColor,
        ),
      );
      return;
    }

    final model = _selectedModel;
    if (model.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.selectModelWarning),
          backgroundColor: errorColor,
        ),
      );
      return;
    }

    // A custom provider has no safe default host: saving it without a
    // base URL would later send its key to another provider's endpoint,
    // so reject the save with a visible error (#985). The backup custom
    // provider is held to the same rule.
    if (_selectedProvider == LlmProvider.custom &&
        _baseUrlController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.customProviderBaseUrlRequired),
          backgroundColor: errorColor,
        ),
      );
      return;
    }
    if (_selectedBackupProvider == LlmProvider.custom &&
        _backupBaseUrlController.text.trim().isEmpty) {
      _logger.w('Save rejected: custom backup provider without base URL');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.customBackupProviderBaseUrlRequired),
          backgroundColor: errorColor,
        ),
      );
      return;
    }

    // Snapshot what this save persists *before* the first await (#1880):
    // completion must not treat edits made while the save was in flight as
    // saved, and must not read `ref` after the route may be gone.
    final apiKey = _apiKeyController.text.trim();
    final baseUrl = _baseUrlController.text.trim();
    final backupApiKey = _backupApiKeyController.text.trim();
    final backupBaseUrl = _backupBaseUrlController.text.trim();
    final backupModel = _backupModelController.text.trim();
    final provider = _selectedProvider;
    final backupProvider = _selectedBackupProvider;
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final secureService = ref.read(secureApiKeyServiceProvider);

    setState(() => _isSaving = true);
    try {
      final jevApiKey = _jevApiKeyController.text.trim();

      void showSaveError() {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.unableToSaveApiConfig),
            backgroundColor: errorColor,
          ),
        );
      }

      // Persist first: the repository writes keys to secure storage and the
      // rest to Hive. Capture the Result: a failure does not throw, so
      // ignoring it made the screen report success and pop even though
      // nothing was persisted (#1373). Only mutate the in-memory providers
      // after every write succeeds, so a persistence failure never leaves
      // providers showing unsaved values.
      final settingsSaved =
          await settingsNotifier.updateSettings(
                SettingsUpdate(
                  apiKey: apiKey,
                  apiBaseUrl: baseUrl,
                  selectedModel: model,
                  llmProviderName: provider.name,
                  backupLlmProviderName: backupProvider.name,
                  backupApiKey: backupApiKey,
                  backupBaseUrl: backupBaseUrl,
                  backupModel: backupModel,
                ),
              );
      if (settingsSaved.isFailure) {
        _logger.w('Failed to save API settings', settingsSaved.error);
        showSaveError();
        return;
      }

      // updateSettings persisted the primary and backup keys to secure
      // storage (Hive record + default service), but the per-provider
      // service-scoped keys are written by the switch controller, and the
      // Jev classifier key lives outside the repository, so both are saved
      // here - still before any in-memory provider is mutated.
      final switchController = ref.read(providerSwitchControllerProvider);
      final apiKeySaved = await switchController.persistKey(
        provider: provider,
        backup: false,
        key: apiKey,
      );
      if (apiKeySaved.isFailure) {
        _logger.w('Failed to save API key', apiKeySaved.error);
        showSaveError();
        return;
      }
      final backupKeySaved = await switchController.persistKey(
        provider: backupProvider,
        backup: true,
        key: backupApiKey,
      );
      if (backupKeySaved.isFailure) {
        _logger.w('Failed to save backup API key', backupKeySaved.error);
        showSaveError();
        return;
      }

      if (jevApiKey != _initialJevApiKey) {
        final saved = await secureService.saveForService(
            JevClassifierDescriptor.credentialService, jevApiKey);
        if (saved.isFailure) {
          _logger.w('Failed to save Jev API key');
          showSaveError();
          return;
        }
        ref.read(jevApiKeyProvider.notifier).state = ApiCredential(jevApiKey);
      }

      // Mirror into the live providers only after every write succeeded, so a
      // failed save cannot leave the UI (or llmServiceProvider) on values that
      // were never persisted.
      ref.read(apiKeyProvider.notifier).state = ApiCredential(apiKey);
      ref.read(apiBaseUrlProvider.notifier).state = baseUrl;
      ref.read(llmProviderProvider.notifier).state = provider;
      ref.read(selectedModelProvider.notifier).state = model;
      ref.read(backupLlmProviderProvider.notifier).state = backupProvider;
      ref.read(backupApiKeyProvider.notifier).state = ApiCredential(backupApiKey);
      ref.read(backupBaseUrlProvider.notifier).state = backupBaseUrl;
      ref.read(backupModelProvider.notifier).state = backupModel;

      // The save outlived its route (#1880): `mounted` stays true during
      // the pop animation, so also require this route to still be current
      // before any ref use, state reset or pop - otherwise the pop below
      // closes the screen underneath.
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.apiKeysSavedSuccessfully),
          backgroundColor: successColor,
        ),
      );

      final savedSnapshotStillCurrent =
          _apiKeyController.text.trim() == apiKey &&
          _baseUrlController.text.trim() == baseUrl &&
          _selectedProvider == provider &&
          _selectedModel == model &&
          _backupApiKeyController.text.trim() == backupApiKey &&
          _backupBaseUrlController.text.trim() == backupBaseUrl &&
          _backupModelController.text.trim() == backupModel &&
          _selectedBackupProvider == backupProvider;

      setState(() {
        _initialApiKey = apiKey;
        _initialBaseUrl = baseUrl;
        _initialProvider = provider;
        _initialSelectedModel = model;
        _initialJevApiKey = jevApiKey;
        _initialBackupApiKey = backupApiKey;
        _initialBackupBaseUrl = backupBaseUrl;
        _initialBackupModel = backupModel;
        _initialBackupProvider = backupProvider;
        // Edits typed during the save stay flagged as unsaved (#1880).
        _hasUnsavedChanges = !savedSnapshotStillCurrent;
      });
      if (savedSnapshotStillCurrent) {
        Navigator.pop(context);
      }
    } catch (e) {
      _logger.w('Failed to save API config', e);
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.unableToSaveApiConfig),
          backgroundColor: errorColor,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  /// Persists the outcome of a connection test so the Settings health tile can
  /// show the real latency or the failure reason instead of always claiming a
  /// 0ms success (#1372). A null [latencyMs]/[error] keeps the previous value.
  Future<void> _recordConnectionTestResult({int? latencyMs, String? error}) async {
    try {
      final result = await ref.read(settingsProvider.notifier).updateSettings(
            SettingsUpdate(
              lastConnectionTestMs: latencyMs,
              lastLlmError: error ?? '',
            ),
          );
      if (result.isFailure) {
        _logger.w('Failed to record connection test result', result.error);
      }
    } catch (e) {
      _logger.w('Failed to record connection test result', e);
    }
  }

  Future<void> _testConnection() async {
    final l10n = AppLocalizations.of(context)!;
    final errorColor = Theme.of(context).colorScheme.error;
    final successColor = Theme.of(context).colorScheme.primary;
    final apiKey = _apiKeyController.text.trim();
    final baseUrl = _baseUrlController.text.trim();

    final provider = _selectedProvider;
    final isOllama = provider == LlmProvider.ollama;
    if (apiKey.isEmpty && !LlmConfiguration.isKeylessEndpoint(provider, baseUrl)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.apiKeyCannotBeEmpty), backgroundColor: errorColor),
      );
      return;
    }
    // Never test a custom provider against another provider's host (#985).
    if (provider == LlmProvider.custom && baseUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.customProviderBaseUrlRequired),
          backgroundColor: errorColor,
        ),
      );
      return;
    }

    // Fail closed (#1543): never send the key to an unvalidated endpoint.
    // A custom provider with no base URL has no safe default host, so it
    // must not fall back to another provider's endpoint.
    final endpoint = (baseUrl.isEmpty ? _defaultUrlFor(provider) : baseUrl)
        .replaceFirst(RegExp(r'/+$'), '');
    if (endpoint.isEmpty ||
        !isAllowedEndpoint(endpoint,
            ollama: isOllama, localService: provider == LlmProvider.custom)) {
      _logger.w('Connection test blocked: disallowed endpoint', endpoint);
      await _recordConnectionTestResult(error: 'Blocked endpoint: $endpoint');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(l10n.secureEndpointRequired),
            backgroundColor: errorColor),
      );
      return;
    }

    setState(() => _isTesting = true);

    // The probe is a real, billable provider call, so it is metered like any
    // other LLM call (#3382): a short-lived task makes it visible in the task
    // portal and a usage record attributes its spend to `connection_test`.
    final taskManager = ref.read(llmTaskManagerProvider);
    final usageMeter = ref.read(llmUsageMeterProvider);
    var taskId = '';

    try {
      final stopwatch = Stopwatch()..start();
      // Effective model computed once so the metered task and the request
      // body agree on what was actually probed (master's inline fallback in
      // the body is subsumed by this).
      final model = _selectedModel.isNotEmpty
          ? _selectedModel
          : defaultModelForProvider(provider);
      taskId = taskManager.createTask(
        feature: 'connection_test',
        modelId: model,
        description: 'Settings connection test (${_providerLabel(provider, l10n)})',
      );
      taskManager.startTask(taskId);
      const probePrompt = 'Reply with exactly: OK';
      // Single-hop client: a validated provider URL must never redirect the
      // request to an unvalidated host (#3692). A 3xx is surfaced below as a
      // failed connection instead of being followed.
      final client = NoRedirectHttpClient(http.Client());
      final http.Response response;
      try {
        final request = http.Request(
          'POST',
          Uri.parse('$endpoint${isOllama ? '/api/chat' : '/chat/completions'}'),
        )
          ..headers.addAll({
            'Content-Type': 'application/json',
            if (!isOllama && apiKey.isNotEmpty)
              'Authorization': '${ApiConfig.bearerAuth}$apiKey',
          })
          ..body = jsonEncode({
            'model': model,
            'messages': [
              {'role': 'user', 'content': probePrompt},
            ],
            if (isOllama) ...{
              'stream': false,
              'options': {'num_predict': 10},
            } else
              'max_tokens': 10,
          });
        final streamed = await client.send(request).timeout(Timeouts.apiCall);
        response = await http.Response.fromStream(streamed)
            .timeout(Timeouts.apiCall);
      } finally {
        client.close();
      }
      stopwatch.stop();

      // Meter the probe before any UI-lifecycle check: a real provider call
      // was made, so its spend must be recorded even if the screen is gone.
      final succeeded = response.statusCode == 200;
      if (succeeded) {
        final probeJson = _probeJson(response.body);
        final inputTokens =
            _probeInputTokens(probeJson) ?? (probePrompt.length ~/ 4);
        final outputTokens = _probeOutputTokens(probeJson) ??
            (_probeContent(probeJson, isOllama: isOllama).length ~/ 4);
        usageMeter.recordUsage(
          id: taskId,
          feature: 'connection_test',
          modelId: model,
          inputTokens: inputTokens,
          outputTokens: outputTokens,
        );
        taskManager.completeTaskWithTokenSplit(
          taskId,
          tokensUsed: inputTokens + outputTokens,
          inputTokens: inputTokens,
          outputTokens: outputTokens,
        );
      } else {
        taskManager.failTask(taskId, 'HTTP ${response.statusCode}');
      }

      if (!mounted) return;

      if (succeeded) {
        // Store the measured latency; '' clears a previous failure so the
        // health tile flips back to the success state.
        await _recordConnectionTestResult(
          latencyMs: stopwatch.elapsedMilliseconds,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.connectionSuccessful(stopwatch.elapsedMilliseconds)),
            backgroundColor: successColor,
          ),
        );
      } else {
        await _recordConnectionTestResult(error: 'HTTP ${response.statusCode}');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.connectionFailed('HTTP ${response.statusCode}')),
            backgroundColor: errorColor,
          ),
        );
      }
    } catch (e) {
      _logger.w('Connection test failed', e);
      if (taskId.isNotEmpty) taskManager.failTask(taskId, e.toString());
      await _recordConnectionTestResult(error: e.toString());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.connectionFailed(l10n.somethingWentWrong)),
          backgroundColor: errorColor,
        ),
      );
    } finally {
      if (mounted) setState(() => _isTesting = false);
    }
  }

  /// Decodes the connection probe's response body, tolerating a non-JSON
  /// body (the probe only needs token estimates in that case).
  Map<String, dynamic>? _probeJson(String body) {
    if (body.isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (e) {
      _logger.w('Connection test body is not JSON; estimating token usage', e);
      return null;
    }
  }

  /// Provider-reported input tokens for the probe, or null when the provider
  /// returned no usage data (the caller then estimates from the prompt).
  int? _probeInputTokens(Map<String, dynamic>? json) {
    final usage = json?['usage'];
    if (usage is Map && usage['prompt_tokens'] is num) {
      return (usage['prompt_tokens'] as num).toInt();
    }
    final ollamaPromptEval = json?['prompt_eval_count'];
    return ollamaPromptEval is num ? ollamaPromptEval.toInt() : null;
  }

  /// Provider-reported output tokens for the probe, or null when the provider
  /// returned no usage data (the caller then estimates from the content).
  int? _probeOutputTokens(Map<String, dynamic>? json) {
    final usage = json?['usage'];
    if (usage is Map && usage['completion_tokens'] is num) {
      return (usage['completion_tokens'] as num).toInt();
    }
    final ollamaEval = json?['eval_count'];
    return ollamaEval is num ? ollamaEval.toInt() : null;
  }

  /// The assistant text of the probe response (OpenAI-compatible or Ollama),
  /// used only to estimate output tokens when the provider reports none.
  String _probeContent(Map<String, dynamic>? json, {required bool isOllama}) {
    if (json == null) return '';
    if (isOllama) {
      final message = json['message'];
      return message is Map ? (message['content'] as String? ?? '') : '';
    }
    final choices = json['choices'];
    if (choices is List && choices.isNotEmpty && choices.first is Map) {
      final message = (choices.first as Map)['message'];
      if (message is Map) return message['content'] as String? ?? '';
    }
    return '';
  }

  Future<void> _loadModels() async {
    final l10n = AppLocalizations.of(context)!;
    // Snapshot the request identity: a slow listing must not be applied to a
    // provider/URL/key the user has since changed.
    final requestProvider = _selectedProvider;
    final requestBaseUrl = _baseUrlController.text.trim();
    final requestApiKey = _apiKeyController.text.trim();
    final requestId = ++_modelRequestId;
    bool isCurrentRequest() =>
        requestId == _modelRequestId &&
        _selectedProvider == requestProvider &&
        _baseUrlController.text.trim() == requestBaseUrl &&
        _apiKeyController.text.trim() == requestApiKey;
    setState(() {
      _isLoadingModels = true;
      _modelLoadError = null;
    });
    try {
      final service = ModelListingService(
        apiKey: requestApiKey,
        baseUrl: requestBaseUrl,
        provider: requestProvider,
      );
      final result =
          await service.fetchAvailableModels().timeout(Timeouts.apiCall);
      if (!mounted || !isCurrentRequest()) return;
      if (result.isFailure) {
        setState(() => _modelLoadError = l10n.somethingWentWrong);
        return;
      }
      final models = List<AiModel>.from(
        (result.data ?? const <AiModel>[]).where((m) => m.isChatCapable),
      )
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      // Teach the single pricing table the catalog prices of the listing we
      // just fetched (and remember them for the next launch), so usage of a
      // configured model is recorded at its real rate instead of the meter's
      // default fallback (#393).
      await learnCatalogPricing(models);
      if (!mounted || !isCurrentRequest()) return;
      setState(() => _availableModels = models);
    } catch (e) {
      _logger.w('Failed to load models', e);
      if (mounted && isCurrentRequest()) {
        setState(() => _modelLoadError = l10n.somethingWentWrong);
      }
    } finally {
      // Only the latest request owns the spinner: clearing it from a stale
      // completion would hide a newer in-flight load.
      if (mounted && requestId == _modelRequestId) {
        setState(() => _isLoadingModels = false);
      }
    }
  }

  Future<void> _showCustomModelDialog() async {
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => _CustomModelDialog(initialValue: _selectedModel),
    );
    if (!mounted) return;
    if (value == null || value.isEmpty) {
      // Cancelled (or accepted empty): drop the transient '__custom__'
      // selection so the dropdown shows the still-active model again.
      _modelFieldKey.currentState?.reset();
      return;
    }
    final previous = _selectedModel;
    setState(() => _selectedModel = value);
    _updateUnsavedChanges();
    if (value == previous) {
      // initialValue did not change, so DropdownButtonFormField will not
      // refresh itself from the widget; reset it to the same selection.
      _modelFieldKey.currentState?.reset();
    }
  }

  Future<bool> _onWillPop() async {
    if (!_hasUnsavedChanges) return true;
    final l10n = AppLocalizations.of(context)!;
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.unsavedChanges),
        content: Text(l10n.unsavedChangesDescription),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () {
              ref.read(apiKeyProvider.notifier).state =
                  ApiCredential(_initialApiKey);
              ref.read(llmProviderProvider.notifier).state = _initialProvider;
              ref.read(selectedModelProvider.notifier).state = _initialSelectedModel;
              ref.read(apiBaseUrlProvider.notifier).state = _initialBaseUrl;
              ref.read(backupLlmProviderProvider.notifier).state =
                  _initialBackupProvider;
              ref.read(backupApiKeyProvider.notifier).state =
                  ApiCredential(_initialBackupApiKey);
              ref.read(backupBaseUrlProvider.notifier).state =
                  _initialBackupBaseUrl;
              ref.read(backupModelProvider.notifier).state =
                  _initialBackupModel;
              Navigator.pop(ctx, true);
            },
            child: Text(l10n.discard),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return PopScope(
      canPop: !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final shouldPop = await _onWillPop();
        if (shouldPop && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
      appBar: AppBar(title: Text(l10n.apiConfiguration)),
      body: SingleChildScrollView(
        padding: ResponsiveUtils.screenPadding(context),
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                l10n.configureApiKeys,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: AppWeight.emphasis,
                ),
              ),
            ),
            Text(
              l10n.apiConfigDescription,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            _buildProviderSection(),
            const SizedBox(height: 16),
            _buildApiSection(
              title: l10n.apiKeyForProvider(_providerLabel(_selectedProvider, l10n)),
              controller: _apiKeyController,
              hint: _keyHintFor(_selectedProvider, l10n),
              description: _keyDescriptionFor(_selectedProvider, l10n),
              obscureText: _obscureApiKey,
              onToggleVisibility: () => setState(() {
                _obscureApiKey = !_obscureApiKey;
              }),
            ),
            const SizedBox(height: 16),
            _buildApiSection(
              title: l10n.apiBaseUrl,
              controller: _baseUrlController,
              hint: _urlHintFor(_selectedProvider),
              description: l10n.apiBaseUrlDescription,
            ),
            const SizedBox(height: 16),
            _buildModelSelector(l10n),
            const Divider(height: 48),
            Semantics(
              header: true,
              child: Text(
                l10n.backupProvider,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: AppWeight.emphasis,
                ),
              ),
            ),
            Text(
              l10n.backupProviderDescription,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            _buildBackupProviderSection(),
            const SizedBox(height: 16),
            _buildApiSection(
              title: l10n.backupApiKey,
              controller: _backupApiKeyController,
              hint: _keyHintFor(_selectedBackupProvider, l10n),
              description: l10n.backupApiKeyDescription,
              obscureText: _obscureBackupApiKey,
              onToggleVisibility: () => setState(() {
                _obscureBackupApiKey = !_obscureBackupApiKey;
              }),
            ),
            const SizedBox(height: 16),
            _buildApiSection(
              title: l10n.backupBaseUrl,
              controller: _backupBaseUrlController,
              hint: _urlHintFor(_selectedBackupProvider),
              description: l10n.apiBaseUrlDescription,
            ),
            const SizedBox(height: 16),
            _buildApiSection(
              title: l10n.backupModel,
              controller: _backupModelController,
              hint: l10n.backupModelHint,
              description: l10n.backupModelDescription,
            ),
            const Divider(height: 32),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(l10n.jevTopicClassification),
              initiallyExpanded: _initialJevApiKey.isNotEmpty,
              children: [
                _buildApiSection(
                  title: l10n.jevApiKey,
                  controller: _jevApiKeyController,
                  hint: 'TypeSafe',
                  description: l10n.jevApiKeyDescription,
                  obscureText: _obscureJevApiKey,
                  onToggleVisibility: () => setState(() {
                    _obscureJevApiKey = !_obscureJevApiKey;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _isSaving ? null : _saveKeys,
                icon: _isSaving
                    ? ResponsiveUtils.loaderInTouchTarget()
                    : const Icon(Icons.save),
                label: Text(l10n.saveApiKeys),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _isTesting ? null : _testConnection,
                icon: _isTesting
                    ? ResponsiveUtils.loaderInTouchTarget()
                    : const Icon(Icons.wifi_tethering),
                label: Text(_isTesting ? l10n.testing : l10n.testConnection),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildApiSection({
    required String title,
    required TextEditingController controller,
    required String hint,
    required String description,
    bool obscureText = false,
    VoidCallback? onToggleVisibility,
  }) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final hintStyle = theme.textTheme.bodyLarge?.copyWith(
      color: theme.inputDecorationTheme.hintStyle?.color ??
          theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: AppWeight.emphasis,
            ),
          ),
        ),
        const SizedBox(height: 8),
        // The heading above is a separate node, so the field itself carries
        // the accessible name; the example hint stays visual only (#2710).
        Semantics(
          label: title,
          child: TextField(
            controller: controller,
            obscureText: obscureText,
            decoration: InputDecoration(
              hint: ExcludeSemantics(
                child: Text(hint, style: hintStyle),
              ),
              border: const OutlineInputBorder(),
              suffixIcon: onToggleVisibility == null
                  ? null
                  : IconButton(
                      icon: Icon(
                        obscureText ? Icons.visibility : Icons.visibility_off,
                      ),
                      tooltip: l10n.toggleVisibility,
                      onPressed: onToggleVisibility,
                    ),
            ),
            textInputAction: TextInputAction.next,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          description,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _buildProviderSection() {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final providerDropdown = safeDropdown<LlmProvider>(
      items: LlmProvider.values.map((provider) {
        final label = _providerLabel(provider, l10n);
        return DropdownMenuItem(
          value: provider,
          child: Row(
            children: [
              Text(label),
              if (provider == LlmProvider.openRouter) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: AppRadius.circularXs,
                  ),
                  child: Text(
                    l10n.recommended,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontSize: 9,
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      }),
      current: _selectedProvider,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  l10n.aiProvider,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: AppWeight.emphasis,
                  ),
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: AppRadius.circularSm,
              ),
              child: Text(
                l10n.recommended,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                  fontWeight: AppWeight.emphasis,
                  fontSize: 10,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Semantics(
          label: l10n.aiProvider,
          child: DropdownButtonFormField<LlmProvider>(
            initialValue: providerDropdown.value,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
            ),
            items: providerDropdown.items,
            onChanged: (value) async {
              if (value == null || value == _selectedProvider) return;

              // One controller owns the provider-scoped state (#417): the
              // outgoing provider's key is remembered, the incoming provider's
              // key is restored, and the model/endpoint reset with the switch.
              final previousProvider = _selectedProvider;
              final hadModelOrKey =
                  _selectedModel.isNotEmpty || _apiKeyController.text.trim().isNotEmpty;
              final switched = await ref
                  .read(providerSwitchControllerProvider)
                  .switchProvider(
                    from: previousProvider,
                    to: value,
                    backup: false,
                    currentKey: _apiKeyController.text,
                    currentBaseUrl: _baseUrlController.text,
                    currentModel: _selectedModel,
                  );
              if (!mounted) return;
              if (switched.isFailure) {
                _logger.w('Failed to rotate the provider key', switched.error);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(AppLocalizations.of(context)!
                        .unableToSaveApiConfig),
                    backgroundColor: Theme.of(context).colorScheme.error,
                  ),
                );
                return;
              }
              final resolved = switched.data!;

              setState(() {
                _selectedProvider = value;
                _selectedModel = resolved.model;
                _apiKeyController.text = resolved.apiKey;
                _baseUrlController.text = resolved.baseUrl;
                _availableModels = const [];
              });
              _updateUnsavedChanges();

              if (hadModelOrKey) {
                showDialog(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(l10n.providerChangedTitle),
                    content: Text(l10n.providerChangedBody),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(l10n.ok),
                      ),
                    ],
                  ),
                );
              }
            },
          ),
        ),
        const SizedBox(height: 8),
        _buildProviderSetupGuide(l10n, theme),
        const SizedBox(height: 4),
        Text(
          l10n.apiBaseUrlDescription,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _buildProviderSetupGuide(AppLocalizations l10n, ThemeData theme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: AppRadius.circularSm,
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.help_outline, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.providerSetupGuide(_providerLabel(_selectedProvider, l10n)),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: AppWeight.title,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _setupGuideFor(_selectedProvider, l10n),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModelSelector(AppLocalizations l10n) {
    final theme = Theme.of(context);
    final current = _selectedModel;
    final ids = <String>{
      if (current.isNotEmpty) current,
      ..._availableModels.map((m) => m.id),
    }.toList();
    final modelDropdown = safeDropdown<String>(
      items: [
        ...ids.map((id) => DropdownMenuItem(
              value: id,
              child: Text(id, overflow: TextOverflow.ellipsis),
            )),
        DropdownMenuItem(
          value: '__custom__',
          child: Text(l10n.customModelEllipsis),
        ),
      ],
      current: current,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  l10n.aiModel,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: AppWeight.emphasis,
                  ),
                ),
              ),
            ),
            if (_isLoadingModels)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: LoadingIndicator(strokeWidth: 2),
                ),
              )
            else
              IconButton(
                icon: const Icon(Icons.refresh, size: 20),
                tooltip: l10n.refreshModels,
                onPressed: _loadModels,
              ),
          ],
        ),
        const SizedBox(height: 8),
        Semantics(
          label: l10n.aiModel,
          child: DropdownButtonFormField<String>(
            key: _modelFieldKey,
            initialValue: modelDropdown.value,
            isExpanded: true,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
            ),
            hint: Text(l10n.enterModelId),
            items: modelDropdown.items,
            onChanged: (value) {
              if (value == null) return;
              if (value == '__custom__') {
                _showCustomModelDialog();
                return;
              }
              setState(() => _selectedModel = value);
              _updateUnsavedChanges();
            },
          ),
        ),
        if (_modelLoadError != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _modelLoadError!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildBackupProviderSection() {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final backupProviderDropdown = safeDropdown<LlmProvider>(
      items: LlmProvider.values.map((provider) {
        final label = _providerLabel(provider, l10n);
        return DropdownMenuItem(
          value: provider,
          child: Text(label),
        );
      }),
      current: _selectedBackupProvider,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            l10n.backupProvider,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: AppWeight.emphasis,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Semantics(
          label: l10n.backupProvider,
          child: DropdownButtonFormField<LlmProvider>(
            initialValue: backupProviderDropdown.value,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
            ),
            items: backupProviderDropdown.items,
            onChanged: (value) async {
              if (value == null || value == _selectedBackupProvider) return;

              // One controller owns the provider-scoped state (#417): the
              // outgoing provider's key is remembered and the incoming one is
              // restored; the model and endpoint reset with the switch.
              final hadModelOrKey = _backupModelController.text.isNotEmpty ||
                  _backupApiKeyController.text.trim().isNotEmpty;
              final switched = await ref
                  .read(providerSwitchControllerProvider)
                  .switchProvider(
                    from: _selectedBackupProvider,
                    to: value,
                    backup: true,
                    currentKey: _backupApiKeyController.text,
                    currentBaseUrl: _backupBaseUrlController.text,
                    currentModel: _backupModelController.text,
                  );
              if (!mounted) return;
              if (switched.isFailure) {
                _logger.w('Failed to rotate the backup provider key',
                    switched.error);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(AppLocalizations.of(context)!
                        .unableToSaveApiConfig),
                    backgroundColor: Theme.of(context).colorScheme.error,
                  ),
                );
                return;
              }
              final resolved = switched.data!;
              setState(() {
                _selectedBackupProvider = value;
                // Backup provider switch owns the whole backup slot (#439,
                // #417): the previous provider's key is remembered and the
                // model resets with the key instead of reusing incompatible ids.
                _backupModelController.text = resolved.model;
                _backupApiKeyController.text = resolved.apiKey;
                _backupBaseUrlController.text = resolved.baseUrl;
              });
              _updateUnsavedChanges();

              // Mirror the primary section (#439): warn when a previously
              // entered model or key was replaced by the switch.
              if (hadModelOrKey) {
                unawaited(showDialog(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(l10n.providerChangedTitle),
                    content: Text(l10n.providerChangedBody),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(l10n.ok),
                      ),
                    ],
                  ),
                ));
              }
            },
          ),
        ),
        const SizedBox(height: 8),
        _buildBackupSetupGuide(l10n, theme),
        const SizedBox(height: 4),
        Text(
          l10n.backupProviderDescription,
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _buildBackupSetupGuide(AppLocalizations l10n, ThemeData theme) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: AppRadius.circularSm,
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.help_outline, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.providerSetupGuide(_providerLabel(_selectedBackupProvider, l10n)),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: AppWeight.title,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _setupGuideFor(_selectedBackupProvider, l10n),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Edits the custom model id.
///
/// Owns its [TextEditingController] so it is disposed with the dialog route
/// instead of right after `showDialog` returns, which would use it after
/// disposal while the route is still animating out.
class _CustomModelDialog extends StatefulWidget {
  const _CustomModelDialog({required this.initialValue});

  final String initialValue;

  @override
  State<_CustomModelDialog> createState() => _CustomModelDialogState();
}

class _CustomModelDialogState extends State<_CustomModelDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.aiModel),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: l10n.enterModelId,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (v) => Navigator.pop(context, v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: Text(l10n.ok),
        ),
      ],
    );
  }
}
