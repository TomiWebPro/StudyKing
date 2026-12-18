// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async' show unawaited;
import 'package:studyking/core/services/jev_document_service.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/services/llm/llm_model_service.dart';
import 'package:studyking/core/services/llm/llm_provider_profile.dart';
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
        llmHttpClientFactoryProvider;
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

  List<AiModel> _availableModels = const [];
  bool _isLoadingModels = false;
  String? _modelLoadError;
  http.Client? _modelsHttpClient;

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
        _selectedProvider.profile.requiresApiKey) {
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

    setState(() => _isSaving = true);
    try {
      final apiKey = _apiKeyController.text.trim();
      final baseUrl = _baseUrlController.text.trim();
      final jevApiKey = _jevApiKeyController.text.trim();
      final backupApiKey = _backupApiKeyController.text.trim();
      final backupBaseUrl = _backupBaseUrlController.text.trim();
      final backupModel = _backupModelController.text.trim();

      void showSaveError() {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.unableToSaveApiConfig),
            backgroundColor: errorColor,
          ),
        );
      }

      // Capture each Result: a failure does not throw, so ignoring them made
      // the screen report success and pop even though nothing was persisted
      // (#1373).
      final settingsSaved =
          await ref.read(settingsProvider.notifier).updateSettings(
                SettingsUpdate(
                  apiKey: apiKey,
                  apiBaseUrl: baseUrl,
                  selectedModel: model,
                  backupLlmProviderName: _selectedBackupProvider.name,
                  backupApiKey: backupApiKey,
                  backupBaseUrl: backupBaseUrl,
                  backupModel: backupModel,
                ),
                llmProvider: _selectedProvider,
              );
      if (settingsSaved.isFailure) {
        _logger.w('Failed to save API settings', settingsSaved.error);
        showSaveError();
        return;
      }

      final secureService = ref.read(secureApiKeyServiceProvider);
      final apiKeySaved = await secureService.saveApiKey(apiKey);
      if (apiKeySaved.isFailure) {
        _logger.w('Failed to save API key', apiKeySaved.error);
        showSaveError();
        return;
      }
      final backupKeySaved =
          await secureService.saveBackupApiKey(backupApiKey);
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
      ref.read(llmProviderProvider.notifier).state = _selectedProvider;
      ref.read(selectedModelProvider.notifier).state = model;
      ref.read(backupLlmProviderProvider.notifier).state = _selectedBackupProvider;
      ref.read(backupApiKeyProvider.notifier).state = ApiCredential(backupApiKey);
      ref.read(backupBaseUrlProvider.notifier).state = backupBaseUrl;
      ref.read(backupModelProvider.notifier).state = backupModel;

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.apiKeysSavedSuccessfully),
          backgroundColor: successColor,
        ),
      );

      if (!mounted) return;
      setState(() {
        _initialApiKey = apiKey;
        _initialBaseUrl = baseUrl;
        _initialProvider = _selectedProvider;
        _initialSelectedModel = model;
        _initialJevApiKey = jevApiKey;
        _initialBackupApiKey = backupApiKey;
        _initialBackupBaseUrl = backupBaseUrl;
        _initialBackupModel = backupModel;
        _initialBackupProvider = _selectedBackupProvider;
        _hasUnsavedChanges = false;
      });
      Navigator.pop(context);
    } catch (e) {
      _logger.w('Failed to save API config', e);
      if (!mounted) return;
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
    final profile = provider.profile;
    final isOllama = profile.wireProtocol == LlmWireProtocol.ollama;
    if (apiKey.isEmpty && profile.requiresApiKey) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.apiKeyCannotBeEmpty), backgroundColor: errorColor),
      );
      return;
    }

    if (profile.requiresExplicitBaseUrl && baseUrl.trim().isEmpty) {
      // A custom provider without a base URL has no endpoint of its own:
      // probing would send its API key to another provider's host (#1923).
      _logger.w('Connection test blocked: missing base URL for custom provider');
      await _recordConnectionTestResult(error: 'Base URL required for custom provider');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.connectionFailed('Base URL required for custom provider')),
          backgroundColor: errorColor,
        ),
      );
      return;
    }

    setState(() => _isTesting = true);

    try {
      final stopwatch = Stopwatch()..start();
      final endpoint = baseUrl.isEmpty
          ? profile.defaultBaseUrl
          : profile.normalizeBaseUrl(baseUrl);
      // Never send the API key to an endpoint that fails the shared guard.
      // Mirrors the enforcement in LlmService._resolvedBaseUrl and ModelListingService.
      if (!isAllowedEndpoint(endpoint, ollama: profile.allowsLocalHttp)) {
        _logger.w('Connection test blocked: disallowed endpoint', endpoint);
        await _recordConnectionTestResult(error: 'Blocked endpoint: $endpoint');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.connectionFailed(l10n.somethingWentWrong)),
            backgroundColor: errorColor,
          ),
        );
        return;
      }
      final model = _selectedModel;
      final headers = profile.buildHeaders(
        apiKey: apiKey,
        sessionId: 'studyking-connection-test',
        feature: 'connection_test',
      );
      if (provider == LlmProvider.openRouter) {
        headers.remove('HTTP-Referer');
      }
      final response = await http.post(
        Uri.parse('$endpoint${profile.chatPath}'),
        headers: headers,
        body: jsonEncode({
          'model': model.isNotEmpty ? model : defaultModelForProvider(provider),
          'messages': [
            {'role': 'user', 'content': 'Reply with exactly: OK'},
          ],
          if (isOllama) ...{
            'stream': false,
            'options': {'num_predict': 10},
          } else
            'max_tokens': 10,
        }),
      ).timeout(Timeouts.apiCall);
      stopwatch.stop();

      if (!mounted) return;

      if (response.statusCode == 200) {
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

  Future<void> _loadModels({bool silent = false}) async {
    final requestedProvider = _selectedProvider;
    if (!silent) {
      setState(() {
        _isLoadingModels = true;
        _modelLoadError = null;
      });
    }
    _modelsHttpClient?.close();
    final client = ref.read(llmHttpClientFactoryProvider)();
    _modelsHttpClient = client;
    try {
      final service = ModelListingService(
        apiKey: _apiKeyController.text.trim(),
        baseUrl: _baseUrlController.text.trim(),
        httpClient: client,
        provider: requestedProvider,
      );
      final fetchFuture = service.fetchAvailableModels();
      final result = silent
          ? await fetchFuture
          : await fetchFuture.timeout(Timeouts.apiCall);
      if (!mounted || _selectedProvider != requestedProvider) return;
      if (result.isFailure) {
        if (!silent) {
          final l10n = AppLocalizations.of(context)!;
          setState(() => _modelLoadError = l10n.somethingWentWrong);
        }
        return;
      }
      final models = List<AiModel>.from(result.data ?? [])
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      ref.read(availableModelsProvider.notifier).state = models;
      setState(() {
        _availableModels = models;
        _modelLoadError = null;
      });
    } catch (e) {
      _logger.w('Failed to load models', e);
      if (mounted && !silent) {
        final l10n = AppLocalizations.of(context)!;
        setState(() => _modelLoadError = l10n.somethingWentWrong);
      }
    } finally {
      if (identical(_modelsHttpClient, client)) {
        _modelsHttpClient = null;
      }
      client.close();
      if (mounted && !silent) {
        setState(() => _isLoadingModels = false);
      }
    }
  }

  Future<void> _showCustomModelDialog() async {
    final l10n = AppLocalizations.of(context)!;
    final controller = TextEditingController(text: _selectedModel);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.aiModel),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: l10n.enterModelId,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: Text(l10n.ok),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.isEmpty || !mounted) return;
    setState(() => _selectedModel = value);
    _updateUnsavedChanges();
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
              ref.read(llmProviderProvider.notifier).state = _initialProvider;
              ref.read(selectedModelProvider.notifier).state = _initialSelectedModel;
              ref.read(apiBaseUrlProvider.notifier).state = _initialBaseUrl;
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
              title: l10n.apiKeyForProvider(_selectedProvider.profile.displayName(l10n)),
              controller: _apiKeyController,
              hint: _selectedProvider.profile.apiKeyHint(l10n),
              description: _selectedProvider.profile.keyDescription(l10n),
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
              hint: _selectedBackupProvider.profile.apiKeyHint(l10n),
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
                borderRadius: BorderRadius.circular(8),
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
        DropdownButtonFormField<LlmProvider>(
          initialValue: _selectedProvider,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
          ),
          items: LlmProvider.values.map((provider) {
            final profile = provider.profile;
            return DropdownMenuItem(
              value: provider,
              child: Row(
                children: [
                  Text(profile.displayName(l10n)),
                  if (profile.isRecommended) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(4),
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
          }).toList(),
          onChanged: (value) {
            if (value == null) return;

            if (value != _selectedProvider && _selectedModel.isNotEmpty) {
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

            setState(() {
              _selectedProvider = value;
              _selectedModel = '';

              final currentUrl = _baseUrlController.text;
              if (currentUrl.isEmpty ||
                  LlmProviderProfile.knownDefaultUrls.contains(currentUrl)) {
                _baseUrlController.text = value.profile.defaultBaseUrl;
              }
              _availableModels = const [];
              _modelLoadError = null;
            });
            _updateUnsavedChanges();
            if (value.profile.autoLoadModelsOnSelect) {
              unawaited(_loadModels(silent: true));
            }
          },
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
        borderRadius: BorderRadius.circular(8),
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
        DropdownButtonFormField<String>(
          initialValue: ids.contains(current) ? current : null,
          isExpanded: true,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
          ),
          hint: Text(l10n.enterModelId),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            l10n.aiModel,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: AppWeight.emphasis,
            ),
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<LlmProvider>(
          initialValue: _selectedBackupProvider,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
          ),
          items: LlmProvider.values.map((provider) {
            return DropdownMenuItem(
              value: provider,
              child: Text(provider.profile.displayName(l10n)),
            );
          }).toList(),
          onChanged: (value) {
            if (value == null) return;
            setState(() {
              _selectedBackupProvider = value;
              final currentUrl = _backupBaseUrlController.text;
              if (currentUrl.isEmpty ||
                  LlmProviderProfile.knownDefaultUrls.contains(currentUrl)) {
                _backupBaseUrlController.text = value.profile.defaultBaseUrl;
              }
            });
            _updateUnsavedChanges();
          },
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
        borderRadius: BorderRadius.circular(8),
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
