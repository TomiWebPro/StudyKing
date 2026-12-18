import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';

/// Clears every in-memory LLM credential and selection after the persisted
/// keys were deleted.
///
/// Sign-out and Delete Account both wipe secure storage, but the credential
/// providers and the non-autoDispose [llmServiceProvider] keep the old values
/// alive (and the API config screen repopulates them) until the next restart.
/// Sharing one reset keeps both flows honest (#1375).
void resetLlmConfig(WidgetRef ref) {
  ref.read(apiKeyProvider.notifier).state = const ApiCredential('');
  ref.read(apiBaseUrlProvider.notifier).state = ApiConfig.openRouterBaseUrlString;
  ref.read(llmProviderProvider.notifier).state = LlmProvider.openRouter;
  ref.read(selectedModelProvider.notifier).state = '';
  ref.read(backupLlmProviderProvider.notifier).state = LlmProvider.openRouter;
  ref.read(jevApiKeyProvider.notifier).state = const ApiCredential('');
  ref.read(backupApiKeyProvider.notifier).state = const ApiCredential('');
  ref.read(backupBaseUrlProvider.notifier).state = '';
  ref.read(backupModelProvider.notifier).state = '';
  // Force the service watching the credential providers to rebuild without
  // the deleted key even if nothing reads it lazily before the next use.
  ref.invalidate(llmServiceProvider);
}
