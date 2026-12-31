import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show apiKeyProvider, apiBaseUrlProvider, selectedModelProvider,
        engagementSchedulerProvider;
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/shared_providers.dart'
    show databaseProvider, llmProviderProvider, settingsProvider;
import 'package:studyking/core/providers/study_progress_provider.dart'
    show studyProgressTrackerProvider;
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/model_router.dart'
    show TaskModelConfig;
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/features/mentor/providers/mentor_providers.dart'
    show mentorServiceProvider;
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider;
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart'
    show subjectListProvider;
import 'package:studyking/features/subjects/providers/subjects_revision_provider.dart';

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
  ref.read(taskModelConfigProvider.notifier).state = const TaskModelConfig();
  ref.read(backupLlmProviderProvider.notifier).state = LlmProvider.openRouter;
  ref.read(jevApiKeyProvider.notifier).state = const ApiCredential('');
  ref.read(backupApiKeyProvider.notifier).state = const ApiCredential('');
  ref.read(backupBaseUrlProvider.notifier).state = '';
  ref.read(backupModelProvider.notifier).state = '';
  // Force the service watching the credential providers to rebuild without
  // the deleted key even if nothing reads it lazily before the next use.
  ref.invalidate(llmServiceProvider);
}

/// Drops every provider that memoizes account-scoped data.
///
/// Backup restore, sign-out and Delete Account all change what the app must
/// serve, and each used to keep its own hand-maintained invalidation list.
/// One list here is the point: the next provider added to an account boundary
/// cannot be silently missed by the other two (architect marker
/// `duplicated-account-reset`, #2639).
void invalidateAccountScopedProviders(WidgetRef ref, String currentStudentId) {
  ref.invalidate(settingsProvider);
  ref.invalidate(databaseProvider);
  ref.invalidate(subjectListProvider);
  // Screens that hold their own copy of the subjects load them again.
  ref.read(subjectsRevisionProvider.notifier).state++;
  ref.invalidate(masteryGraphServiceProvider);
  ref.invalidate(studyProgressTrackerProvider);
  ref.invalidate(mentorServiceProvider(currentStudentId));
  ref.invalidate(engagementSchedulerProvider);
}

/// Full account-boundary reset: in-memory credentials plus the data-backed
/// providers. Used where the account itself is gone (Delete Account) or its
/// keys were cleared (sign-out).
void resetAccountScopedState(
  WidgetRef ref, {
  required String currentStudentId,
}) {
  resetLlmConfig(ref);
  invalidateAccountScopedProviders(ref, currentStudentId);
}
