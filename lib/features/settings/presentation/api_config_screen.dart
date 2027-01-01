// ignore_for_file: discarded_futures, unawaited_futures
import 'package:studyking/core/services/jev_document_service.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/llm_model_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show apiBaseUrlProvider, apiKeyProvider, llmProviderProvider, selectedModelProvider, settingsProvider;
import 'package:studyking/core/providers/llm_providers.dart'
    show
        availableModelsProvider,
        jevApiKeyProvider,
        backupLlmProviderProvider,
        backupApiKeyProvider,
        backupBaseUrlProvider,
        backupModelProvider,
        llmHttpClientFactoryProvider,
        llmTaskManagerProvider,
        llmUsageMeterProvider;
import 'package:studyking/core/providers/llm_agent_providers.dart'
    show providerSwitchControllerProvider;
import 'package:studyking/core/providers/secure_api_key_provider.dart';
import 'package:studyking/core/constants/timeouts.dart';

/// Why loading the model list failed, so the UI can show an actionable
/// message instead of collapsing every failure into a generic one (#1491).
enum ModelLoadErrorKind { baseUrlRequired, insecureEndpoint, unknown }

ModelLoadErrorKind classifyModelLoadError(String? error) {
  switch (error) {
    case ModelListingService.baseUrlRequiredError:
      return ModelLoadErrorKind.baseUrlRequired;
    case ModelListingService.insecureEndpointError:
      return ModelLoadErrorKind.insecureEndpoint;
    default:
      return ModelLoadErrorKind.unknown;
  }
}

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
  final _providerFieldKey = GlobalKey<FormFieldState<LlmProvider>>();
  final _backupProviderFieldKey = GlobalKey<FormFieldState<LlmProvider>>();

  List<AiModel> _availableModels = const [];
  bool _isLoadingModels = false;
  String? _modelLoadError;
  http.Client? _modelsHttpClient;

  /// Monotonic id of the latest model listing request: a completion from an
  /// older request must not touch state owned by a newer one.
  int _modelRequestId = 0;

  bool _isSavableBaseUrl(LlmProvider provider, String url) =>
      url.isEmpty ||
      provider.profile
          .isEndpointAllowed(provider.profile.normalizeBaseUrl(url));

  String _urlHintFor(LlmProvider provider) {
    final url = provider.profile.defaultBaseUrl;
    return url.isEmpty ? 'https://your-endpoint/v1' : url;
  }

  @override
  void initState() {
    super.initState();
    _loadCurrentValues();
    if (_selectedProvider.profile.autoLoadModelsOnSelect) {
      unawaited(_loadModels(silent: true));
    }
    _apiKeyController.addListener(_onFieldChanged);
    _baseUrlController.addListener(_onFieldChanged);
    _jevApiKeyController.addListener(_onFieldChanged);
    _backupApiKeyController.addListener(_onFieldChanged);
    _backupBaseUrlController.addListener(_onFieldChanged);
    _backupModelController.addListener(_onFieldChanged);
  }

  @override
  void dispose() {
    _modelsHttpClient?.close();
    _modelsHttpClient = null;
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

    // Never persist an endpoint the runtime would refuse (#2624, #2750): an
    // empty field means "use the provider default".
    if (!_isSavableBaseUrl(_selectedProvider, _baseUrlController.text.trim()) ||
        !_isSavableBaseUrl(
            _selectedBackupProvider, _backupBaseUrlController.text.trim())) {
      _logger.w('Save rejected: disallowed provider base URL');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.secureEndpointRequired),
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
      // providers showing unsaved values. An empty key field means "nothing
      // entered", not "delete the stored key" (#1490): saving with a
      // keyless provider selected must not erase the stored cloud key, so
      // empty keys are passed as null (no touch) and skipped below.
      final settingsSaved =
          await settingsNotifier.updateSettings(
                SettingsUpdate(
                  apiKey: apiKey.isEmpty ? null : apiKey,
                  apiBaseUrl: baseUrl,
                  selectedModel: model,
                  llmProviderName: provider.name,
                  backupLlmProviderName: backupProvider.name,
                  backupApiKey: backupApiKey.isEmpty ? null : backupApiKey,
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
      // here - still before any in-memory provider is mutated. Empty keys
      // are skipped (#1490): persistKey would write the empty string,
      // which deletes the stored credential.
      final switchController = ref.read(providerSwitchControllerProvider);
      if (apiKey.isNotEmpty) {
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
      }
      if (backupApiKey.isNotEmpty) {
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
      // were never persisted. Empty key fields leave the live credential
      // untouched (#1490).
      if (apiKey.isNotEmpty) {
        ref.read(apiKeyProvider.notifier).state = ApiCredential(apiKey);
      }
      ref.read(apiBaseUrlProvider.notifier).state = baseUrl;
      ref.read(llmProviderProvider.notifier).state = provider;
      ref.read(selectedModelProvider.notifier).state = model;
      ref.read(backupLlmProviderProvider.notifier).state = backupProvider;
      if (backupApiKey.isNotEmpty) {
        ref.read(backupApiKeyProvider.notifier).state =
            ApiCredential(backupApiKey);
      }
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
  /// Returns whether the outcome was persisted. Callers on the success
  /// path must not report a successful connection when the persist
  /// failed, or the student is told the connection works while the
  /// health tile still shows the previous state (#1699).
  Future<bool> _recordConnectionTestResult({int? latencyMs, String? error}) async {
    try {
      final result = await ref.read(settingsProvider.notifier).updateSettings(
            SettingsUpdate(
              lastConnectionTestMs: latencyMs,
              lastLlmError: error ?? '',
            ),
          );
      if (result.isFailure) {
        _logger.w('Failed to record connection test result', result.error);
        return false;
      }
      return true;
    } catch (e) {
      _logger.w('Failed to record connection test result', e);
      return false;
    }
  }

  Future<void> _testConnection() async {
    final l10n = AppLocalizations.of(context)!;
    final errorColor = Theme.of(context).colorScheme.error;
    final successColor = Theme.of(context).colorScheme.primary;
    final apiKey = _apiKeyController.text.trim();
    final baseUrl = _baseUrlController.text.trim();

    final provider = _selectedProvider;
    final profile = provider.profile;
    if (apiKey.isEmpty && !LlmConfiguration.isKeylessEndpoint(provider, baseUrl)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.apiKeyCannotBeEmpty), backgroundColor: errorColor),
      );
      return;
    }
    // Never test a custom provider against another provider's host (#985).
    if (provider == LlmProvider.custom && baseUrl.isEmpty) {
      await _recordConnectionTestResult(
          error: 'Base URL required for custom provider');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.customProviderBaseUrlRequired),
          backgroundColor: errorColor,
        ),
      );
      return;
    }

    // Fail closed (#1543): never send the key to an unvalidated endpoint.
    // The provider profile resolves the default host; a custom provider
    // without a base URL was already rejected above.
    final endpoint = baseUrl.isEmpty
        ? profile.defaultBaseUrl
        : profile.normalizeBaseUrl(baseUrl);
    if (endpoint.isEmpty || !profile.isEndpointAllowed(endpoint)) {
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

    // The probe goes through LlmService so the API key never travels through
    // a raw HTTP call in the UI layer: the service applies the shared
    // endpoint guard before building the request (#205). The service also
    // meters the billable probe as a `connection_test` task (#3382).
    final service = LlmService(
      config: LlmConfiguration(
        provider: provider,
        apiKey: apiKey,
        baseUrl: baseUrl,
        model: _selectedModel,
      ),
      taskManager: ref.read(llmTaskManagerProvider),
      usageMeter: ref.read(llmUsageMeterProvider),
    );
    try {
      final result = await service.testConnection();

      if (!mounted) return;
      if (result.isSuccess) {
        final latencyMs = result.data!;
        // Store the measured latency; '' clears a previous failure so the
        // health tile flips back to the success state.
        final persisted =
            await _recordConnectionTestResult(latencyMs: latencyMs);
        if (!mounted) return;
        if (!persisted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.somethingWentWrong),
              backgroundColor: errorColor,
            ),
          );
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.connectionSuccessful(latencyMs)),
            backgroundColor: successColor,
          ),
        );
      } else {
        final error = result.error ?? l10n.somethingWentWrong;
        await _recordConnectionTestResult(error: error);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.connectionFailed(error)),
            backgroundColor: errorColor,
          ),
        );
      }
    } finally {
      service.dispose();
      if (mounted) setState(() => _isTesting = false);
    }
  }

  Future<void> _loadModels({bool silent = false}) async {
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
    if (!silent) {
      setState(() {
        _isLoadingModels = true;
        _modelLoadError = null;
      });
    }
    _modelsHttpClient?.close();
    final client = ref.read(llmHttpClientFactoryProvider)();
    _modelsHttpClient = client;
    ModelListingService? service;
    try {
      service = ModelListingService(
        apiKey: requestApiKey,
        baseUrl: requestBaseUrl,
        httpClient: client,
        provider: requestProvider,
      );
      final fetchFuture = service.fetchAvailableModels();
      final result = silent
          ? await fetchFuture
          : await fetchFuture.timeout(Timeouts.apiCall);
      if (!mounted || !isCurrentRequest()) return;
      if (result.isFailure) {
        final kind = classifyModelLoadError(result.error);
        // Keep the underlying reason in the logs: the UI text is localized,
        // the raw error is what makes a failure diagnosable (#1491).
        _logger.w('Failed to load models (${kind.name}): ${result.error}');
        if (!silent && mounted) {
          setState(() {
            _modelLoadError = switch (kind) {
              ModelLoadErrorKind.baseUrlRequired =>
                AppLocalizations.of(context)!.modelsBaseUrlRequired,
              ModelLoadErrorKind.insecureEndpoint =>
                AppLocalizations.of(context)!.modelsInsecureEndpoint,
              ModelLoadErrorKind.unknown => _modelLoadErrorMessage(
                AppLocalizations.of(context)!, result.error),
            };
          });
        }
        return;
      }
      final models = List<AiModel>.from(
        result.data!.where((m) => m.isChatCapable),
      )
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      ref.read(availableModelsProvider.notifier).state = models;
      // Teach the single pricing table the catalog prices of the listing we
      // just fetched (and remember them for the next launch), so usage of a
      // configured model is recorded at its real rate instead of the meter's
      // default fallback (#393).
      await learnCatalogPricing(models);
      if (!mounted || !isCurrentRequest()) return;
      setState(() {
        _availableModels = models;
        _modelLoadError = null;
      });
    } catch (e) {
      _logger.w('Failed to load models', e);
      if (mounted && !silent && isCurrentRequest()) {
        setState(() =>
            _modelLoadError = AppLocalizations.of(context)!.somethingWentWrong);
      }
    } finally {
      // Also runs on the timeout path, where the request was abandoned while
      // still in flight: closing the client aborts it (#1421).
      service?.dispose();
      if (identical(_modelsHttpClient, client)) {
        _modelsHttpClient = null;
      }
      client.close();
      // Only the latest request owns the spinner: clearing it from a stale
      // completion would hide a newer in-flight load.
      if (mounted && requestId == _modelRequestId) {
        if (!silent) setState(() => _isLoadingModels = false);
      }
    }
  }

  /// Turns a model-listing failure into a user-facing message: the service's
  /// specific reason is shown so the user can fix it, with the generic string
  /// only as a fallback (#1379). The provider-endpoint failure is mapped to
  /// its localized explanation.
  static String _modelLoadErrorMessage(AppLocalizations l10n, String? error) {
    if (error == null || error.isEmpty) return l10n.somethingWentWrong;
    if (error.contains('Insecure or invalid provider endpoint')) {
      return l10n.secureEndpointRequired;
    }
    return error;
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
      appBar: AppBar(title: N77Head(l10n.apiConfiguration)),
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
              title: l10n.apiKeyForProvider(_selectedProvider.profile.displayName(l10n)),
              controller: _apiKeyController,
              hint: _selectedProvider.profile.apiKeyHint(l10n),
              description: _selectedProvider.profile.keyDescription(l10n),
              obscureText: _obscureApiKey,
              isSecret: true,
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
              hint: _selectedBackupProvider.profile.apiKeyHint(l10n),
              description: l10n.backupApiKeyDescription,
              obscureText: _obscureBackupApiKey,
              isSecret: true,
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
    bool isSecret = false,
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
            // Secret fields must never feed the keyboard's suggestion strip
            // or its personalized-learning model, whether the key is
            // obscured or revealed (#1878).
            keyboardType: isSecret ? TextInputType.visiblePassword : null,
            autocorrect: !isSecret,
            enableSuggestions: !isSecret,
            enableIMEPersonalizedLearning: !isSecret,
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
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontWeight: AppWeight.medium,
          ),
        ),
      ],
    );
  }

  Widget _buildProviderSection() {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final providerDropdown = safeDropdown<LlmProvider>(
      items: LlmProvider.values.map((provider) {
        final profile = provider.profile;
        return DropdownMenuItem(
          value: provider,
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(profile.displayName(l10n)),
              if (profile.isRecommended)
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
            key: _providerFieldKey,
            initialValue: providerDropdown.value,
            // Allow the recommendation badge to wrap at large text scales
            // in both the closed field and the open menu.
            isExpanded: true,
            isDense: false,
            itemHeight: null,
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
                // The field already shows the tapped provider; put the one
                // Save will persist back (#4168).
                _providerFieldKey.currentState?.reset();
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
                _modelLoadError = null;
              });
              _updateUnsavedChanges();
              if (value.profile.autoLoadModelsOnSelect) {
                unawaited(_loadModels(silent: true));
              }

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
                  l10n.providerSetupGuide(_selectedProvider.profile.displayName(l10n)),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: AppWeight.title,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _selectedProvider.profile.setupGuide(l10n),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: AppWeight.medium,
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
    final fallbackModels = _availableModels.isEmpty
        ? _selectedProvider.profile.curatedModels
        : const <String>[];
    final ids = <String>{
      if (current.isNotEmpty) current,
      ..._availableModels.map((m) => m.id),
      ...fallbackModels,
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
        return DropdownMenuItem(
          value: provider,
          child: Text(provider.profile.displayName(l10n)),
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
            key: _backupProviderFieldKey,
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
                _backupProviderFieldKey.currentState?.reset();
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
                  l10n.providerSetupGuide(_selectedBackupProvider.profile.displayName(l10n)),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: AppWeight.title,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _selectedBackupProvider.profile.setupGuide(l10n),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: AppWeight.medium,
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
