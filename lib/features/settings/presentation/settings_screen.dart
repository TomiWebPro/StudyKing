// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'dart:io' show File;
import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/r99/r99_marks.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:studyking/core/utils/share_origin.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/constants/notification_ids.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/model_router.dart';
import 'package:studyking/core/services/llm/llm_model_service.dart';
import 'package:studyking/core/services/box_owner_registry.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/share_helper.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/settings/presentation/backup_box_labels.dart';
import 'package:studyking/features/settings/presentation/widgets/backup_restore_section.dart';
import 'package:studyking/features/settings/presentation/widgets/migration_quarantine_tile.dart';
import 'package:studyking/features/settings/presentation/widgets/experimental_ui_section.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/presentation/task_models_screen.dart';
import 'package:studyking/features/settings/presentation/token_usage_feature_label.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/questions/providers/question_providers.dart' show sourceRepositoryProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/features/onboarding/presentation/onboarding_dialog.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show apiBaseUrlProvider, apiKeyProvider, llmProviderProvider, llmProviderNameErrorProvider, selectedModelProvider, settingsProvider, settingsRepositoryProvider, engagementSchedulerProvider, notificationServiceProvider;
import 'package:studyking/core/providers/ocr_provider.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/providers/study_progress_provider.dart' show StudyTotals, studyTotalsProvider;
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart' show subjectListProvider;
import 'package:studyking/core/providers/llm_providers.dart' show llmTaskManagerProvider, llmUsageMeterProvider, llmUsageRevisionProvider, taskModelConfigProvider;
import 'package:studyking/features/settings/presentation/llm_config_reset.dart';
import 'package:studyking/core/providers/prep_budget_providers.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/providers/secure_api_key_provider.dart';
import 'package:studyking/features/settings/providers/settings_providers.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'package:studyking/core/errors/data_failure.dart';
import 'package:studyking/core/utils/localization_helpers.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/features/settings/presentation/about_version_resolver.dart';

String _failureText(
  AppLocalizations l10n,
  String? error,
  DataFailure? failure,
) {
  if (failure != null) return dataFailureMessage(failure, l10n);
  return error ?? l10n.somethingWentWrong;
}

/// Whether a restore result means "this backup is encrypted, ask for the
/// password". The magic format reports a structured
/// [DataFailureCode.backupPasswordRequired], while the legacy CBC format
/// (still supported by `_decryptLegacyData`) reports the
/// [DataBackupService.passwordRequired] sentinel - both must re-prompt or
/// the oldest encrypted backups become a dead end (#2954).
bool _backupPasswordRequired(Result<Object?> result) =>
    result.failure?.code == DataFailureCode.backupPasswordRequired ||
    result.error == DataBackupService.passwordRequired;

class SettingsScreen extends ConsumerStatefulWidget {
  /// Opens the Backup & Restore import picker once after the first frame.
  /// Used by the post-reset restore entry (#3403) so it reuses this
  /// screen's existing import flow instead of reimplementing it.
  final bool openBackupImport;

  const SettingsScreen({super.key, this.openBackupImport = false});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

/// Closes the sheet [sheet] belongs to, unless it is closed or closing: a
/// second option tapped while the first is being saved, or a swipe, must not
/// close the screen below (#4094).
void _closeSheet(BuildContext sheet) {
  if (sheet.mounted && (ModalRoute.of(sheet)?.isCurrent ?? false)) {
    Navigator.pop(sheet);
  }
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> with AutomaticKeepAliveClientMixin {
  static final Logger _logger = const Logger('SettingsScreen');

  /// Minimum length for a backup encryption password. Shorter passwords
  /// are rejected in the export dialog before any file is written (#1503).
  static const int _minBackupPasswordLength = 8;

  /// True while an import/restore is running: the import tile is disabled
  /// and a second entry is rejected so two restores cannot interleave
  /// (#2391).
  bool _importInProgress = false;

  /// OS notification permission as last read from the platform:
  /// `null` means the platform has no permission API (or it is unknown),
  /// `false` means the system blocks every notification regardless of the
  /// persisted toggles below.
  bool? _notificationsAllowed;
  /// Whether a "Check nudges now" run started from this tile is in flight.
  /// Keeps the tile disabled (and its spinner visible) so a second tap
  /// cannot start another run while one is already running (#2363); the
  /// scheduler's own in-flight guard covers runs started elsewhere.
  bool _nudgeCheckRunning = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshNotificationPermission());
    if (widget.openBackupImport) {
      // Route argument from the post-reset restore entry (#3403): the
      // chooser needs a mounted context and an inherited navigator, so
      // start it after the first frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_offerLocalBackups());
      });
    }
  }

  /// Re-reads the OS notification permission so the reminder section can
  /// warn when system settings block every notification the toggles
  /// pretend to enable (#1444).
  Future<void> _refreshNotificationPermission() async {
    final NotificationService notificationService;
    try {
      notificationService = ref.read(notificationServiceProvider);
    } on StateError catch (e) {
      // A route-only harness can mount this screen without a ProviderScope;
      // build() already renders its error state there, so skip the refresh
      // instead of leaking an unhandled async error into that test.
      _logger.w('Skipped notification permission refresh without a ProviderScope', e);
      return;
    }
    final permissionResult = await notificationService.checkPermissions();
    if (!mounted) return;
    if (permissionResult.isFailure) {
      _logger.w(
        'Failed to check notification permission',
        permissionResult.error,
      );
      return;
    }
    final allowed = permissionResult.data;
    if (allowed != _notificationsAllowed) {
      setState(() => _notificationsAllowed = allowed);
    }
  }

  Future<bool> _performAutoBackup() async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final backupService = ref.read(dataBackupServiceProvider);
      // The settings box is part of the backup (preferences + prep budget);
      // collectAutoBackupBoxData strips only credential material and
      // bookkeeping and leaves the profile PII box out (#1568, #2077, #2262).
      final snapshot = backupService.collectAutoBackupBoxData();
      if (snapshot.isFailure) {
        _logger.w('Auto-backup failed to read boxes', snapshot.error);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(l10n.backupExportFailedWithError(snapshot.error ?? l10n.somethingWentWrong)),
          ));
        }
        return false;
      }
      if (!snapshot.data!.isComplete) {
        // Never replace the last good backup with a partial one.
        _logger.w(
          'Auto-backup aborted: unavailable boxes '
          '${snapshot.data!.skippedBoxes.join(', ')}',
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(l10n.backupPartialWarning(
              snapshot.data!.skippedBoxes.join(', '),
            )),
          ));
        }
        return false;
      }
      if (snapshot.data!.hasUnreadableRecords) {
        // A corrupt record can never heal by retrying, and retention keeps
        // the previous generations: back up everything readable instead of
        // aborting every future backup (#3326).
        _logger.w(
          'Auto-backup continues without unreadable records '
          '${snapshot.data!.unreadableRecords}',
        );
      }
      final boxData = snapshot.data!.boxData;
      final result = await backupService.exportAllData(
        boxData: boxData,
        outputDir: BackupDirectory.persistent,
      );
      if (result.isSuccess) {
        if (!mounted) return true;
        final filePath = result.data;
        if (filePath == null || filePath.isEmpty) {
          _logger.w('Auto-backup export returned null payload');
          return false;
        }
        final repository = ref.read(settingsRepositoryProvider);
        final dateResult = await repository.saveAuxiliaryValue(
          'lastAutoBackupDate',
          DateTime.now().toIso8601String(),
        );
        final pathResult = await repository.saveAuxiliaryValue('lastAutoBackupPath', filePath);
        for (final saveResult in [dateResult, pathResult]) {
          if (saveResult.isFailure) {
            _logger.w('Failed to persist auto-backup metadata', saveResult.error);
          }
        }
        if (!mounted) return true;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.backupCompleted),
            action: SnackBarAction(
              label: l10n.share,
              onPressed: () async {
                final shareResult = await ShareHelper.shareWithOutcome(
                  ShareParams(
                    sharePositionOrigin: defaultSharePositionOrigin(),
                    files: [XFile(filePath)],
                    text: l10n.backupShareText(DateTime.now().toIso8601String().substring(0, 10)),
                  ),
                );
                if (!mounted || shareResult.isFailure) return;
                final message = ShareHelper.outcomeMessage(l10n, shareResult.data!);
                if (message != null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(message)),
                  );
                }
              },
            ),
          ),
        );
        return true;
      }
      _logger.w('Auto-backup failed', result.error);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(l10n.backupExportFailedWithError(
              result.error ?? l10n.somethingWentWrong)),
        ));
      }
      return false;
    } catch (e) {
      _logger.w('Auto-backup failed', e);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(l10n.backupExportFailedWithError(l10n.somethingWentWrong)),
      ));
    }
    return false;
  }

  /// Persists [update] and surfaces a failure instead of letting the
  /// control imply the change was saved. Returns whether the write
  /// succeeded; dialog callers must not pop/close-as-saved on `false`.
  /// On failure the settings state is unchanged (the controller only
  /// updates state after a successful write), so switches render the
  /// persisted value again.
  Future<bool> _persistSettings(SettingsUpdate update, AppLocalizations l10n) async {
    final messenger = ScaffoldMessenger.of(context);
    final failureText = l10n.somethingWentWrong;
    final result = await ref.read(settingsProvider.notifier).updateSettings(update);
    if (result.isFailure) {
      _logger.w('Failed to persist settings change', result.error);
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text(failureText)));
      }
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = AppLocalizations.of(context)!;
    try {
      final settings = ref.watch(settingsProvider);
      final apiKey = ref.watch(apiKeyProvider);
      final llmProvider = ref.watch(llmProviderProvider);
      final apiBaseUrl = ref.watch(apiBaseUrlProvider);
      // Rebuild the token/cost summary when the usage meter records new
      // usage while this screen is open; watching the meter instance alone
      // never rebuilds because it is stable (#992).
      ref.watch(llmUsageRevisionProvider);
      return _buildSettingsBody(context, l10n, settings, apiKey.reveal(), llmProvider, apiBaseUrl);
    } catch (e) {
      _logger.w('Failed to build settings screen', e);
      return _buildSettingsError(context, l10n, e);
    }
  }

  Widget _buildSettingsBody(BuildContext context, AppLocalizations l10n, SettingsBox settings, String apiKey, LlmProvider llmProvider, String apiBaseUrl) {
    // What the student really did. The counters in the settings record are
    // never written, so they are no stand-in for a failed read (#4088).
    final totalsRead = ref.watch(studyTotalsProvider);
    final totals = totalsRead.valueOrNull;
    final totalsUnknown =
        totalsRead.isLoading ? l10n.loading : l10n.somethingWentWrong;
    // Platform capability and the Android 13+ permission state decide
    // whether the reminder switches can be shown as armed
    // (#312, #313, #478).
    final notificationService = ref.watch(notificationServiceProvider);
    final notificationSupport = notificationService.platformSupport;
    final notificationsPermission =
        notificationService.notificationsPermissionGranted;
    final notificationsAvailable =
        notificationSupport != NotificationPlatformSupport.unsupported &&
            notificationsPermission != false;
    return Scaffold(
      appBar: ScreenAppBar(
        toolbarHeight: ScreenAppBar.heightFor(context),
        maxWidth: ResponsiveUtils.formMaxWidth,
        title: N77Head(l10n.settings),
      ),
      body: ListView(
          padding: ResponsiveUtils.centeredPadding(context, ResponsiveUtils.listPadding(context), ResponsiveUtils.formMaxWidth),
          children: [
            _section(l10n.userManagement, [
              _tile(l10n.currentUser, l10n.manageYourProfile, Icons.account_circle,
                  () => Navigator.pushNamed(context, AppRoutes.profile)),
            ]),
            _section(l10n.quickAccess, [
              _tile(l10n.quickGuide, l10n.aiPoweredStudyAssistant, Icons.auto_awesome,
                  () => Navigator.pushNamed(context, AppRoutes.quickGuide)),
            ]),
            _section(l10n.contentManagement, [
              _tile(l10n.uploadMaterial, l10n.uploadMaterialDesc, Icons.cloud_upload,
                  () => Navigator.pushNamed(context, AppRoutes.upload)),
              _tile(l10n.myUploads, l10n.viewMyUploads, Icons.source,
                  () => Navigator.pushNamed(context, AppRoutes.contentLibrary)),
              _tile(l10n.questionBank, l10n.browseAndManageQuestions, Icons.quiz,
                  () => Navigator.pushNamed(context, AppRoutes.questionBank)),
              _FailedUploadsTile(),
            ]),
            _section(l10n.appearance, [
              _tile(l10n.theme, _getThemeLabel(settings.themeModeEnum), Icons.dark_mode,
                  () => _showThemeDialog(settings.themeModeEnum)),
              _tile(l10n.fontSize, _getFontSizeLabel(settings.fontSize), Icons.text_fields,
                  () => _showFontSizeDialog(settings.fontSize)),
            ]),
            _section(l10n.interfaceStyle, [
              ExperimentalUiSection(
                enabled: settings.experimentalModeEnabled,
                selected: settings.uiStyleEnum,
                highContrast: MediaQuery.highContrastOf(context),
                onEnabledChanged: (value) => _persistSettings(
                  SettingsUpdate(experimentalModeEnabled: value),
                  l10n,
                ),
                onStyleSelected: (style) => _persistSettings(
                  SettingsUpdate(uiStyle: style),
                  l10n,
                ),
              ),
            ]),
            _section(l10n.accessibility, [
              SwitchListTile(
                secondary: const Icon(Icons.format_bold),
                title: Text(l10n.boldText),
                subtitle: Text(l10n.boldTextDescription),
                value: settings.boldText,
                onChanged: (value) async {
                  await _persistSettings(SettingsUpdate(boldText: value), l10n);
                },
              ),
              SwitchListTile(
                secondary: const Icon(Icons.contrast),
                title: Text(l10n.highContrastMode),
                subtitle: Text(l10n.highContrastDescription),
                value: settings.highContrastEnabled,
                onChanged: (value) async {
                  await _persistSettings(SettingsUpdate(highContrastEnabled: value), l10n);
                },
              ),
              SwitchListTile(
                secondary: const Icon(Icons.touch_app),
                title: Text(l10n.largeTouchTargets),
                subtitle: Text(l10n.largeTouchTargetsDescription),
                value: settings.largeTouchTargets,
                onChanged: (value) async {
                  await _persistSettings(SettingsUpdate(largeTouchTargets: value), l10n);
                },
              ),
              SwitchListTile(
                secondary: const Icon(Icons.animation),
                title: Text(l10n.reduceMotion),
                subtitle: Text(l10n.reduceMotionDescription),
                value: settings.reduceMotion,
                onChanged: (value) async {
                  await _persistSettings(SettingsUpdate(reduceMotion: value), l10n);
                },
              ),
            ]),
            _section(l10n.aiConfiguration, [
              if (ref.watch(llmProviderNameErrorProvider) case final unknownProvider?)
                ListTile(
                  leading: Icon(
                    Icons.warning_amber_rounded,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  title: Text(l10n.unknownLlmProvider),
                  subtitle: Text(unknownProvider),
                ),
              _tile(l10n.apiKeys, apiKey.isNotEmpty ? l10n.configured : l10n.notConfigured,
                  Icons.key, () => Navigator.pushNamed(context, AppRoutes.apiConfig)),
              _tile(l10n.aiModel, _getAiModelLabel(settings.selectedModel), Icons.chat,
                  () => _showAiModelSelection(settings.selectedModel, apiKey, llmProvider, apiBaseUrl),
                  warn: settings.selectedModel.isEmpty),
              _taskModelsTile(l10n, apiKey, llmProvider, apiBaseUrl),
              _tile(l10n.requestTimeout, l10n.secondsValue(settings.requestTimeoutSeconds),
                  Icons.bolt, () => _showTimeoutDialog(settings.requestTimeoutSeconds)),
              _buildHealthTile(l10n, settings),
              _AiTaskMonitorTile(key: ObjectKey(ref.watch(llmTaskManagerProvider))),
            ]),
            _section(l10n.ocrEngineMode, [
              ListTile(
                title: Text(l10n.ocrEngineMode),
                subtitle: Text(l10n.ocrEngineModeDescription),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: SegmentedButton<OcrMode>(
                  showSelectedIcon: false,
                  direction:
                      ResponsiveUtils.breakpointOf(context).isXs ||
                              MediaQuery.textScalerOf(context).scale(14) > 21
                          ? Axis.vertical
                          : Axis.horizontal,
                  selected: {ref.watch(ocrModeProvider)},
                  onSelectionChanged: (selected) async {
                    if (selected.isEmpty) return;
                    final mode = selected.first;
                    final scaffoldMessenger = ScaffoldMessenger.of(context);
                    final result = await ref
                        .read(settingsProvider.notifier)
                        .updateSettings(SettingsUpdate(ocrMode: mode.name));
                    if (!mounted) return;
                    if (result.isFailure) {
                      _logger.w('Failed to persist OCR mode', result.error);
                      scaffoldMessenger.showSnackBar(
                        SnackBar(content: Text(l10n.somethingWentWrong)),
                      );
                    }
                  },
                  segments: [
                    ButtonSegment<OcrMode>(
                      value: OcrMode.fast,
                      label: Text(l10n.ocrModeFast),
                      icon: const Icon(Icons.flash_on),
                    ),
                    ButtonSegment<OcrMode>(
                      value: OcrMode.accurate,
                      label: Text(l10n.ocrModeAccurate),
                      icon: const Icon(Icons.auto_awesome),
                    ),
                    ButtonSegment<OcrMode>(
                      value: OcrMode.hybrid,
                      label: Text(l10n.ocrModeHybrid),
                      icon: const Icon(Icons.hub),
                    ),
                  ],
                ),
              ),
            ]),
            _section(l10n.notificationPreferences, [
              // Honest capability state: the toggles below must never show a
              // reminder as armed when the platform cannot deliver it
              // (#312, #313, #478).
              if (notificationSupport ==
                  NotificationPlatformSupport.unsupported)
                ListTile(
                  leading: const Icon(Icons.notifications_off),
                  title: Text(l10n.notifPlatformUnsupported),
                )
              else if (notificationSupport ==
                  NotificationPlatformSupport.inAppOnly)
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: Text(l10n.notifPlatformLimited),
                ),
              if (notificationsPermission == false)
                ListTile(
                  leading: const Icon(Icons.notifications_paused),
                  title: Text(l10n.notifPermissionDenied),
                ),
              SwitchListTile(
                secondary: const Icon(Icons.notifications_active),
                title: Text(l10n.enableNotifications),
                subtitle: Text(l10n.enableNotificationAlerts),
                value: settings.studyRemindersEnabled && notificationsAvailable,
                onChanged: notificationsAvailable
                    ? (value) async {
                  await _persistSettings(SettingsUpdate(studyRemindersEnabled: value), l10n);
                  if (!value || !mounted) return;
                  // The toggles only persist a preference; the OS grant is
                  // what actually decides delivery. Ask for it when the
                  // student enables reminders and reflect the answer (#1444).
                  final requestResult =
                      await ref.read(notificationServiceProvider).requestPermissions();
                  if (!mounted) return;
                  if (requestResult.isFailure) {
                    _logger.w(
                      'Failed to request notification permission',
                      requestResult.error,
                    );
                  }
                  await _refreshNotificationPermission();
                      }
                    : null,
              ),
              if (_notificationsAllowed == false)
                ListTile(
                  leading: Icon(
                    Icons.notifications_off,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  title: Text(l10n.notificationsBlockedBySystem),
                  subtitle: Text(l10n.notificationsBlockedBySystemHint),
                ),
              if (settings.studyRemindersEnabled && notificationsAvailable) ...[
                SwitchListTile(
                  secondary: const Icon(Icons.alarm),
                  title: Text(l10n.dailyReminders),
                  subtitle: Text(l10n.dailyReminderDescription),
                  value: settings.dailyReminderEnabled,
                  onChanged: (value) async {
                    await _persistSettings(SettingsUpdate(dailyReminderEnabled: value), l10n);
                  },
                ),
                if (settings.dailyReminderEnabled)
                  _tile(
                    l10n.reminderTime,
                    DateFormat.jm(l10n.localeName).format(
                      DateTime(0, 0, 0, settings.dailyReminderHour, settings.dailyReminderMinute),
                    ),
                    Icons.access_time,
                    () => _showDailyReminderTimePicker(settings),
                  ),
                SwitchListTile(
                  secondary: const Icon(Icons.repeat),
                  title: Text(l10n.revisionReminders),
                  value: settings.revisionRemindersEnabled,
                  onChanged: (value) async {
                    await _persistSettings(SettingsUpdate(revisionRemindersEnabled: value), l10n);
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.school),
                  title: Text(l10n.notifChannelLessons),
                  value: settings.lessonNotificationsEnabled,
                  onChanged: (value) async {
                    await _persistSettings(SettingsUpdate(lessonNotificationsEnabled: value), l10n);
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.warning_amber),
                  title: Text(l10n.overworkAlerts),
                  value: settings.overworkAlertsEnabled,
                  onChanged: (value) async {
                    await _persistSettings(SettingsUpdate(overworkAlertsEnabled: value), l10n);
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.tune),
                  title: Text(l10n.planAdjustmentNotifications),
                  value: settings.planAdjustmentNotificationsEnabled,
                  onChanged: (value) async {
                    await _persistSettings(SettingsUpdate(planAdjustmentNotificationsEnabled: value), l10n);
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.insights),
                  title: Text(l10n.weeklyDigest),
                  subtitle: Text(l10n.weeklyDigestDescription),
                  value: settings.weeklyDigestEnabled,
                  onChanged: (value) async {
                    await _persistSettings(SettingsUpdate(weeklyDigestEnabled: value), l10n);
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.trending_down),
                  title: Text(l10n.weakTopicAlerts),
                  subtitle: Text(l10n.weakTopicAlertsDescription),
                  value: settings.weakTopicsEnabled,
                  onChanged: (value) async {
                    await _persistSettings(
                        SettingsUpdate(weakTopicsEnabled: value), l10n);
                  },
                ),
                _tile(
                  l10n.mentorCheckinFrequency,
                  _getMentorCheckinFrequencyLabel(l10n),
                  Icons.psychology,
                  () => _showMentorCheckinFrequencyDialog(),
                ),
                // Proactive batches run from in-app timers; only the daily
                // reminder and lesson alarms are OS-scheduled, so the
                // foreground-only limitation must be visible here (#1723).
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text(
                    l10n.foregroundDeliveryNotice,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
              ListTile(
                leading: const Icon(Icons.notifications),
                title: Text(l10n.checkNudgesNow),
                subtitle: Text(l10n.runNudgeChecks),
                // Dense navigation rows keep the fixed 24dp glyph (the
                // documented DirectionalChevron.size opt-out): the page must
                // not grow with text scale, only its text.
                enabled: !_nudgeCheckRunning,
                trailing: _nudgeCheckRunning
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const DirectionalChevron(size: AppIconSize.action),
                onTap: _nudgeCheckRunning
                    ? null
                    : () async {
                        setState(() => _nudgeCheckRunning = true);
                        // The provider owns the single scheduler; sync the current
                        // settings as a side-effect-free snapshot so a manual run
                        // always honors the notification toggles without
                        // re-registering the daily-reminder alarm.
                        final scheduler = ref.read(engagementSchedulerProvider);
                        scheduler.applySettingsSnapshot(ref.read(settingsProvider));
                        try {
                          final result = await scheduler.runDailyChecksNow();
                          if (!context.mounted) return;
                          if (result.isFailure) {
                            // runDailyChecksNow reports failures as Result, not by
                            // throwing: without this branch a failed check would
                            // still show the success snackbar (#1222).
                            _logger.w('Nudge check run failed', result.error);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(l10n.nudgeCheckFailed)),
                            );
                          } else {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(l10n.nudgeCheckComplete)),
                            );
                          }
                        } catch (e) {
                          _logger.w('Nudge check run failed', e);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(l10n.nudgeCheckFailed)),
                            );
                          }
                        } finally {
                          if (mounted) {
                            setState(() => _nudgeCheckRunning = false);
                          }
                        }
                      },
              ),
            ]),
            _section(l10n.studyPreferences, [
              _tile(l10n.sessionDuration, l10n.minutesValue(settings.sessionDurationMinutes),
                  Icons.timer, () => _showSessionDurationDialog(settings.sessionDurationMinutes)),
            ]),
            _section(l10n.srSectionTitle, [
              _tile(l10n.srMinInterval,
                  l10n.daysCount(settings.srMinIntervalDays),
                  Icons.calendar_today, () => _showSrMinIntervalDialog()),
              _tile(l10n.srMaxInterval,
                  l10n.daysCount(settings.srMaxIntervalDays),
                  Icons.date_range, () => _showSrMaxIntervalDialog()),
              _tile(l10n.srDailyReviewLimit,
                  _getDailyReviewLimitLabel(l10n),
                  Icons.looks_one, () => _showSrDailyReviewLimitDialog()),
            ]),
            _section(l10n.focusMode, [
              _tile(l10n.focusTime, l10n.focusTimerDescription, Icons.timer_outlined,
                  () => Navigator.pushNamed(context, AppRoutes.focusMode)),
              _tile(l10n.dailyStudyCap,
                  _getDailyCapLabel(l10n),
                  Icons.access_time_filled,
                  () => _showDailyCapDialog()),
              _tile(l10n.breakDuration,
                  l10n.minutesValue(settings.breakDurationSeconds ~/ 60),
                  Icons.free_breakfast,
                  () => _showBreakDurationDialog(settings.breakDurationSeconds)),
            ]),
            _section(l10n.sessionTracking, [
              _tile(l10n.manualSessionTracker, l10n.manualSessionTrackerDescription, Icons.timer,
                  () => Navigator.pushNamed(context, AppRoutes.sessionTracker)),
              _tile(l10n.sessionHistory, l10n.sessionHistoryDescription, Icons.history,
                  () => Navigator.pushNamed(context, AppRoutes.sessionHistory)),
            ]),
            _section(l10n.studyAnalytics, [
              _tile(
                l10n.totalStudySessions,
                totals == null
                    ? totalsUnknown
                    : l10n.sessionsCount(totals.sessions),
                Icons.show_chart,
                () => totals == null
                    ? ref.invalidate(studyTotalsProvider)
                    : _showAnalytics(totals),
              ),
              ListTile(
                leading: const Icon(Icons.access_time),
                title: Text(l10n.totalStudyTime),
                subtitle: Text(
                  totals == null
                      ? totalsUnknown
                      : formatDuration(totals.time, showDays: true),
                ),
              ),
            ]),
            _section(l10n.tokenUsageSummary, [
              _tile(l10n.totalTokens,
                  l10n.tokensLabel(formatDecimal(ref.watch(llmUsageMeterProvider).getTotalTokens().toDouble(), l10n.localeName, minFractionDigits: 0)),
                  Icons.token, () => _showTokenUsageDetails()),
              ListTile(
                leading: const Icon(Icons.attach_money),
                title: Text(l10n.totalCost),
                subtitle: Text(formatCurrency(ref.watch(llmUsageMeterProvider).getTotalCost(), l10n.localeName)),
              ),
            ]),
            _section(l10n.preparationBudget, [
              Text(l10n.preparationBudgetDesc,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 8),
              // Not const: the usage revision watched by this screen has to
              // reach its counters (#4079).
              // ignore: prefer_const_constructors
              _PrepBudgetSection(),
            ]),
            _section(l10n.backupAndRestore, [
              BackupRestoreSection(
                isWeb: kIsWeb,
                onExportBackup: _exportBackup,
                onImportBackup: _importBackup,
                onAutoBackup: _showAutoBackupDialog,
                isImporting: _importInProgress,
              ),
              const MigrationQuarantineTile(),
            ]),
            _section(l10n.aboutSection, [
              _tile(l10n.aboutStudyKing, l10n.versionInfo, Icons.info,
                  () => _showAboutDialog(context)),
              _tile(l10n.showOnboardingTour, '', Icons.tour,
                  () => _showOnboardingTour(context)),
              ListTile(
                leading: Icon(Icons.logout, color: Theme.of(context).colorScheme.error),
                title: Text(l10n.signOut, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                onTap: _showSignOutDialog,
              ),
            ]),
          ],
        ),
    );
  }

  Widget _buildSettingsError(BuildContext context, AppLocalizations l10n, Object e) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: ScreenAppBar(
        toolbarHeight: ScreenAppBar.heightFor(context),
        maxWidth: ResponsiveUtils.formMaxWidth,
        title: N77Head(l10n.settings),
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 64, color: theme.colorScheme.error),
            const SizedBox(height: 16),
            Text(l10n.somethingWentWrong, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                l10n.errorOccurred,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => ref.invalidate(settingsProvider),
              icon: const Icon(Icons.refresh),
              label: Text(l10n.retry),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(
              top: ResponsiveUtils.verticalSpacing(context) * 1.5,
              bottom: ResponsiveUtils.verticalSpacing(context),
            ),
            child: switch ((R99Style.maybeOf(context), N77Style.maybeOf(context))) {
              (final style?, _) => R99Heading(style: style, title: title),
              (_, final city?) => N77Heading(style: city, title: title),
              _ => Text(title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: AppWeight.emphasis,
                )),
            },
          ),
          ...children,
          if (N77Style.maybeOf(context) == null) const Divider(height: 1),
        ],
      );

  Widget _tile(
    String title,
    String subtitle,
    IconData icon,
    VoidCallback? onTap, {
    bool warn = false,
  }) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      // An icon, not a warning character that some fonts cannot draw (#4291).
      subtitle: warn
          ? Row(
              spacing: 8,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: ResponsiveUtils.iconSize(context, AppIconSize.small),
                  color: Theme.of(context).colorScheme.error,
                ),
                Expanded(child: Text(subtitle)),
              ],
            )
          : Text(subtitle),
      trailing: const DirectionalChevron(size: AppIconSize.action),
      onTap: onTap,
    );
  }

  String _getThemeLabel(ThemeMode mode) {
    final l10n = AppLocalizations.of(context)!;
    return mode == ThemeMode.light ? l10n.light : mode == ThemeMode.dark ? l10n.dark : l10n.system;
  }
  String _getFontSizeLabel(double size) {
    final l10n = AppLocalizations.of(context)!;
    return size < 14 ? l10n.small : size < 17 ? l10n.fontSizeMedium : size < 23 ? l10n.large : l10n.extraLarge;
  }
  String _getAiModelLabel(String model) {
    final l10n = AppLocalizations.of(context)!;
    if (model.isEmpty) return l10n.selectModelFromApi;
    // Render the canonical identity fields instead of re-splitting the id.
    final parsed = AiModel.fromId(model);
    if (parsed.vendor.isEmpty) return model;
    final name = parsed.name;
    if (name.isEmpty) return model;
    return name[0].toUpperCase() + name.substring(1);
  }

  Widget _buildHealthTile(AppLocalizations l10n, SettingsBox settings) {
    // lastConnectionTestMs now stores the measured latency of the last
    // successful test, so it can be rendered directly (#1372).
    final hasBeenTested = settings.lastConnectionTestMs > 0;
    final hasError = settings.lastLlmError.isNotEmpty;
    final cs = Theme.of(context).colorScheme;
    final healthColor = hasError
        ? cs.error
        : hasBeenTested
            ? cs.primary
            : cs.onSurfaceVariant;
    final healthIcon = hasError
        ? Icons.error_outline
        : hasBeenTested
            ? Icons.check_circle
            : Icons.help_outline;
    final healthLabel = hasError
        ? l10n.errorOccurred
        : hasBeenTested
            ? l10n.connectionSuccessful(settings.lastConnectionTestMs)
            : l10n.notTested;

    return ListTile(
      leading: Icon(healthIcon, color: healthColor),
      title: Text(l10n.connectionHealth),
      subtitle: Text(healthLabel),
      trailing: const DirectionalChevron(size: AppIconSize.action),
      onTap: () => Navigator.pushNamed(context, AppRoutes.apiConfig),
    );
  }

  void _showThemeDialog(ThemeMode currentMode) {
    final l10n = AppLocalizations.of(context)!;
    showModalBottomSheet(
      context: context,
      builder: (sheet) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(l10n.light),
            leading: const Icon(Icons.light_mode),
            selected: currentMode == ThemeMode.light,
            onTap: () async {
              final saved = await _persistSettings(SettingsUpdate(themeMode: ThemeMode.light), l10n);
              if (saved && sheet.mounted) _closeSheet(sheet);
            },
          ),
          ListTile(
            title: Text(l10n.dark),
            leading: const Icon(Icons.dark_mode),
            selected: currentMode == ThemeMode.dark,
            onTap: () async {
              final saved = await _persistSettings(SettingsUpdate(themeMode: ThemeMode.dark), l10n);
              if (saved && sheet.mounted) _closeSheet(sheet);
            },
          ),
          ListTile(
            title: Text(l10n.system),
            leading: const Icon(Icons.settings_brightness),
            selected: currentMode == ThemeMode.system,
            onTap: () async {
              final saved = await _persistSettings(SettingsUpdate(themeMode: ThemeMode.system), l10n);
              if (saved && sheet.mounted) _closeSheet(sheet);
            },
          ),
        ],
      ),
    );
  }

  void _showFontSizeDialog(double currentSize) {
    final l10n = AppLocalizations.of(context)!;
    // Clamped so a persisted out-of-range value cannot assert the Slider (#2704).
    final initialSize = currentSize
        .clamp(UiConfig.minFontSize, UiConfig.maxFontSize)
        .toDouble();
    // Kept outside the StatefulBuilder so a tick does not re-initialise it
    // from the dialog-open value and snap the thumb/label back (#2641).
    var localSize = initialSize;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.fontSize),
        content: FocusTraversalGroup(
          child: StatefulBuilder(builder: (context, setInnerState) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(formatDecimal(localSize.round().toDouble(), l10n.localeName, minFractionDigits: 0)),
                const SizedBox(height: 8),
                MergeSemantics(
                  child: Semantics(
                    label: l10n.fontSize,
                    slider: true,
                    value: localSize.round().toString(),
                    child: Slider(
                      value: localSize,
                      min: UiConfig.minFontSize,
                      max: UiConfig.maxFontSize,
                      divisions: 20,
                      onChanged: (value) {
                        final validSize = value.clamp(UiConfig.minFontSize, UiConfig.maxFontSize).toDouble();
                        setInnerState(() => localSize = validSize);
                      },
                      onChangeEnd: (value) async {
                        final validSize = value.clamp(UiConfig.minFontSize, UiConfig.maxFontSize).toDouble();
                        final saved = await _persistSettings(SettingsUpdate(fontSize: validSize), l10n);
                        if (!saved && context.mounted) {
                          setInnerState(() => localSize = initialSize);
                        }
                      },
                    ),

                  ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _taskModelsTile(
    AppLocalizations l10n,
    String apiKey,
    LlmProvider llmProvider,
    String apiBaseUrl,
  ) {
    final config = ref.watch(taskModelConfigProvider).forProvider(llmProvider);
    final chosen = LlmTaskType.values
        .where((task) => config.modelFor(task).isNotEmpty)
        .length;
    return _tile(
      l10n.taskModels,
      chosen == 0 ? l10n.taskModelsDefault : l10n.taskModelsChanged(chosen),
      Icons.tune,
      () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => TaskModelsScreen(
            pickModel: (current, onSelected) => _showAiModelSelection(
              current,
              apiKey,
              llmProvider,
              apiBaseUrl,
              onModelSelected: onSelected,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showAiModelSelection(
    String currentModel,
    String apiKey,
    LlmProvider llmProvider,
    String apiBaseUrl, {
    Future<bool> Function(String modelId)? onModelSelected,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    // The one capability decision from the configuration: keyless local
    // providers (Ollama / loopback custom) can list models without an API key.
    final providerConfig = LlmConfiguration(
      provider: llmProvider,
      apiKey: apiKey,
      baseUrl: apiBaseUrl,
    );
    if (!providerConfig.canUseProvider) {
      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(l10n.apiKeyRequired),
          content: Text(l10n.pleaseConfigureApiKey),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                Navigator.pushNamed(context, AppRoutes.apiConfig);
              },
              child: Text(l10n.ok),
            ),
          ],
        ),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AiModelLoadingSheet(
        apiKey: apiKey,
        currentModel: currentModel,
        llmProvider: llmProvider,
        apiBaseUrl: apiBaseUrl,
        localeName: l10n.localeName,
        onModelSelected: onModelSelected ?? (modelId) async {
          final saved = await _persistSettings(SettingsUpdate(selectedModel: modelId), l10n);
          if (saved) {
            ref.read(selectedModelProvider.notifier).state = modelId;
          }
          return saved;
        },
      ),
    );
  }

  void _showTimeoutDialog(int currentTimeout) {
    final l10n = AppLocalizations.of(context)!;
    const min = SettingsBox.minRequestTimeoutSeconds;
    const max = SettingsBox.maxRequestTimeoutSeconds;
    // The stored timeout is data; the slider range is presentation. Never
    // clamp it on display and then persist the clamp: an out-of-range value
    // is shown as-is with a warning and Save stays disabled until the user
    // actually moves the slider (#2705).
    double selected = currentTimeout.toDouble();
    var sliderTouched = false;
    final isOutOfRange = currentTimeout < min || currentTimeout > max;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInnerState) => AlertDialog(
          title: Text(l10n.requestTimeout),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(l10n.secondsValue(selected.round())),
            if (isOutOfRange && !sliderTouched)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  l10n.requestTimeoutOutOfRange(min, max),
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                ),
              ),
            MergeSemantics(
              child: Semantics(
                label: l10n.requestTimeout,
                slider: true,
                value: selected.round().toString(),
                child: Slider(
                  value: selected.clamp(min, max).toDouble(),
                  min: min.toDouble(),
                  max: max.toDouble(),
                  divisions: 27,
                  onChanged: (value) => setInnerState(() {
                    selected = value;
                    sliderTouched = true;
                  }),
                ),
              ),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.cancel)),
            FilledButton(
              onPressed: isOutOfRange && !sliderTouched
                  ? null
                  : () async {
                      final saved = await _persistSettings(
                        SettingsUpdate(requestTimeoutSeconds: selected.round()),
                        l10n,
                      );
                      if (saved && ctx.mounted) Navigator.pop(ctx);
                    },
              child: Text(l10n.save),
            ),
          ],
        ),
      ),
    );
  }

  int _readDailyCapMinutes() {
    // The overwork guard reads this key through SettingsService: it parses
    // num/String values, rejects negatives and falls back to the conservative
    // cap for unreadable data (#1758). Reading the raw box value as int here
    // showed "No limit" while the guard still enforced a cap, so the label
    // and the dialog must use the same canonical reader.
    return SettingsService.getDailyCapMinutes();
  }

  String _getMentorCheckinFrequencyLabel(AppLocalizations l10n) {
    try {
      return l10n.mentorCheckinFrequencyDaysValue(
        SettingsService.getMentorCheckinFrequency(),
      );
    } catch (e) {
      _logger.w('Failed to get mentor check-in frequency label', e);
      return l10n.mentorCheckinFrequencyDaysValue(1);
    }
  }

  Future<void> _showMentorCheckinFrequencyDialog() async {
    try {
      final current = SettingsService.getMentorCheckinFrequency();
      final options = [0, 1, 3, 7, 14, 30];
      final l10n = AppLocalizations.of(context)!;
      await showModalBottomSheet(
        context: context,
        builder: (sheet) => ListView(
          children: options
              .map((days) => ListTile(
                    title: Text(l10n.mentorCheckinFrequencyDaysValue(days)),
                    selected: days == current,
                    trailing: days == current
                        ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary)
                        : null,
                    onTap: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final failureText = l10n.somethingWentWrong;
                      final saved = await SettingsService.setMentorCheckinFrequency(days);
                      if (!saved) {
                        _logger.w('Failed to set mentor check-in frequency');
                        if (mounted) {
                          messenger.showSnackBar(SnackBar(content: Text(failureText)));
                        }
                        return;
                      }
                      if (mounted) {
                        setState(() {});
                      }
                      if (sheet.mounted) _closeSheet(sheet);
                    },
                  ))
              .toList(),
        ),
      );
    } catch (e) {
      _logger.w('Failed to show mentor check-in frequency dialog: $e');
    }
  }

  String _getDailyCapLabel(AppLocalizations l10n) {
    // The overwork guard reads this key through SettingsService: it parses
    // num/String values, rejects negatives and falls back to the conservative
    // cap for unreadable data (#1758, #2942). The typed settings record is
    // read first, so this stays consistent with the typed channel (#414).
    final cap = _readDailyCapMinutes();
    return cap > 0 ? l10n.minutesValue(cap) : l10n.noLimit;
  }

  Future<void> _showDailyCapDialog() async {
    try {
      final current = _readDailyCapMinutes();
      final options = [0, 30, 60, 90, 120, 180, 240];
      final l10n = AppLocalizations.of(context)!;
      showModalBottomSheet(
        context: context,
        builder: (sheet) => ListView(
          children: options
              .map((m) => ListTile(
                    title: Text(m == 0 ? l10n.noLimit : l10n.minutesValue(m)),
                    selected: m == current,
                    trailing: m == current
                        ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary)
                        : null,
                  onTap: () async {
                      final saved = await _persistSettings(
                          SettingsUpdate(dailyCapMinutes: m), l10n);
                      if (saved && sheet.mounted) _closeSheet(sheet);
                    },
                  ))
              .toList(),
        ),
      );
    } catch (e) {
      _logger.w('Failed to show daily cap dialog: $e');
    }
  }

  Future<void> _showAutoBackupDialog() async {
    final l10n = AppLocalizations.of(context)!;
    final options = [
      {'label': l10n.backupIntervalNever, 'value': 0},
      {'label': l10n.backupIntervalDaily, 'value': 1},
      {'label': l10n.backupIntervalWeekly, 'value': 7},
    ];

    try {
      // Malformed persisted values (a non-ISO date, a path from another
      // device) must neither crash this dialog nor silently disable
      // auto-backup (#1488).
      final current = ref.read(settingsProvider).autoBackupIntervalDays;
      final lastBackup = ref.read(settingsRepositoryProvider).lastAutoBackup();
      if (lastBackup.isFailure) {
        _logger.w('Last backup is unknown', lastBackup.error);
      }
      final lastBackupDate = lastBackup.data?.date;
      final lastBackupPathRaw = lastBackup.data?.path;
      // Never trust the persisted absolute path (it can be restored from an
      // edited/foreign backup): re-derive it from the file name inside the
      // app documents directory and only offer sharing when that file
      // actually exists (#1116).
      String? lastBackupPath;
      if (lastBackupPathRaw != null) {
        final documentsDir = await getApplicationDocumentsDirectory();
        if (!mounted) return;
        final resolved = DataBackupService.resolveTrustedBackupPath(
          lastBackupPathRaw,
          documentsDir.path,
        );
        if (resolved != null && File(resolved).existsSync()) {
          lastBackupPath = resolved;
        }
      }
      if (!mounted) return;

      showModalBottomSheet(
        context: context,
        builder: (ctx) => ListView(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 16, top: 16, end: 16, bottom: 8),
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _performAutoBackup();
                },
                icon: const Icon(Icons.backup, size: 18),
                label: Text(l10n.backupNow),
              ),
            ),
            const Divider(),
            if (lastBackupDate != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 16, top: 8, end: 16, bottom: 8),
                child: Text(
                  '${l10n.lastBackup}: ${DateFormat.yMd(l10n.localeName).format(lastBackupDate)}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (lastBackupPath != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 16, top: 0, end: 16, bottom: 8),
                child: TextButton.icon(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(ctx);
                    final failureText = l10n.somethingWentWrong;
                    final backupPath = lastBackupPath;
                    if (backupPath == null) return;
                    final lastBackupFile = XFile(backupPath);
                    final dateLabel = lastBackupDate != null
                        ? DateFormat.yMd(l10n.localeName).format(lastBackupDate)
                        : lastBackupFile.name;
                    Navigator.pop(ctx);
                    try {
                      // XFile has no exists(); length() throws when the
                      // file is missing so the share is not attempted.
                      await lastBackupFile.length();
                      final shareResult = await ShareHelper.shareWithOutcome(
                        ShareParams(
                          sharePositionOrigin: defaultSharePositionOrigin(),
                          files: [lastBackupFile],
                          text: l10n.backupShareText(dateLabel),
                        ),
                      );
                      final message = shareResult.when(
                        success: (outcome) => ShareHelper.outcomeMessage(
                          l10n,
                          outcome,
                          sharedMessage: l10n.backupExported,
                        ),
                        failure: (_) => failureText,
                      );
                      if (message != null) {
                        messenger.showSnackBar(
                          SnackBar(content: Text(message)),
                        );
                      }
                    } catch (e) {
                      _logger.w('Failed to share last backup', e);
                      messenger.showSnackBar(
                        SnackBar(content: Text(failureText)),
                      );
                    }
                  },
                  icon: const Icon(Icons.share, size: 16),
                  label: Text(l10n.shareLastBackup, style: Theme.of(context).textTheme.bodySmall),
                ),
              ),
            ...options.map((opt) {
              final days = opt['value'] as int;
              return ListTile(
                title: Text(opt['label'] as String),
                selected: current == days,
                trailing: current == days
                    ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary)
                    : null,
                onTap: () async {
                  final saved = await _persistSettings(
                      SettingsUpdate(autoBackupIntervalDays: days), l10n);
                  if (saved && ctx.mounted) Navigator.pop(ctx);
                },
              );
            }),
          ],
        ),
      );
    } catch (e) {
      _logger.w('Failed to show auto backup dialog: $e');
    }
  }

  Future<void> _showDailyReminderTimePicker(SettingsBox settings) async {
    final l10n = AppLocalizations.of(context)!;
    final initial = TimeOfDay(hour: settings.dailyReminderHour, minute: settings.dailyReminderMinute);
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      helpText: l10n.dailyReminderTimeHelp,
    );
    if (picked == null) return;
    final saved = await _persistSettings(
      SettingsUpdate(dailyReminderHour: picked.hour, dailyReminderMinute: picked.minute),
      l10n,
    );
    // A failed settings write already shows an error and must never arm
    // the alarm at a time the persisted settings do not have (#2016).
    if (!saved || !mounted) return;

    final notifService = ref.read(notificationServiceProvider);
    notifService.setAppLocalizations(l10n);
    final initResult = await notifService.init();
    if (initResult.isFailure) {
      _logger.w('Failed to initialise notifications for daily reminder', initResult.error);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.somethingWentWrong)),
      );
      // A denied OS permission leaves init failed; re-read it so the
      // blocked-notifications warning can appear (#1444).
      await _refreshNotificationPermission();
      return;
    }

    // The reminder-time tile is only offered while daily reminders
    // are enabled, but re-check the persisted setting so an alarm can
    // never be registered while the feature is switched off.
    if (!mounted) return;
    final persisted = ref.read(settingsProvider);
    if (!persisted.dailyReminderEnabled) {
      final cancelResult = await notifService.cancelNotification(NotificationIds.dailyReminder);
      if (cancelResult.isFailure) {
        _logger.w('Failed to cancel daily reminder', cancelResult.error);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.somethingWentWrong)),
        );
      }
      return;
    }

    final reminderResult = await notifService.showDailyReminder(
      id: NotificationIds.dailyReminder,
      title: l10n.dailyReminderNotificationTitle,
      body: l10n.dailyReminderNotificationBody,
      remindAt: TimeOfDay(hour: persisted.dailyReminderHour, minute: persisted.dailyReminderMinute),
    );
    if (reminderResult.isFailure) {
      _logger.w('Failed to schedule daily reminder', reminderResult.error);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.somethingWentWrong)),
      );
    }
  }

  void _showBreakDurationDialog(int currentSeconds) {
    final l10n = AppLocalizations.of(context)!;
    final options = [60, 120, 180, 300, 420, 600, 900];
    showModalBottomSheet(
      context: context,
      builder: (sheet) => ListView(
        children: options
            .map((s) => ListTile(
                  title: Text(l10n.minutesValue(s ~/ 60)),
                  selected: s == currentSeconds,
                  trailing: s == currentSeconds
                      ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary)
                      : null,
                  onTap: () async {
                    final saved = await _persistSettings(SettingsUpdate(breakDurationSeconds: s), l10n);
                    if (saved && sheet.mounted) _closeSheet(sheet);
                  },
                ))
            .toList(),
      ),
    );
  }

  void _showSrMinIntervalDialog() {
    final l10n = AppLocalizations.of(context)!;
    final current = ref.read(settingsProvider).srMinIntervalDays;
    final options = [1, 2, 3, 5, 7, 14, 30];
    showModalBottomSheet(
      context: context,
      builder: (sheet) => ListView(
        children: options
            .map((d) => ListTile(
                  title: Text(l10n.daysCount(d)),
                  selected: d == current,
                  trailing: d == current
                      ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary)
                      : null,
                  onTap: () async {
                    final saved = await _persistSettings(
                        SettingsUpdate(srMinIntervalDays: d), l10n);
                    if (saved && sheet.mounted) _closeSheet(sheet);
                  },
                ))
            .toList(),
      ),
    );
  }

  void _showSrMaxIntervalDialog() {
    final l10n = AppLocalizations.of(context)!;
    final current = ref.read(settingsProvider).srMaxIntervalDays;
    final options = [30, 60, 90, 180, 365];
    showModalBottomSheet(
      context: context,
      builder: (sheet) => ListView(
        children: options
            .map((d) => ListTile(
                  title: Text(l10n.daysCount(d)),
                  selected: d == current,
                  trailing: d == current
                      ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary)
                      : null,
                  onTap: () async {
                    final saved = await _persistSettings(
                        SettingsUpdate(srMaxIntervalDays: d), l10n);
                    if (saved && sheet.mounted) _closeSheet(sheet);
                  },
                ))
            .toList(),
      ),
    );
  }

  String _getDailyReviewLimitLabel(AppLocalizations l10n) {
    final limit = ref.watch(settingsProvider).srDailyReviewLimit;
    return limit == 0 ? l10n.noLimit : l10n.questionsCount(limit);
  }

  void _showSrDailyReviewLimitDialog() {
    final l10n = AppLocalizations.of(context)!;
    final current = ref.read(settingsProvider).srDailyReviewLimit;
    final options = [0, 5, 10, 15, 20, 30, 50];
    showModalBottomSheet(
      context: context,
      builder: (sheet) => ListView(
        children: options
            .map((d) => ListTile(
                  title: Text(d == 0 ? l10n.noLimit : l10n.questionsCount(d)),
                  selected: d == current,
                  trailing: d == current
                      ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary)
                      : null,
                  onTap: () async {
                    final saved = await _persistSettings(
                        SettingsUpdate(srDailyReviewLimit: d), l10n);
                    if (saved && sheet.mounted) _closeSheet(sheet);
                  },
                ))
            .toList(),
      ),
    );
  }

  void _showSessionDurationDialog(int currentMinutes) {
    final l10n = AppLocalizations.of(context)!;
    final options = [15, 30, 45, 60, 90];
    showModalBottomSheet(
      context: context,
      builder: (sheet) => ListView(
        children: options
            .map((m) => ListTile(
                  title: Text(l10n.minutesValue(m)),
                  selected: m == currentMinutes,
                  trailing: m == currentMinutes
                      ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary)
                      : null,
                  onTap: () async {
                    final saved = await _persistSettings(SettingsUpdate(sessionDurationMinutes: m), l10n);
                    if (saved && sheet.mounted) _closeSheet(sheet);
                  },
                ))
            .toList(),
      ),
    );
  }

  void _showAnalytics(StudyTotals totals) {
    final l10n = AppLocalizations.of(context)!;
    showModalBottomSheet(
      context: context,
      builder: (_) => Padding(
        padding: ResponsiveUtils.screenPadding(context),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(l10n.sessionsLabel), subtitle: Text(formatCompactNumber(totals.sessions, l10n.localeName))),
          ListTile(title: Text(l10n.questionsLabel), subtitle: Text(formatCompactNumber(totals.questions, l10n.localeName))),
        ]),
      ),
    );
  }

  Future<void> _exportBackup() async {
    final l10n = AppLocalizations.of(context)!;

    if (!mounted) return;
    final exportMode = await showDialog<_BackupExportMode>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(l10n.exportBackup),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.backupContainsSensitiveData),
            const SizedBox(height: 8),
            Text(
              l10n.apiKeyPlaintextWarning,
              style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.cancel),
          ),
          // Explicit opt-in for the risky path: the primary action below is
          // the safe one, so including credentials must be labelled as such.
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () =>
                Navigator.pop(ctx, _BackupExportMode.includeSensitive),
            child: Text(l10n.includeSensitiveData),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(ctx, _BackupExportMode.excludeSensitive),
            child: Text(l10n.exportBackup),
          ),
        ],
      ),
    );

    // null = cancelled; excludeSensitive = primary action (strip credentials);
    // includeSensitive = explicit opt-in that keeps the second warning.
    if (exportMode == null || !mounted) return;

    try {
      var snapshot = _collectAllBoxData(
          excludeSensitive: exportMode == _BackupExportMode.excludeSensitive);
      if (snapshot.isFailure) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                l10n.backupExportFailedWithError(snapshot.error ?? l10n.somethingWentWrong),
              ),
            ),
          );
        }
        return;
      }
      var boxData = snapshot.data!.boxData;

      // Excluding sensitive data is handled by the service: the profile PII
      // box is dropped and credential material is stripped from the settings
      // box, whose preferences (theme, font, accessibility, prep budget)
      // stay restorable (#2262, #2077). The safe export is the primary action
      // (#3434); the full export keeps its explicit second warning.
      if (exportMode == _BackupExportMode.includeSensitive) {
        final proceed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.exportBackup),
            content: Text(l10n.backupContainsSensitiveData),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l10n.exportBackup),
              ),
            ],
          ),
        );
        if (proceed != true || !mounted) return;
        snapshot = _collectAllBoxData();
        if (snapshot.isFailure) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  l10n.backupExportFailedWithError(snapshot.error ?? l10n.somethingWentWrong),
                ),
              ),
            );
          }
          return;
        }
        boxData = snapshot.data!.boxData;
      }

      // Warn before exporting a snapshot with unopened boxes instead of
      // silently sharing a partial backup (#2210).
      final skippedBoxes = snapshot.data!.skippedBoxes;
      if (skippedBoxes.isNotEmpty) {
        final proceed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.exportBackup),
            content: Text(l10n.backupPartialWarning(skippedBoxes.join(', '))),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l10n.exportBackup),
              ),
            ],
          ),
        );
        if (proceed != true || !mounted) return;
      }

      // Unreadable individual records are contained, but the user must know
      // before sharing a backup that silently misses them (#3326).
      final unreadableRecords = snapshot.data!.unreadableRecords;
      if (unreadableRecords.isNotEmpty) {
        final records = unreadableRecords.entries
            .map((entry) => '${entry.key}: ${entry.value.join(', ')}')
            .join('; ');
        final proceed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.exportBackup),
            content: Text(l10n.backupUnreadableRecordsWarning(records)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l10n.exportBackup),
              ),
            ],
          ),
        );
        if (proceed != true || !mounted) return;
      }

      final backupService = ref.read(dataBackupServiceProvider);
      int totalRecords = 0;
      for (final records in boxData.values) {
        totalRecords += records.length;
      }
      final boxCount = boxData.length;

      final boxSummaries = boxData.entries
          .where((e) => e.value.isNotEmpty)
          .map((e) => '${_boxDisplayName(e.key)}: ${l10n.recordCount(e.value.length)}')
          .toList()
        ..sort();
      final encryptionPassword = await showDialog<String>(
        context: context,
        builder: (ctx) {
          var password = '';
          var confirmation = '';
          var revealPassword = false;
          String? passwordError;
          String? confirmationError;
          return StatefulBuilder(
            builder: (ctx, setInnerState) {
              void clearErrors() {
                passwordError = null;
                confirmationError = null;
              }

              void submitPassword() {
                final tooShort = password.isNotEmpty &&
                    password.length < _minBackupPasswordLength;
                final mismatch = !tooShort && password != confirmation;
                setInnerState(() {
                  passwordError = tooShort
                      ? l10n.backupPasswordTooShort(_minBackupPasswordLength)
                      : null;
                  confirmationError =
                      mismatch ? l10n.backupPasswordMismatch : null;
                });
                if (!tooShort && !mismatch) {
                  Navigator.pop(ctx, password);
                }
              }

              return AlertDialog(
                title: Text(l10n.exportBackup),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l10n.recordCount(totalRecords)),
                      const SizedBox(height: 8),
                      Text(
                        l10n.boxCountLabel(boxCount),
                        style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (exportMode == _BackupExportMode.excludeSensitive) ...[
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Theme.of(ctx).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.info_outline, size: 16, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  l10n.sensitiveDataWillBeExcluded,
                                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (exportMode == _BackupExportMode.includeSensitive) ...[
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Theme.of(ctx).colorScheme.errorContainer.withValues(alpha: 0.3),
                            borderRadius: AppRadius.circularSm,
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.warning_amber, size: 16, color: Theme.of(ctx).colorScheme.error),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  l10n.apiKeyPlaintextWarning,
                                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                                    color: Theme.of(ctx).colorScheme.error,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (boxSummaries.length <= 20)
                        ...boxSummaries.take(20).map((s) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 1),
                          child: Text(s, style: Theme.of(ctx).textTheme.bodySmall),
                        ))
                      else ...[
                        ...boxSummaries.take(19).map((s) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 1),
                          child: Text(s, style: Theme.of(ctx).textTheme.bodySmall),
                        )),
                        Text(
                          l10n.andMoreCount(boxSummaries.length - 19),
                          style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      const Divider(),
                      const SizedBox(height: 8),
                      TextField(
                        decoration: InputDecoration(
                          labelText: l10n.backupEncryptionPassword,
                          hintText: l10n.backupEncryptionPasswordHint,
                          border: const OutlineInputBorder(),
                          errorText: passwordError,
                          suffixIcon: IconButton(
                            tooltip: revealPassword ? l10n.hidePassword : l10n.showPassword,
                            icon: Icon(revealPassword ? Icons.visibility_off : Icons.visibility),
                            onPressed: () =>
                                setInnerState(() => revealPassword = !revealPassword),
                          ),
                        ),
                        obscureText: !revealPassword,
                        onChanged: (v) => setInnerState(() {
                          password = v;
                          clearErrors();
                        }),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        decoration: InputDecoration(
                          labelText: l10n.backupPasswordConfirm,
                          border: const OutlineInputBorder(),
                          errorText: confirmationError,
                        ),
                        obscureText: !revealPassword,
                        onChanged: (v) => setInnerState(() {
                          confirmation = v;
                          clearErrors();
                        }),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(l10n.cancel),
                  ),
                  FilledButton(
                    onPressed: submitPassword,
                    child: Text(l10n.exportBackup),
                  ),
                ],
              );
            },
          );
        },
      );
      if (encryptionPassword == null || !mounted) return;

      final effectivePassword = encryptionPassword.isEmpty ? null : encryptionPassword;

      final result = await backupService.exportAllData(
        boxData: boxData,
        encryptionPassword: effectivePassword,
      );
      if (result.isSuccess) {
        final filePath = result.data;
        if (filePath == null || filePath.isEmpty) {
          _logger.w('Backup export returned null payload');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                  content: Text(l10n.backupExportFailedWithError(
                      result.error ?? l10n.somethingWentWrong))),
            );
          }
          return;
        }
        var sizeStr = '';
        if (kIsWeb) {
          sizeStr = _formatFileSize(0, l10n);
        } else {
          try {
            final fileSize = await XFile(filePath).length();
            sizeStr = _formatFileSize(fileSize, l10n);
          } catch (e) {
            // The backup file was written; an unreadable size must neither
            // turn the export into a failure nor block sharing (#2199).
            _logger.w('Could not read backup file size', e);
          }
        }
        final shareText = l10n.exportBackup;
        // The export lives in the temp directory; delete it once the
        // share completes so the full backup does not linger there. A
        // failed share keeps the file so the user can retry (#921).
        final shareResult = await backupService.shareBackupFileAndCleanup(
          filePath: filePath,
          share: () => ShareHelper.shareWithOutcome(
            ShareParams(
              sharePositionOrigin: defaultSharePositionOrigin(),
              files: [XFile(filePath)],
              text: '$shareText — ${DateTime.now().toIso8601String().substring(0, 10)}'
                  ' — ${l10n.recordCount(totalRecords)}${sizeStr.isEmpty ? '' : ', $sizeStr'}',
            ),
          ),
        );
        if (shareResult.isFailure) {
          _logger.w('Backup share failed', shareResult.error);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                // The backup file exists: report the share failure, not an
                // export failure, and keep the path so the user can retry
                // (#2199).
                content: Text(l10n.backupCreatedShareFailed(filePath)),
              ),
            );
          }
        } else if (mounted) {
          // A dismissed share sheet is not a completed backup (#1334).
          final message = ShareHelper.outcomeMessage(
            l10n,
            shareResult.data!,
            sharedMessage: l10n.backupExported,
          );
          if (message != null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(message)),
            );
          }
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text(result.error == DataBackupService.backupTooLarge
                    ? l10n.backupExportTooLarge
                    : l10n.backupExportFailedWithError(
                        result.error ?? l10n.somethingWentWrong))),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        _logger.w('Backup export failed', e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.backupExportFailedWithError(l10n.somethingWentWrong))),
        );
      }
    }
  }

  String _boxDisplayName(String boxName) =>
      backupBoxDisplayName(AppLocalizations.of(context)!, boxName);

  Future<void> _importBackup({String? filePath}) async {
    if (_importInProgress) return;
    setState(() => _importInProgress = true);
    try {
      await _runImportBackup(filePath: filePath);
    } finally {
      if (mounted) setState(() => _importInProgress = false);
    }
  }

  /// Dialog sentinel returned by the local-backup chooser when the user
  /// wants the system picker instead of a listed generation. Not a file
  /// path.
  static const String _browseBackupsChoice = '\u0000browse';

  /// Post-reset restore entry (#3403, #3772): the auto-backup pointer lived
  /// in the settings box, which the key-loss reset deletes, and on mobile
  /// the system picker cannot reach the app-private documents directory.
  /// Offer the app's own backup generations first; an empty list is shown
  /// explicitly instead of opening a picker that cannot find them. Falls
  /// back to the picker when the directory cannot be listed.
  Future<void> _offerLocalBackups() async {
    final l10n = AppLocalizations.of(context)!;
    final backupService = ref.read(dataBackupServiceProvider);
    final listed = await backupService.listLocalBackupGenerations();
    if (!mounted) return;
    if (listed.isFailure) {
      _logger.w('Could not list local backup generations', listed.error);
      await _importBackup();
      return;
    }
    final backups = listed.data!;
    final selected = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.restoreBackup),
        content: backups.isEmpty
            ? Text(l10n.noLocalBackupsFound)
            : SizedBox(
                width: double.maxFinite,
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: backups.length,
                  itemBuilder: (ctx, index) {
                    final backup = backups[index];
                    final date = DateFormat.yMd(l10n.localeName)
                        .add_jm()
                        .format(backup.modified);
                    return ListTile(
                      leading: const Icon(Icons.restore_page),
                      title: Text(date),
                      subtitle: Text(
                        index == 0
                            ? '${backup.name} · ${l10n.latestBackupLabel}'
                            : backup.name,
                      ),
                      onTap: () => Navigator.pop(ctx, backup.path),
                    );
                  },
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, _browseBackupsChoice),
            child: Text(l10n.browseFiles),
          ),
        ],
      ),
    );
    if (!mounted || selected == null) return;
    if (selected == _browseBackupsChoice) {
      await _importBackup();
    } else {
      await _importBackup(filePath: selected);
    }
  }

  Future<void> _runImportBackup({String? filePath}) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      var selectedPath = filePath;
      if (selectedPath == null) {
        final pickResult = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['json', 'skbak'],
          dialogTitle: l10n.selectBackupFile,
        );
        if (pickResult == null || pickResult.files.isEmpty) return;
        selectedPath = pickResult.files.single.path;
        if (selectedPath == null) return;
      }
      // The picker can stay pending arbitrarily long; the screen may have
      // been popped while it was open, so `ref` is no longer usable here.
      if (!mounted) return;

      final backupService = ref.read(dataBackupServiceProvider);
      var result = await backupService.restoreData(selectedPath);
      if (_backupPasswordRequired(result)) {
        if (!mounted) return;
        var password = '';
        final enteredPassword = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.importBackup),
            content: TextField(
              autofocus: true,
              obscureText: true,
              decoration: InputDecoration(labelText: l10n.restoreBackupPassword),
              onChanged: (value) => password = value,
              onSubmitted: (value) => Navigator.pop(ctx, value),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, password),
                child: Text(l10n.importBackup),
              ),
            ],
          ),
        );
        if (enteredPassword == null || !mounted) return;
        result = await backupService.restoreData(
          selectedPath,
          encryptionPassword: enteredPassword,
        );
      }
      if (result.isFailure) {
        if (mounted) {
          final error = result.error;
          final message =
              result.failure == null &&
                  error == DataBackupService.invalidBackupFormat
              ? l10n.invalidBackupFile
              : l10n.invalidBackupFileWithError(
                  _failureText(
                      l10n,
                      error == null ? null : _localizedBackupError(l10n, error),
                      result.failure),
                );
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message)),
          );
        }
        return;
      }

      final backupData = result.data;
      if (backupData == null) {
        _logger.w('Backup restore returned null payload');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(l10n.invalidBackupFileWithError(l10n.somethingWentWrong)),
          ));
        }
        return;
      }
      // Keep the sections that cannot be restored instead of silently
      // dropping them: an older backup may carry legacy boxes
      // (student_id, db_version) or boxes this device never opened, and the
      // user must be told which sections were skipped (#593). Legacy
      // identity boxes stay non-restorable here (#2358) but are now named.
      final data = <String, List<Map<String, dynamic>>>{};
      final unavailableBoxes = <String>[];
      backupData.forEach((name, records) {
        if (DataBackupService.legacyBackupBoxes.contains(name)) {
          // Legacy identity boxes are dropped without being offered (#2358):
          // restoring them could overwrite the device student id or schema
          // version, and applyRestore skips them as no-ops too.
          return;
        }
        if (HiveBoxNames.allBackupBoxes.contains(name) && Hive.isBoxOpen(name)) {
          data[name] = records;
        } else {
          unavailableBoxes.add(name);
        }
      });
      if (!mounted) return;
      if (unavailableBoxes.isNotEmpty) {
        _logger.w(
          'Backup sections skipped (unsupported or box not open): '
          '${unavailableBoxes.join(', ')}',
        );
      }
      if (data.isEmpty) {
        // An all-filtered backup is not a corrupt file: report exactly which
        // sections cannot be restored here instead of a generic error. A
        // legacy-only backup names nothing unavailable (those boxes are
        // dropped deliberately, #2358), so it keeps the generic message.
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            unavailableBoxes.isEmpty
                ? l10n.invalidBackupFileWithError(l10n.somethingWentWrong)
                : l10n.importNoSupportedBoxes(
                    unavailableBoxes.map(_boxDisplayName).join(', '),
                  ),
          ),
        ));
        return;
      }

      // Show selective restore dialog
      final selectedBoxes = await _showSelectiveRestoreDialog(
        l10n,
        data,
        unavailableBoxes: unavailableBoxes,
      );
      if (selectedBoxes == null || selectedBoxes.isEmpty || !mounted) return;

      // Filter data to only selected boxes
      final filteredData = <String, List<Map<String, dynamic>>>{};
      for (final box in selectedBoxes) {
        final records = data[box];
        if (records != null) {
          filteredData[box] = records;
        }
      }

      if (filteredData.isEmpty) return;

      if (!mounted) return;
      final restoreMethod = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.importConfirmTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.selectedBoxesWillBeOverwritten),
              if (selectedBoxes.contains(HiveBoxNames.settings)) ...[
                const SizedBox(height: 12),
                Text(l10n.restoreKeepsLocalApiEndpoint),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10n.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'merge'),
              child: Text(l10n.mergeRestore),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'overwrite'),
              child: Text(l10n.overwriteRestore),
            ),
          ],
        ),
      );

      if (restoreMethod == null || !mounted) return;

      // Check for studentId mismatch (M2). Deriving from storage keys as
      // well as `studentId` fields covers selective restores of only
      // plan_context/agent_memory, whose records carry no studentId field
      // but whose keys embed the previous id.
      final backupStudentId =
          DataBackupService.deriveBackupStudentId(filteredData);
      final studentIdResult = ref.read(studentIdServiceProvider).getStudentId();
      if (studentIdResult.isFailure) {
        // A failed read must never degrade to '' : the import would relabel
        // every record (and the remap keys) under an empty student (#2390).
        _logger.w(
          'Could not read the current student id; aborting the import',
          studentIdResult.error,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                l10n.importFailedWithError(
                  studentIdResult.error ?? l10n.somethingWentWrong,
                ),
              ),
            ),
          );
        }
        return;
      }
      // Never reconcile against an empty id: a failed lookup used to become
      // '' and accepting the mismatch dialog rewrote every studentId to ''
      // (corrupting derived mastery keys like '_<topicId>') (#330). Master
      // aborts on failure above (#2390); an empty success (unreachable via
      // StudentIdService, which fails on a missing id) skips the remap and
      // the import proceeds with the backup's own ids untouched.
      final currentStudentId = studentIdResult.requireData();
      if (backupStudentId != null && currentStudentId.isEmpty) {
        _logger.w('Current student id is empty; skipping the student-id remap');
      }
      final idMismatch = backupStudentId != null &&
          backupStudentId.isNotEmpty &&
          currentStudentId.isNotEmpty &&
          backupStudentId != currentStudentId;

      // Storage keys derived from the previous student id (availability and
      // plan-context entries, agent-memory keys). Passed to applyRestore so
      // restored records land under the current id instead of becoming
      // invisible under the old one.
      ({String previousId, String currentId})? studentIdRemap;
      if (idMismatch) {
        studentIdRemap =
            (previousId: backupStudentId, currentId: currentStudentId);
      }

      if (idMismatch) {
        final reconcileStudentId = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.importConfirmTitle),
            content: Text(
              '${l10n.importPreview(1, 1)}\n\n'
              '${l10n.studentIdMismatchTitle}\n'
              '${l10n.studentIdMismatchBody(currentStudentId, backupStudentId)}\n\n'
              '${l10n.studentIdMismatchAction}',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l10n.importBackup),
              ),
            ],
          ),
        );
        if (reconcileStudentId != true || !mounted) return;

        DataBackupService.reassignOwner(
          filteredData,
          ownerId: backupStudentId,
          currentId: currentStudentId,
        );
      }

      // Captured before the restore: it describes the local configuration
      // that the restore keeps (and that a backup key must not be paired
      // with, #828), not the post-restore record.
      final preservesLocalCredentials =
          backupService.preservesLocalCredentialSettings();
      final restore = await backupService.applyRestore(
        filteredData,
        merge: restoreMethod == 'merge',
        deserialize: DataBackupService.decodeBackupRecord,
        studentIdRemap: studentIdRemap,
      );
      if (restore.isFailure) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(l10n.importFailedWithError(
                _failureText(l10n, restore.error, restore.failure))),
          ));
        }
        return;
      }
      // The legacy session migration already ran inside applyRestore
      // (DatabaseMigration.resumeSessionMigrationAfterRestore): a v1 backup
      // restores legacy session boxes while db_version is device state, so
      // the service clears the one-shot flag and re-runs it exactly once.
      final restored = restore.data!;

      // A legacy settings record may still carry plaintext API keys: older
      // builds persisted them in the settings JSON. Move them into secure
      // storage once the restore actually rewrote the record without them,
      // so a backup restore cannot silently discard the keys (#1371).
      // A merge restore skips the settings record (its key always exists) and
      // a failed restore returns above, so in both cases the current keys
      // stay untouched (#3368).
      if (restoreMethod != 'merge') {
        final legacyCredentials = DataBackupService.extractLegacyCredentials(
          filteredData[HiveBoxNames.settings] ?? const [],
        );
        if (legacyCredentials.isNotEmpty && preservesLocalCredentials) {
          // The restore keeps the local endpoint/provider/model (#828): the
          // backup's key would not belong to them, so the local key stays
          // in secure storage instead.
          _logger.w(
            'Skipped legacy API key import during restore: the local '
            'endpoint and provider are kept, so the backup key does not '
            'belong to them',
          );
        } else if (legacyCredentials.isNotEmpty) {
          final secure = ref.read(secureApiKeyServiceProvider);
          for (final entry in legacyCredentials.entries) {
            final saved = entry.key == 'apiKey'
                ? await secure.saveApiKey(entry.value)
                : await secure.saveBackupApiKey(entry.value);
            if (saved.isFailure) {
              _logger.w(
                'Failed to preserve legacy ${entry.key} after restore',
                saved.error,
              );
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(l10n.legacyApiKeysNotPreserved(
                    saved.error ?? l10n.somethingWentWrong,
                  )),
                ));
              }
              break;
            }
          }
        }
      }
      if (mounted) {
        // One shared account-scoped invalidation list: the same providers are
        // dropped on sign-out and delete-account (see llm_config_reset.dart).
        invalidateAccountScopedProviders(ref, currentStudentId);
        // The prep budget lives in the settings box, so the restored keys
        // leave the cached controller stale: without this the next toggle
        // would persist the pre-import state over the restored values (#2078).
        ref.invalidate(prepBudgetSettingsProvider);
        ref.invalidate(prepBudgetLoadErrorProvider);
        // Reload every live owner of a restored box: its cached copy is
        // stale and its next save would rewrite the box from memory,
        // dropping the restored records (#557).
        await BoxOwnerRegistry.reloadFor(filteredData.keys);
        if (!mounted) return;
        if (restored.allSkipped) {
          // Nothing was written (an all-skipped merge): reporting the
          // backup counts as a success would hide the dropped records.
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.importNothingRestored)),
          );
          return;
        }
        final migrationError = restored.migrationError;
        if (migrationError != null) {
          // The data is restored but legacy sessions could not be migrated:
          // the providers above are already invalidated, so report the
          // partial success instead of a clean import.
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.importRestoredWithMigrationError(migrationError)),
            ),
          );
          return;
        }
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.importSuccess),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.importRestoredRecords(restored.appliedRecords)),
                if (restored.skippedRecords > 0) ...[
                  const SizedBox(height: 4),
                  Text(l10n.importSkippedRecords(restored.skippedRecords)),
                ],
                if (restored.skippedBoxes.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(l10n.importSkippedBoxes(restored.skippedBoxes.join(', '))),
                ],
                const SizedBox(height: 12),
                Text(
                  l10n.importRestartHint,
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            actions: [
              FilledButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  Navigator.of(context).popUntil((route) => route.isFirst);
                },
                child: Text(l10n.close),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        _logger.w('Import backup failed', e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.importFailedWithError(l10n.somethingWentWrong))),
        );
      }
    }
  }

  Future<Set<String>?> _showSelectiveRestoreDialog(
      AppLocalizations l10n, Map<String, List<Map<String, dynamic>>> data,
      {List<String> unavailableBoxes = const []}) async {
    final allKeys = data.keys.toList();
    // Legacy identity boxes only restore as no-ops: deselect them so the
    // default selection is a real restore (#2358).
    final selected = Set<String>.from(
      allKeys.where((key) => !DataBackupService.legacyBackupBoxes.contains(key)),
    );

    return showDialog<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInnerState) => AlertDialog(
          title: Text(l10n.selectBoxesToRestore),
          content: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Wrap, not Row: at large text scales or in long locales the
                // two bulk-selection actions do not fit one 375dp dialog line
                // (#3511) - they stack instead of overflowing.
                Wrap(
                  children: [
                    TextButton(
                      onPressed: () => setInnerState(() => selected.addAll(allKeys)),
                      child: Text(l10n.selectAll),
                    ),
                    TextButton(
                      onPressed: () => setInnerState(() => selected.clear()),
                      child: Text(l10n.deselectAll),
                    ),
                  ],
                ),
                const Divider(),
                ...allKeys.map((key) {
                  final records = data[key] ?? const <Map<String, dynamic>>[];
                  return CheckboxListTile(
                    title: Text(_boxDisplayName(key)),
                    subtitle: Text(l10n.recordCount(records.length)),
                    value: selected.contains(key),
                    onChanged: (v) {
                      setInnerState(() {
                        if (v == true) {
                          selected.add(key);
                        } else {
                          selected.remove(key);
                        }
                      });
                    },
                  );
                }),
                // Sections present in the backup that cannot be restored on
                // this device stay visible (disabled) so the user knows what
                // was skipped instead of losing them silently (#593).
                ...unavailableBoxes.map((key) => CheckboxListTile(
                      title: Text(_boxDisplayName(key)),
                      subtitle: Text(l10n.importSectionUnavailable),
                      value: false,
                      onChanged: null,
                    )),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: selected.isNotEmpty ? () => Navigator.pop(ctx, selected) : null,
              child: Text(l10n.importBackup),
            ),
          ],
        ),
      ),
    );
  }

  Result<BackupSnapshot> _collectAllBoxData({bool excludeSensitive = false}) {
    final service = ref.read(dataBackupServiceProvider);
    return service.collectAllBoxData(excludeSensitive: excludeSensitive);
  }

  void _showTokenUsageDetails() {
    final l10n = AppLocalizations.of(context)!;
    final meter = ref.read(llmUsageMeterProvider);
    final totalTokens = meter.getTotalTokens();
    final totalCost = meter.getTotalCost();
    final avgCost = totalTokens > 0 ? (totalCost / totalTokens * 1000) : 0.0;
    final perFeature = meter.getTotalTokensPerFeature();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.tokenUsageSummary),
        content: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.usageSummary(
                formatCurrency(totalCost, l10n.localeName),
                formatDecimal(totalTokens.toDouble(), l10n.localeName, minFractionDigits: 0),
                formatDecimal(avgCost, l10n.localeName, minFractionDigits: 4, maxFractionDigits: 6),
              )),
              const SizedBox(height: 16),
              if (perFeature.isNotEmpty) ...[
                const Divider(),
                ...perFeature.entries.map((e) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(child: Text(tokenUsageFeatureLabel(e.key, l10n))),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          l10n.tokensLabel(
                            formatDecimal(e.value.toDouble(), l10n.localeName, minFractionDigits: 0),
                          ),
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ],
                  ),
                )),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.close),
          ),
        ],
      ),
    );
  }

  Future<void> _showSignOutDialog() async {
    final l10n = AppLocalizations.of(context)!;
    var clearData = false;
    var backupFirst = false;

    final result = await showDialog<_SignOutResult>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInnerState) => AlertDialog(
          scrollable: true,
          title: Text(l10n.signOut),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.signOutConfirmation),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.tertiaryContainer.withValues(alpha: 0.3),
                  borderRadius: AppRadius.circularSm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.info_outline, size: 16, color: Theme.of(ctx).colorScheme.tertiary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              l10n.signOutClearList,
                              style: Theme.of(ctx).textTheme.bodySmall?.copyWith(fontWeight: AppWeight.emphasis),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '• ${l10n.signOutClearsApiKey}\n• ${l10n.signOutClearsAiModel}',
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      // With "Clear all data" checked the dialog must not keep
                      // claiming study data is preserved (#1442).
                      Row(
                        children: [
                          Icon(
                            clearData ? Icons.warning_amber_outlined : Icons.check_circle_outline,
                            size: 16,
                            color: clearData
                                ? Theme.of(ctx).colorScheme.error
                                : Theme.of(ctx).colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              clearData ? l10n.signOutRemovesAllData : l10n.signOutPreservesStudyData,
                              style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                                color: clearData
                                    ? Theme.of(ctx).colorScheme.error
                                    : Theme.of(ctx).colorScheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                ),
              ),
              const SizedBox(height: 12),
              const Divider(),
              CheckboxListTile(
                title: Text(l10n.signOutClearAllData),
                subtitle: Text(l10n.signOutRemovesAllData),
                value: clearData,
                onChanged: (v) => setInnerState(() {
                  clearData = v ?? false;
                  if (!clearData) backupFirst = false;
                }),
              ),
              if (clearData)
                CheckboxListTile(
                  title: Text(l10n.signOutBackupBeforeSignOut),
                  subtitle: Text(l10n.signOutCreatesBackupFile),
                  value: backupFirst,
                  onChanged: (v) =>
                      setInnerState(() => backupFirst = v ?? false),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, _SignOutResult.cancelled), child: Text(l10n.cancel)),
            FilledButton(
              onPressed: () => Navigator.pop(
                ctx,
                clearData
                    ? (backupFirst ? _SignOutResult.signOutBackupAndClear : _SignOutResult.signOutAndClear)
                    : _SignOutResult.signOutOnly,
              ),
              style: AppTheme.destructiveButtonStyle(ctx),
              child: Text(l10n.signOut),
            ),
          ],
        ),
      ),
    );
    if (result == null || result == _SignOutResult.cancelled) return;

    if (!mounted) return;
    if (result == _SignOutResult.signOutBackupAndClear &&
        !await _performAutoBackup()) {
      return;
    }
    if (!mounted) return;

    // The steps that can be redone run first: study data is purged last, so a
    // sign-out that stops part-way never costs the student their work.
    final keysCleared = await ref.read(secureApiKeyServiceProvider).clearAll();
    if (!mounted) return;
    if (keysCleared.isFailure) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.somethingWentWrong)),
      );
      return;
    }

    final clearedSettings = await ref.read(settingsProvider.notifier).updateSettings(const SettingsUpdate(
      apiKey: '',
      selectedModel: '',
      taskModelConfig: TaskModelConfig(),
      backupApiKey: '',
      backupModel: '',
    ));
    if (!mounted) return;
    if (clearedSettings.isFailure) {
      _logger.w('Failed to clear settings on sign out', clearedSettings.error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.somethingWentWrong)),
      );
      return;
    }
    resetAccountScopedState(
      ref,
      currentStudentId: ref.read(studentIdServiceProvider).getStudentId().data ?? '',
    );

    if (result == _SignOutResult.signOutAndClear ||
        result == _SignOutResult.signOutBackupAndClear) {
      // Scheduled reminders live in the OS, not in Hive: cancelling them is
      // a redoable step, so it runs before the study-data purge below and
      // aborts the purge when it fails (#1837).
      final notificationsCancelled =
          await ref.read(notificationServiceProvider).cancelAll();
      if (!mounted) return;
      if (notificationsCancelled.isFailure) {
        _logger.w(
          'Failed to cancel scheduled notifications on sign out',
          notificationsCancelled.error,
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.somethingWentWrong)),
        );
        return;
      }
      // Both histories rewrite their whole box. Drain queued writes before
      // taking the clear snapshot and retire the old instances only on success (#607).
      final meter = ref.read(llmUsageMeterProvider);
      final manager = ref.read(llmTaskManagerProvider);
      final backup = ref.read(dataBackupServiceProvider);
      await Future.wait([meter.ready, manager.ready]);
      await Future.wait([meter.persistenceComplete, manager.persistenceComplete]);
      final cleared = await backup.clearStudyData();
      if (cleared.isSuccess) {
        meter.detachAfterClear();
        manager.detachAfterClear();
      }
      if (!mounted) return;
      if (cleared.isFailure) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.clearStudyDataFailed(cleared.error ?? l10n.somethingWentWrong))),
        );
        return;
      }
      ref.invalidate(llmUsageMeterProvider);
      ref.invalidate(llmTaskManagerProvider);
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.signOutComplete)));
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _showOnboardingTour(BuildContext context) async {
    // Do not reset the persisted flags first: dismissing the tour
    // (back/Escape is vetoed by the dialog's PopScope, but a failed
    // write or a future cancel path must also be safe) would otherwise
    // silently clear a completion the student already earned and
    // re-show onboarding on the next launch (#424). The dialog's own
    // Skip/Get Started actions re-record the flags when used.
    // Onboarding pops with `true` on completion, returning here to
    // Settings instead of pushing a Dashboard route.
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const OnboardingDialog(),
    );
  }

}

enum _SignOutResult { cancelled, signOutOnly, signOutAndClear, signOutBackupAndClear }

final AboutVersionResolver _aboutVersionResolver = AboutVersionResolver();

void _showAboutDialog(BuildContext context) async {
  final l10n = AppLocalizations.of(context)!;
  // Never fabricate a version (#1877): the resolver shows a neutral label
  // while package info is unavailable and caches the real value once the
  // platform lookup completes.
  final version = await _aboutVersionResolver.resolve(l10n.aboutVersion);
  if (!context.mounted) return;
  showDialog(
    context: context,
    builder: (_) => AboutDialog(
      applicationName: l10n.aboutApplicationName,
      applicationVersion: version,
      applicationLegalese: l10n.aboutLegalese,
    ),
  );
}

class _AiModelLoadingSheet extends StatefulWidget {
  final String apiKey;
  final String currentModel;
  final LlmProvider llmProvider;
  final String apiBaseUrl;
  final String localeName;
  final Future<bool> Function(String modelId) onModelSelected;

  const _AiModelLoadingSheet({
    required this.apiKey,
    required this.currentModel,
    required this.llmProvider,
    this.apiBaseUrl = '',
    required this.localeName,
    required this.onModelSelected,
  });

  @override
  State<_AiModelLoadingSheet> createState() => _AiModelLoadingSheetState();
}

class _AiModelLoadingSheetState extends State<_AiModelLoadingSheet> {
  static final Logger _logger = const Logger('AiModelLoadingSheet');
  // Owned by the sheet state so every opening starts with an empty filter
  // instead of reusing the previous search (#2388).
  final TextEditingController _searchController = TextEditingController();
  List<_ModelItem>? _models;
  String? _error;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadModels();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadModels() async {
    // Retry must return to the loading state and drop the previous error:
    // otherwise a successful retry still renders the error card because
    // `build` checks `_error` first (#606).
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    final modelService = ModelListingService(
      apiKey: widget.apiKey,
      baseUrl: widget.apiBaseUrl,
      provider: widget.llmProvider,
    );
    try {
      final result = await modelService.fetchAvailableModels().timeout(
        const Duration(seconds: 10),
      );
      if (!mounted) return;
      if (result.isFailure) {
        _logger.w('Failed to load model list: ${result.error}');
        final l10n = AppLocalizations.of(context)!;
        setState(() {
          _error = l10n.unableToLoadModelsTryAgain;
          _isLoading = false;
        });
        return;
      }
      final models = result.data;
      if (models == null) {
        _logger.w('Model listing returned null payload');
        setState(() {
          _error = result.error ?? '';
          _isLoading = false;
        });
        return;
      }
      // Only chat models can be chosen as the AI model (#2580); the sheet is
      // still the picker most students use, so the listing fetched here must
      // teach the pricing table like the api-config path does. Discarding it
      // left every model on the meter's default price: equal token counts
      // cost the same for a cheap and a flagship model (#393). Persisting
      // keeps the learned prices across restarts.
      final chatModels = models.where((m) => m.isChatCapable).toList();
      await learnCatalogPricing(chatModels);
      if (!mounted) return;
      final items = chatModels
          .map((m) => _ModelItem(name: m.name, provider: m.provider, id: m.id, pricing: m.pricing))
          .toList();
      setState(() {
        _models = items;
        _error = null;
        _isLoading = false;
      });
    } on TimeoutException catch (timeout) {
      _logger.w('Timed out loading model list', timeout);
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        setState(() {
          _error = l10n.modelRequestTimedOut;
          _isLoading = false;
        });
      }
    } catch (e) {
      _logger.w('Failed to load model list', e);
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        setState(() {
          _error = l10n.unableToLoadModelsTryAgain;
          _isLoading = false;
        });
      }
    } finally {
      // Also runs on the timeout path, where the request was abandoned while
      // still in flight: closing the client aborts it (#1421).
      modelService.dispose();
    }
  }

  /// Price the provider listing quoted for [m], shown per 1M tokens and
  /// formatted for the user's locale. Null when no parseable price exists.
  String? _priceLabel(_ModelItem m, AppLocalizations l10n) {
    final perToken = m.pricing?.inputCostPerToken;
    if (perToken == null) return null;
    return l10n.modelPricePerMillion(
      formatCurrency(
        perToken * 1000000,
        l10n.localeName,
        minFractionDigits: 2,
        maxFractionDigits: 2,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (_isLoading) {
      return Container(
        padding: const EdgeInsets.all(48),
        child: const LoadingIndicator(),
      );
    }

    if (_error != null) {
      final loadError = _error ?? '';
      return Container(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(loadError, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 16),
            TextButton(onPressed: _loadModels, child: Text(l10n.retry)),
          ],
        ),
      );
    }

    final query = _searchController.text.searchFold;
    final models = _models ?? const <_ModelItem>[];
    final filtered = models
        .where((m) => query.isEmpty || m.name.searchFold.contains(query))
        .take(100)
        .toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: _searchController,
            decoration: InputDecoration(
              hintText: l10n.searchModels,
              prefixIcon: const Icon(Icons.search),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      l10n.noModelsMatch,
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView(
                  children: filtered
                      .map((m) {
                        final priceLabel = _priceLabel(m, l10n);
                        return ListTile(
                          title: Text(m.name),
                          subtitle: Text(
                            priceLabel == null ? m.provider : '${m.provider} · $priceLabel',
                          ),
                          selected: m.id == widget.currentModel,
                          trailing: m.id == widget.currentModel
                              ? Icon(Icons.check_circle,
                                  color: Theme.of(context).colorScheme.primary)
                              : null,
                          onTap: () async {
                            final saved = await widget.onModelSelected(m.id);
                            if (saved && context.mounted) _closeSheet(context);
                          },
                        );
                      })
                      .toList(),
                ),
        ),
      ],
    );
  }
}

class _FailedUploadsTile extends ConsumerStatefulWidget {
  @override
  ConsumerState<_FailedUploadsTile> createState() => _FailedUploadsTileState();
}

class _FailedUploadsTileState extends ConsumerState<_FailedUploadsTile> {
  static final Logger _logger = const Logger('_FailedUploadsTile');
  int _failedCount = 0;
  late final SourceRepository _sourceRepo;
  StreamSubscription<void>? _changesSubscription;
  // A failed read must not masquerade as "No failed uploads" (#1433).
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _sourceRepo = ref.read(sourceRepositoryProvider);
    unawaited(_watchFailedUploads());
  }

  @override
  void dispose() {
    unawaited(_changesSubscription?.cancel() ?? Future<void>.value());
    super.dispose();
  }

  /// Opens the sources box once and keeps the badge live off the box's change
  /// stream: an upload that fails (or is retried/deleted) while Settings is in
  /// the stack updates the count instead of leaving the initState snapshot
  /// (#611).
  Future<void> _watchFailedUploads() async {
    try {
      await _sourceRepo.init();
      if (!mounted) return;
      _changesSubscription = _sourceRepo.watchChanges().listen(
        (_) => _loadFailedCount(),
        onError: (Object e) => _logger.w('Failed uploads watch stopped', e),
      );
      await _loadFailedCount();
    } catch (e) {
      _logger.w('Failed to watch failed uploads', e);
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  Future<void> _loadFailedCount() async {
    try {
      final failedResult = await _sourceRepo.getFailed();
      if (!mounted) return;
      if (failedResult.isFailure) {
        _logger.w('Failed to load failed count: ${failedResult.error}');
        setState(() => _loadFailed = true);
        return;
      }
      final failed = failedResult.data ?? [];
      setState(() {
        _failedCount = failed.length;
        _loadFailed = false;
      });
    } catch (e) {
      _logger.w('Failed to load failed count', e);
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListTile(
      leading: _failedCount > 0
          ? Badge(
              label: Text(formatDecimal(_failedCount.toDouble(), l10n.localeName, maxFractionDigits: 0)),
              child: const Icon(Icons.error_outline),
            )
          : const Icon(Icons.error_outline),
      title: Text(l10n.failedUploads),
      subtitle: _loadFailed
          ? Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.failedUploadsCheckError,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
                TextButton(
                  onPressed: _loadFailedCount,
                  child: Text(l10n.retry),
                ),
              ],
            )
          : Text(_failedCount > 0
              ? l10n.sourceCountFailed(_failedCount)
              : l10n.noFailedUploads),
      trailing: const DirectionalChevron(size: AppIconSize.action),
      onTap: () => Navigator.pushNamed(context, AppRoutes.contentLibrary),
    );
  }
}

class _AiTaskMonitorTile extends ConsumerStatefulWidget {
  const _AiTaskMonitorTile({super.key});

  @override
  ConsumerState<_AiTaskMonitorTile> createState() => _AiTaskMonitorTileState();
}

class _AiTaskMonitorTileState extends ConsumerState<_AiTaskMonitorTile> {
  int _activeCount = 0;
  int _failedCount = 0;
  late final LlmTaskManager _taskManager;

  @override
  void initState() {
    super.initState();
    _taskManager = ref.read(llmTaskManagerProvider);
    // The manager loads persisted tasks asynchronously and notifies on every
    // task lifecycle change, so subscribing keeps the badge truthful on cold
    // start and while tasks run or fail, instead of freezing the counts read
    // here once (#1559).
    _taskManager.addListener(_onTasksChanged);
    _updateCounts();
  }

  @override
  void dispose() {
    _taskManager.removeListener(_onTasksChanged);
    super.dispose();
  }

  void _onTasksChanged() {
    if (!mounted) return;
    setState(_updateCounts);
  }

  void _updateCounts() {
    _activeCount = _taskManager.activeTasks.length;
    _failedCount = _taskManager.tasks.where((t) => t.status == LlmTaskStatus.failed).length;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final total = _activeCount + _failedCount;

    return ListTile(
      leading: total > 0
          ? Badge(
              label: Text(formatDecimal(total.toDouble(), l10n.localeName, maxFractionDigits: 0)),
              child: const Icon(Icons.monitor_heart),
            )
          : const Icon(Icons.monitor_heart),
      title: Text(l10n.aiTaskMonitor),
      subtitle: Text(_activeCount > 0 || _failedCount > 0
          ? l10n.viewActiveAiTasks
          : l10n.noActiveAiTasks),
      trailing: const DirectionalChevron(size: AppIconSize.action),
      onTap: () => Navigator.pushNamed(context, AppRoutes.llmTasks),
    );
  }
}

class _ModelItem {
  final String name;
  final String provider;
  final String id;
  final TokenPricingConfig? pricing;

  const _ModelItem({required this.name, required this.provider, required this.id, this.pricing});
}

/// Student-facing surface for the per-category preparation budget (vision
/// Next-Term §4.2). Shows the "Prepare while I'm away" master switch,
/// per-category percentage sliders, live spend/cost counters read from
/// [PrepBudgetService], a quiet-hours time-range picker (prevents off-period
/// prep from disturbing the student at night), and a per-subject prep
/// opt-in section (lets the student choose which syllabi to prepare during
/// off-periods).
class _PrepBudgetSection extends ConsumerWidget {
  const _PrepBudgetSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final budget = ref.watch(prepBudgetSettingsProvider);
    final service = ref.watch(prepBudgetServiceProvider);
    final controller = ref.read(prepBudgetSettingsProvider.notifier);
    // A failed persisted-budget load must be visible (with retry), never
    // silently replaced by permissive defaults — while it is showing, the
    // budget above stays in its fail-closed/last-known state (issue #1068).
    final loadError = ref.watch(prepBudgetLoadErrorProvider) ??
        controller.loadError;
    // A failed save never publishes the edited value in the controller; show
    // the save error too so the student knows the change was not kept (#1557/#2430).
    final saveError = ref.watch(prepBudgetSaveErrorProvider) ??
        controller.saveError;
    // Edits are refused while the load is in flight (a late load would revert
    // them), so the controls are disabled until it finishes (#1557).
    final isLoading = controller.isLoading;

    // Persist edits through the controller and surface a failed save. The
    // controller publishes a budget only after it was persisted, so a failed
    // save leaves the visible value unchanged and shows an error instead of
    // silently keeping an unpersisted optimistic value (#2430).
    Future<void> persist(Future<Result<void>> saving) async {
      final result = await saving;
      if (result.isFailure && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.somethingWentWrong)),
        );
      }
    }

    final loadErrorBanner = loadError == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Icon(
                  Icons.error_outline,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(l10n.somethingWentWrong)),
                TextButton(
                  onPressed: controller.reload,
                  child: Text(l10n.retry),
                ),
              ],
            ),
          );

    final saveErrorBanner = saveError == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Icon(
                  Icons.error_outline,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.somethingWentWrong,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
          );

    if (!budget.enabled) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          loadErrorBanner,
          saveErrorBanner,
          SwitchListTile(
            secondary: const Icon(Icons.account_tree),
            title: Text(l10n.prepareWhileAway),
            subtitle: Text(l10n.prepareWhileAwayDesc),
            value: budget.enabled,
            onChanged:
                isLoading ? null : (v) => persist(controller.setEnabled(v)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              l10n.prepBudgetDisabled,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
        ],
      );
    }

    final spending = service.spendingByCategory();
    final costs = service.costByCategory();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        loadErrorBanner,
        saveErrorBanner,
        SwitchListTile(
          secondary: const Icon(Icons.account_tree),
          title: Text(l10n.prepareWhileAway),
          subtitle: Text(l10n.prepareWhileAwayDesc),
          value: budget.enabled,
          onChanged:
              isLoading ? null : (v) => persist(controller.setEnabled(v)),
        ),
        const SizedBox(height: 8),
        ...PrepCategory.values.map((category) => _PrepCategoryRow(
              category: category,
              percent: budget.percentFor(category),
              cap: budget.caps[category] ?? 0,
              spent: spending[category] ?? 0,
              remaining: service.remainingFor(category),
              cost: costs[category] ?? 0.0,
              onPercentChanged: isLoading
                  ? null
                  : (value) =>
                      persist(controller.setCategoryPercent(category, value)),
            )),
        // The five caps partition one reference budget (issue #1041), so
        // show the total allocated share next to the per-category sliders:
        // raising one category can only spend share the others leave free.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              l10n.prepBudgetTotalShare(budget.totalPercentAllocated),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _QuietHoursSection(
          budget: budget,
          enabled: !isLoading,
          onQuietHoursChanged: (start, end) => persist(controller.setQuietHours(
            startHour: start,
            endHour: end,
          )),
        ),
        const SizedBox(height: 8),
        _PerSubjectPrepSection(
          budget: budget,
          onSubjectToggled: isLoading
              ? null
              : (subjectId, enabled) => persist(
                  controller.setSubjectPrepEnabled(subjectId, enabled)),
        ),
      ],
    );
  }
}

/// Time-range picker for quiet-hours configuration (vision §4.2).
/// Uses two hour dropdowns (0–23) which handle midnight wraparound
/// (e.g. start 22, end 8 covers 22:00–08:00).
class _QuietHoursSection extends ConsumerWidget {
  const _QuietHoursSection({
    required this.budget,
    required this.onQuietHoursChanged,
    this.enabled = true,
  });

  final PrepBudget budget;
  final void Function(int? start, int? end) onQuietHoursChanged;

  /// When false every control is disabled (e.g. while the budget is loading).
  final bool enabled;

  static final _hours = List.generate(24, (i) => i);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final hasQuietHours =
        budget.quietHoursStart != null && budget.quietHoursEnd != null;
    final hourItems = _hourItems(context);
    final startHour = safeDropdown<int>(
      items: hourItems,
      current: budget.quietHoursStart,
      fallback: (budget.quietHoursStart ?? 0).clamp(0, 23).toInt(),
    );
    final endHour = safeDropdown<int>(
      items: hourItems,
      current: budget.quietHoursEnd,
      fallback: (budget.quietHoursEnd ?? 0).clamp(0, 23).toInt(),
    );

    return SizedBox(
      width: double.infinity,
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.quietHours,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: AppWeight.medium,
                      )),
              const SizedBox(height: 4),
              Text(l10n.quietHoursDesc,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      )),
              if (hasQuietHours) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: l10n.quietHoursStart,
                          border: const OutlineInputBorder(),
                        ),
                        child: DropdownButton<int>(
                          value: startHour.value,
                          items: startHour.items,
                          onChanged: enabled
                              ? (v) => onQuietHoursChanged(v, budget.quietHoursEnd)
                              : null,
                          isExpanded: true,
                          underline: const SizedBox.shrink(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: l10n.quietHoursEnd,
                          border: const OutlineInputBorder(),
                        ),
                        child: DropdownButton<int>(
                          value: endHour.value,
                          items: endHour.items,
                          onChanged: enabled
                              ? (v) =>
                                  onQuietHoursChanged(budget.quietHoursStart, v)
                              : null,
                          isExpanded: true,
                          underline: const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  icon: const Icon(Icons.clear),
                  label: Text(l10n.clearQuietHours),
                  onPressed: enabled
                      ? () => onQuietHoursChanged(null, null)
                      : null,
                ),
              ],
              if (!hasQuietHours)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: TextButton.icon(
                    icon: const Icon(Icons.schedule),
                    label: Text(l10n.setQuietHours),
                    onPressed: enabled
                        ? () => _pickQuietHours(context)
                        : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Hour-of-day label in the user's locale: "2:00 PM" in en-US, "14:00"
  /// in es (24h). A raw `padLeft(2, '0')` always rendered 24h regardless of
  /// locale (#210).
  String _hourLabel(BuildContext context, int hour) => DateFormat.jm(
        AppLocalizations.of(context)!.localeName,
      ).format(DateTime(2000, 1, 1, hour));

  List<DropdownMenuItem<int>> _hourItems(BuildContext context) => _hours
      .map((h) => DropdownMenuItem(
          value: h, child: Text(_hourLabel(context, h))))
      .toList();

  Future<void> _pickQuietHours(BuildContext context) async {
    final start = await _pickHour(context);
    if (start == null || !context.mounted) return;
    final end = await _pickHour(context);
    if (end == null) return;
    onQuietHoursChanged(start, end);
  }

  /// A scrolling list: 24 rows do not fit a bottom sheet on a phone (#3367).
  Future<int?> _pickHour(BuildContext context) => showModalBottomSheet<int>(
        context: context,
        builder: (sheetContext) => ListView(
          shrinkWrap: true,
          children: _hours
              .map((h) => ListTile(
                    title: Text(_hourLabel(sheetContext, h)),
                    onTap: () => Navigator.pop(sheetContext, h),
                  ))
              .toList(),
        ),
      );
}

/// Per-subject preparation opt-in section (vision §4.2 "per-syllabus opt-in").
/// Shows a toggle for each active subject; toggling off adds the subject to
/// [PrepBudget.disabledSubjects] so the IdleExecutor skips prep for it.
class _PerSubjectPrepSection extends ConsumerWidget {
  const _PerSubjectPrepSection({
    required this.budget,
    required this.onSubjectToggled,
  });

  final PrepBudget budget;

  /// Null disables every subject toggle (e.g. while the budget is loading).
  final void Function(String subjectId, bool enabled)? onSubjectToggled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final subjectsAsync = ref.watch(subjectListProvider);

    return SizedBox(
      width: double.infinity,
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.perSubjectPrep,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: AppWeight.medium,
                      )),
              const SizedBox(height: 4),
              Text(l10n.perSubjectPrepDesc,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      )),
              const SizedBox(height: 8),
              subjectsAsync.when(
                data: (subjects) {
                  if (subjects.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(l10n.noSubjectsAdded,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              )),
                    );
                  }
                  return Column(
                    children: subjects.map((subject) {
                      final isEnabled = budget.isPrepEnabledForSubject(subject.id);
                      return SwitchListTile(
                        title: Text(subject.name),
                        value: isEnabled,
                        onChanged: onSubjectToggled == null
                            ? null
                            : (v) => onSubjectToggled!(subject.id, v),
                      );
                    }).toList(),
                  );
                },
                loading: () => const Center(child: LoadingIndicator()),
                error: (e, st) => Text(l10n.failedToLoadSubjects,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        )),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrepCategoryRow extends StatefulWidget {
  const _PrepCategoryRow({
    required this.category,
    required this.percent,
    required this.cap,
    required this.spent,
    required this.remaining,
    required this.cost,
    required this.onPercentChanged,
  });

  final PrepCategory category;
  final int percent;
  final int cap;
  final int spent;
  final int remaining;
  final double cost;

  /// Null disables the slider (e.g. while the budget is loading).
  final void Function(int)? onPercentChanged;

  @override
  State<_PrepCategoryRow> createState() => _PrepCategoryRowState();
}

class _PrepCategoryRowState extends State<_PrepCategoryRow> {
  /// The thumb while it is dragged; the budget is saved once, on release
  /// (#2762).
  int? _dragged;

  @override
  Widget build(BuildContext context) {
    final _PrepCategoryRow(
      :category,
      :cap,
      :spent,
      :remaining,
      :cost,
      :onPercentChanged,
    ) = widget;
    final percent = _dragged ?? widget.percent;
    final l10n = AppLocalizations.of(context)!;
    final label = _prepCategoryLabel(category, l10n);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(label,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: AppWeight.medium,
                        )),
              ),
              const SizedBox(width: 8),
              Text(l10n.prepCapPercent(percent),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: AppWeight.emphasis,
                        color: Theme.of(context).colorScheme.primary,
                      )),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${l10n.tokensLabel(formatCompactNumber(spent, l10n.localeName))} / ${l10n.tokensLabel(formatCompactNumber(cap, l10n.localeName))} · ${l10n.prepRemainingTokens(formatCompactNumber(remaining, l10n.localeName))}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          if (cost > 0) ...[
            const SizedBox(height: 2),
            Text(
              l10n.prepCategoryCost,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            Text(
              formatCurrency(cost, l10n.localeName, minFractionDigits: 2, maxFractionDigits: 2),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
          const SizedBox(height: 4),
          MergeSemantics(
            child: Semantics(
              label: label,
              slider: true,
              value: l10n.prepCapPercent(percent),
              child: Slider(
                value: percent.toDouble(),
                min: 0,
                max: 100,
                divisions: 100,
                label: l10n.prepCapPercent(percent),
                activeColor: Theme.of(context).colorScheme.primary,
                onChanged: onPercentChanged == null
                    ? null
                    : (value) => setState(() => _dragged = value.round()),
                onChangeEnd: onPercentChanged == null
                    ? null
                    : (value) {
                        onPercentChanged(value.round());
                        setState(() => _dragged = null);
                      },
              ),
            ),

          ),
        ],
      ),
    );
  }
}

/// User's choice in the backup export dialog.
///
/// [excludeSensitive] is the primary action: credential material is stripped
/// from the settings box before export. [includeSensitive] is an explicit
/// opt-in that keeps credentials and passes through a second warning.
enum _BackupExportMode { excludeSensitive, includeSensitive }

String _prepCategoryLabel(PrepCategory category, AppLocalizations l10n) {
  switch (category) {
    case PrepCategory.pdfIngestion:
      return l10n.prepCategoryPdfIngestion;
    case PrepCategory.questionVariants:
      return l10n.prepCategoryQuestionVariants;
    case PrepCategory.lessonPrep:
      return l10n.prepCategoryLessonPrep;
    case PrepCategory.embeddings:
      return l10n.prepCategoryEmbeddings;
    case PrepCategory.background:
      return l10n.prepCategoryBackground;
  }
}

/// Locale-aware file size: the number uses the locale's separators and the
/// unit comes from the ARB so translators can adjust it (#2084).
String _formatFileSize(int bytes, AppLocalizations l10n) {
  final localeName = l10n.localeName;
  if (bytes > 1048576) {
    return l10n.fileSizeMegabytes(
      formatDecimal(bytes / 1048576, localeName, maxFractionDigits: 1),
    );
  }
  if (bytes > 1024) {
    return l10n.fileSizeKilobytes(
      formatDecimal(bytes / 1024, localeName, maxFractionDigits: 0),
    );
  }
  return l10n.fileSizeBytes(
    formatDecimal(bytes.toDouble(), localeName, maxFractionDigits: 0),
  );
}

/// Maps stable [DataBackupService] error codes to localized sentences so raw
/// English codes never reach the user (#2084).
String _localizedBackupError(AppLocalizations l10n, String error) {
  if (error.startsWith('Backup_not_found')) return l10n.backupNotFound;
  switch (error) {
    case 'Invalid_backup_format':
      return l10n.invalidBackupFormat;
    case DataBackupService.passwordRequired:
      return l10n.backupPasswordRequired;
    case DataBackupService.decryptionFailed:
      return l10n.backupDecryptionFailed;
    case DataBackupService.newerSchema:
      return l10n.backupFromNewerSchema;
    default:
      return error;
  }
}
