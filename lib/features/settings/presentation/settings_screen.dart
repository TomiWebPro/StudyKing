// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/constants/notification_ids.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/llm_model_service.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/share_helper.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/settings/presentation/widgets/backup_restore_section.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/student_availability_model.dart';
import 'package:studyking/features/planner/data/models/task_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/features/questions/data/models/question_evaluation_model.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/settings/presentation/token_usage_feature_label.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/features/onboarding/presentation/onboarding_dialog.dart';
import 'package:studyking/features/onboarding/providers/onboarding_providers.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show
        apiBaseUrlProvider,
        apiKeyProvider,
        llmProviderProvider,
        selectedModelProvider,
        settingsProvider,
        settingsRepositoryProvider,
        engagementSchedulerProvider,
        notificationServiceProvider;
import 'package:studyking/core/providers/ocr_provider.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/providers/shared_providers.dart'
    show databaseProvider;
import 'package:studyking/core/providers/study_progress_provider.dart'
    show studyProgressTrackerProvider;
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart'
    show subjectListProvider;
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider;
import 'package:studyking/features/mentor/providers/mentor_providers.dart'
    show mentorServiceProvider;
import 'package:studyking/core/providers/llm_providers.dart'
    show
        llmTaskManagerProvider,
        llmUsageMeterProvider,
        llmUsageRevisionProvider;
import 'package:studyking/features/settings/presentation/llm_config_reset.dart';
import 'package:studyking/core/providers/prep_budget_providers.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/providers/secure_api_key_provider.dart';
import 'package:studyking/features/settings/providers/settings_providers.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'package:studyking/features/settings/services/auto_backup_settings.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/learning_preference_model.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';
import 'package:studyking/features/teaching/data/models/lesson_feedback_model.dart';
import 'package:studyking/features/planner/data/models/plan_advisor_suggestion_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/models/study_guide_model.dart';
import 'package:studyking/features/flashcards/data/models/concept_map_model.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  /// Opens the Backup & Restore import picker once after the first frame.
  /// Used by the post-reset restore entry (#3403) so it reuses this
  /// screen's existing import flow instead of reimplementing it.
  final bool openBackupImport;

  const SettingsScreen({super.key, this.openBackupImport = false});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with AutomaticKeepAliveClientMixin {
  static final Logger _logger = const Logger('SettingsScreen');

  /// Minimum length for a backup encryption password. Shorter passwords
  /// are rejected in the export dialog before any file is written (#1503).
  static const int _minBackupPasswordLength = 8;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    if (widget.openBackupImport) {
      // Route argument from the post-reset restore entry (#3403): the
      // picker needs a mounted context and an inherited navigator, so
      // start it after the first frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_importBackup());
      });
    }
  }

  Future<bool> _performAutoBackup() async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final snapshot = _collectAllBoxData();
      if (snapshot.isFailure) {
        _logger.w('Auto-backup failed to read boxes', snapshot.error);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.backupExportFailedWithError(snapshot.error!)),
            ),
          );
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
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                l10n.backupPartialWarning(
                  snapshot.data!.skippedBoxes.join(', '),
                ),
              ),
            ),
          );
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
      // Exclude sensitive data from auto-backup
      boxData.remove(HiveBoxNames.settings);
      final backupService = ref.read(dataBackupServiceProvider);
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
        final pathResult = await repository.saveAuxiliaryValue(
          'lastAutoBackupPath',
          filePath,
        );
        for (final saveResult in [dateResult, pathResult]) {
          if (saveResult.isFailure) {
            _logger.w(
              'Failed to persist auto-backup metadata',
              saveResult.error,
            );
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
                    files: [XFile(filePath)],
                    text: l10n.backupShareText(
                      DateTime.now().toIso8601String().substring(0, 10),
                    ),
                  ),
                );
                if (!mounted || shareResult.isFailure) return;
                final message = ShareHelper.outcomeMessage(
                  l10n,
                  shareResult.data!,
                );
                if (message != null) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(message)));
                }
              },
            ),
          ),
        );
        return true;
      }
      _logger.w('Auto-backup failed', result.error);
    } catch (e) {
      _logger.w('Auto-backup failed', e);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.backupExportFailedWithError(l10n.somethingWentWrong),
          ),
        ),
      );
    }
    return false;
  }

  /// Persists [update] and surfaces a failure instead of letting the
  /// control imply the change was saved. Returns whether the write
  /// succeeded; dialog callers must not pop/close-as-saved on `false`.
  /// On failure the settings state is unchanged (the controller only
  /// updates state after a successful write), so switches render the
  /// persisted value again.
  Future<bool> _persistSettings(
    SettingsUpdate update,
    AppLocalizations l10n,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final failureText = l10n.somethingWentWrong;
    final result = await ref
        .read(settingsProvider.notifier)
        .updateSettings(update);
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
      return _buildSettingsBody(
        context,
        l10n,
        settings,
        apiKey.reveal(),
        llmProvider,
        apiBaseUrl,
      );
    } catch (e) {
      _logger.w('Failed to build settings screen', e);
      return _buildSettingsError(context, l10n, e);
    }
  }

  Widget _buildSettingsBody(
    BuildContext context,
    AppLocalizations l10n,
    SettingsBox settings,
    String apiKey,
    LlmProvider llmProvider,
    String apiBaseUrl,
  ) {
    return Scaffold(
      appBar: ScreenAppBar(
        toolbarHeight: ScreenAppBar.heightFor(context),
        maxWidth: ResponsiveUtils.formMaxWidth,
        title: Text(l10n.settings),
      ),
      body: ListView(
        padding: ResponsiveUtils.centeredPadding(
          context,
          ResponsiveUtils.listPadding(context),
          ResponsiveUtils.formMaxWidth,
        ),
        children: [
          _section(l10n.userManagement, [
            _tile(
              l10n.currentUser,
              l10n.manageYourProfile,
              Icons.account_circle,
              () => Navigator.pushNamed(context, AppRoutes.profile),
            ),
          ]),
          _section(l10n.quickAccess, [
            _tile(
              l10n.quickGuide,
              l10n.aiPoweredStudyAssistant,
              Icons.auto_awesome,
              () => Navigator.pushNamed(context, AppRoutes.quickGuide),
            ),
          ]),
          _section(l10n.contentManagement, [
            _tile(
              l10n.uploadMaterial,
              l10n.uploadMaterialDesc,
              Icons.cloud_upload,
              () => Navigator.pushNamed(context, AppRoutes.upload),
            ),
            _tile(
              l10n.myUploads,
              l10n.viewMyUploads,
              Icons.source,
              () => Navigator.pushNamed(context, AppRoutes.contentLibrary),
            ),
            _tile(
              l10n.questionBank,
              l10n.browseAndManageQuestions,
              Icons.quiz,
              () => Navigator.pushNamed(context, AppRoutes.questionBank),
            ),
            _FailedUploadsTile(),
          ]),
          _section(l10n.appearance, [
            _tile(
              l10n.theme,
              _getThemeLabel(settings.themeModeEnum),
              Icons.dark_mode,
              () => _showThemeDialog(settings.themeModeEnum),
            ),
            _tile(
              l10n.fontSize,
              _getFontSizeLabel(settings.fontSize),
              Icons.text_fields,
              () => _showFontSizeDialog(settings.fontSize),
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
                await _persistSettings(
                  SettingsUpdate(highContrastEnabled: value),
                  l10n,
                );
              },
            ),
            SwitchListTile(
              secondary: const Icon(Icons.touch_app),
              title: Text(l10n.largeTouchTargets),
              subtitle: Text(l10n.largeTouchTargetsDescription),
              value: settings.largeTouchTargets,
              onChanged: (value) async {
                await _persistSettings(
                  SettingsUpdate(largeTouchTargets: value),
                  l10n,
                );
              },
            ),
            SwitchListTile(
              secondary: const Icon(Icons.animation),
              title: Text(l10n.reduceMotion),
              subtitle: Text(l10n.reduceMotionDescription),
              value: settings.reduceMotion,
              onChanged: (value) async {
                await _persistSettings(
                  SettingsUpdate(reduceMotion: value),
                  l10n,
                );
              },
            ),
          ]),
          _section(l10n.aiConfiguration, [
            _tile(
              l10n.apiKeys,
              apiKey.isNotEmpty ? l10n.configured : l10n.notConfigured,
              Icons.key,
              () => Navigator.pushNamed(context, AppRoutes.apiConfig),
            ),
            _tile(
              l10n.aiModel,
              _getAiModelLabel(settings.selectedModel),
              Icons.chat,
              () => _showAiModelSelection(
                settings.selectedModel,
                apiKey,
                llmProvider,
                apiBaseUrl,
              ),
            ),
            _tile(
              l10n.requestTimeout,
              l10n.secondsValue(settings.requestTimeoutSeconds),
              Icons.bolt,
              () => _showTimeoutDialog(settings.requestTimeoutSeconds),
            ),
            _buildHealthTile(l10n, settings),
            _AiTaskMonitorTile(),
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
            SwitchListTile(
              secondary: const Icon(Icons.notifications_active),
              title: Text(l10n.enableNotifications),
              subtitle: Text(l10n.enableNotificationAlerts),
              value: settings.studyRemindersEnabled,
              onChanged: (value) async {
                await _persistSettings(
                  SettingsUpdate(studyRemindersEnabled: value),
                  l10n,
                );
              },
            ),
            if (settings.studyRemindersEnabled) ...[
              SwitchListTile(
                secondary: const Icon(Icons.alarm),
                title: Text(l10n.dailyReminders),
                subtitle: Text(l10n.dailyReminderDescription),
                value: settings.dailyReminderEnabled,
                onChanged: (value) async {
                  await _persistSettings(
                    SettingsUpdate(dailyReminderEnabled: value),
                    l10n,
                  );
                },
              ),
              if (settings.dailyReminderEnabled)
                _tile(
                  l10n.reminderTime,
                  DateFormat.jm(l10n.localeName).format(
                    DateTime(
                      0,
                      0,
                      0,
                      settings.dailyReminderHour,
                      settings.dailyReminderMinute,
                    ),
                  ),
                  Icons.access_time,
                  () => _showDailyReminderTimePicker(settings),
                ),
              SwitchListTile(
                secondary: const Icon(Icons.repeat),
                title: Text(l10n.revisionReminders),
                value: settings.revisionRemindersEnabled,
                onChanged: (value) async {
                  await _persistSettings(
                    SettingsUpdate(revisionRemindersEnabled: value),
                    l10n,
                  );
                },
              ),
              SwitchListTile(
                secondary: const Icon(Icons.school),
                title: Text(l10n.notifChannelLessons),
                value: settings.lessonNotificationsEnabled,
                onChanged: (value) async {
                  await _persistSettings(
                    SettingsUpdate(lessonNotificationsEnabled: value),
                    l10n,
                  );
                },
              ),
              SwitchListTile(
                secondary: const Icon(Icons.warning_amber),
                title: Text(l10n.overworkAlerts),
                value: settings.overworkAlertsEnabled,
                onChanged: (value) async {
                  await _persistSettings(
                    SettingsUpdate(overworkAlertsEnabled: value),
                    l10n,
                  );
                },
              ),
              SwitchListTile(
                secondary: const Icon(Icons.tune),
                title: Text(l10n.planAdjustmentNotifications),
                value: settings.planAdjustmentNotificationsEnabled,
                onChanged: (value) async {
                  await _persistSettings(
                    SettingsUpdate(planAdjustmentNotificationsEnabled: value),
                    l10n,
                  );
                },
              ),
              SwitchListTile(
                secondary: const Icon(Icons.insights),
                title: Text(l10n.weeklyDigest),
                subtitle: Text(l10n.weeklyDigestDescription),
                value: settings.weeklyDigestEnabled,
                onChanged: (value) async {
                  await _persistSettings(
                    SettingsUpdate(weeklyDigestEnabled: value),
                    l10n,
                  );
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
              trailing: DirectionalChevron(),
              onTap: () async {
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
                }
              },
            ),
          ]),
          _section(l10n.studyPreferences, [
            _tile(
              l10n.sessionDuration,
              l10n.minutesValue(settings.sessionDurationMinutes),
              Icons.timer,
              () => _showSessionDurationDialog(settings.sessionDurationMinutes),
            ),
          ]),
          _section(l10n.srSectionTitle, [
            _tile(
              l10n.srMinInterval,
              '${_getSrValue(SrConfig.keyMinIntervalDays, SrConfig.defaultMinIntervalDays)} ${l10n.days}',
              Icons.calendar_today,
              () => _showSrMinIntervalDialog(),
            ),
            _tile(
              l10n.srMaxInterval,
              '${_getSrValue(SrConfig.keyMaxIntervalDays, SrConfig.defaultMaxIntervalDays)} ${l10n.days}',
              Icons.date_range,
              () => _showSrMaxIntervalDialog(),
            ),
            _tile(
              l10n.srDailyReviewLimit,
              _getDailyReviewLimitLabel(l10n),
              Icons.looks_one,
              () => _showSrDailyReviewLimitDialog(),
            ),
          ]),
          _section(l10n.focusMode, [
            _tile(
              l10n.focusTime,
              l10n.focusTimerDescription,
              Icons.timer_outlined,
              () => Navigator.pushNamed(context, AppRoutes.focusMode),
            ),
            _tile(
              l10n.dailyStudyCap,
              _getDailyCapLabel(l10n),
              Icons.access_time_filled,
              () => _showDailyCapDialog(),
            ),
            _tile(
              l10n.breakDuration,
              l10n.minutesValue(settings.breakDurationSeconds ~/ 60),
              Icons.free_breakfast,
              () => _showBreakDurationDialog(settings.breakDurationSeconds),
            ),
          ]),
          _section(l10n.sessionTracking, [
            _tile(
              l10n.manualSessionTracker,
              l10n.manualSessionTrackerDescription,
              Icons.timer,
              () => Navigator.pushNamed(context, AppRoutes.sessionTracker),
            ),
            _tile(
              l10n.sessionHistory,
              l10n.sessionHistoryDescription,
              Icons.history,
              () => Navigator.pushNamed(context, AppRoutes.sessionHistory),
            ),
          ]),
          _section(l10n.studyAnalytics, [
            _tile(
              l10n.totalStudySessions,
              l10n.sessionsCount(settings.totalSessionCount),
              Icons.show_chart,
              () => _showAnalytics(settings),
            ),
            ListTile(
              leading: const Icon(Icons.access_time),
              title: Text(l10n.totalStudyTime),
              subtitle: Text(
                formatDuration(
                  Duration(milliseconds: settings.totalStudyTimeMs),
                  showDays: true,
                ),
              ),
            ),
          ]),
          _section(l10n.tokenUsageSummary, [
            _tile(
              l10n.totalTokens,
              l10n.tokensLabel(
                formatDecimal(
                  ref.watch(llmUsageMeterProvider).getTotalTokens().toDouble(),
                  l10n.localeName,
                  minFractionDigits: 0,
                ),
              ),
              Icons.token,
              () => _showTokenUsageDetails(),
            ),
            ListTile(
              leading: const Icon(Icons.attach_money),
              title: Text(l10n.totalCost),
              subtitle: Text(
                formatCurrency(
                  ref.watch(llmUsageMeterProvider).getTotalCost(),
                  l10n.localeName,
                ),
              ),
            ),
          ]),
          _section(l10n.preparationBudget, [
            Text(
              l10n.preparationBudgetDesc,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            const _PrepBudgetSection(),
          ]),
          _section(l10n.backupAndRestore, [
            BackupRestoreSection(
              isWeb: kIsWeb,
              onExportBackup: _exportBackup,
              onImportBackup: _importBackup,
              onAutoBackup: _showAutoBackupDialog,
            ),
          ]),
          _section(l10n.aboutSection, [
            _tile(
              l10n.aboutStudyKing,
              l10n.versionInfo,
              Icons.info,
              () => _showAboutDialog(context),
            ),
            _tile(
              l10n.showOnboardingTour,
              '',
              Icons.tour,
              () => _showOnboardingTour(context),
            ),
            ListTile(
              leading: Icon(
                Icons.logout,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                l10n.signOut,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              onTap: _showSignOutDialog,
            ),
          ]),
        ],
      ),
    );
  }

  Widget _buildSettingsError(
    BuildContext context,
    AppLocalizations l10n,
    Object e,
  ) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: ScreenAppBar(
        toolbarHeight: ScreenAppBar.heightFor(context),
        maxWidth: ResponsiveUtils.formMaxWidth,
        title: Text(l10n.settings),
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
        child: Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: AppWeight.emphasis),
        ),
      ),
      ...children,
      const Divider(height: 1),
    ],
  );

  Widget _tile(
    String title,
    String subtitle,
    IconData icon,
    VoidCallback onTap,
  ) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: DirectionalChevron(),
      onTap: onTap,
    );
  }

  String _getThemeLabel(ThemeMode mode) {
    final l10n = AppLocalizations.of(context)!;
    return mode == ThemeMode.light
        ? l10n.light
        : mode == ThemeMode.dark
        ? l10n.dark
        : l10n.system;
  }

  String _getFontSizeLabel(double size) {
    final l10n = AppLocalizations.of(context)!;
    return size < 14
        ? l10n.small
        : size < 17
        ? l10n.fontSizeMedium
        : size < 23
        ? l10n.large
        : l10n.extraLarge;
  }

  String _getAiModelLabel(String model) {
    final l10n = AppLocalizations.of(context)!;
    if (model.isEmpty) return '⚠ ${l10n.selectModelFromApi}';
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
      trailing: DirectionalChevron(),
      onTap: () => Navigator.pushNamed(context, AppRoutes.apiConfig),
    );
  }

  void _showThemeDialog(ThemeMode currentMode) {
    final l10n = AppLocalizations.of(context)!;
    showModalBottomSheet(
      context: context,
      builder: (_) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(l10n.light),
            leading: const Icon(Icons.light_mode),
            selected: currentMode == ThemeMode.light,
            onTap: () async {
              final saved = await _persistSettings(
                SettingsUpdate(themeMode: ThemeMode.light),
                l10n,
              );
              if (saved && mounted) Navigator.pop(context);
            },
          ),
          ListTile(
            title: Text(l10n.dark),
            leading: const Icon(Icons.dark_mode),
            selected: currentMode == ThemeMode.dark,
            onTap: () async {
              final saved = await _persistSettings(
                SettingsUpdate(themeMode: ThemeMode.dark),
                l10n,
              );
              if (saved && mounted) Navigator.pop(context);
            },
          ),
          ListTile(
            title: Text(l10n.system),
            leading: const Icon(Icons.settings_brightness),
            selected: currentMode == ThemeMode.system,
            onTap: () async {
              final saved = await _persistSettings(
                SettingsUpdate(themeMode: ThemeMode.system),
                l10n,
              );
              if (saved && mounted) Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }

  void _showFontSizeDialog(double currentSize) {
    final l10n = AppLocalizations.of(context)!;
    // Kept outside the StatefulBuilder so a tick does not re-initialise it
    // from the dialog-open value and snap the thumb/label back (#2641).
    var localSize = currentSize;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.fontSize),
        content: FocusTraversalGroup(
          child: StatefulBuilder(
            builder: (context, setInnerState) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    formatDecimal(
                      localSize.round().toDouble(),
                      l10n.localeName,
                      minFractionDigits: 0,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Semantics(
                    label: l10n.fontSize,
                    slider: true,
                    value: localSize.round().toString(),
                    child: Slider(
                      value: localSize,
                      min: 10,
                      max: 30,
                      divisions: 20,
                      onChanged: (value) {
                        final validSize = value
                            .clamp(UiConfig.minFontSize, UiConfig.maxFontSize)
                            .toDouble();
                        setInnerState(() => localSize = validSize);
                      },
                      onChangeEnd: (value) async {
                        final validSize = value
                            .clamp(UiConfig.minFontSize, UiConfig.maxFontSize)
                            .toDouble();
                        final saved = await _persistSettings(
                          SettingsUpdate(fontSize: validSize),
                          l10n,
                        );
                        if (!saved && context.mounted) {
                          setInnerState(() => localSize = currentSize);
                        }
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _showAiModelSelection(
    String currentModel,
    String apiKey,
    LlmProvider llmProvider,
    String apiBaseUrl,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    // The one capability decision from the configuration: keyless local
    // providers (Ollama) can list models without an API key.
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
        onModelSelected: (modelId) async {
          final saved = await _persistSettings(
            SettingsUpdate(selectedModel: modelId),
            l10n,
          );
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
    double selected = currentTimeout.clamp(30, 300).toDouble();
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInnerState) => AlertDialog(
          title: Text(l10n.requestTimeout),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.secondsValue(selected.round())),
              Semantics(
                label: l10n.requestTimeout,
                slider: true,
                value: selected.round().toString(),
                child: Slider(
                  value: selected,
                  min: 30,
                  max: 300,
                  divisions: 27,
                  onChanged: (value) => setInnerState(() => selected = value),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () async {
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
        builder: (_) => ListView(
          children: options
              .map(
                (days) => ListTile(
                  title: Text(l10n.mentorCheckinFrequencyDaysValue(days)),
                  trailing: days == current
                      ? Icon(
                          Icons.check,
                          color: Theme.of(context).colorScheme.primary,
                        )
                      : null,
                  onTap: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final failureText = l10n.somethingWentWrong;
                    final saved =
                        await SettingsService.setMentorCheckinFrequency(days);
                    if (!saved) {
                      _logger.w('Failed to set mentor check-in frequency');
                      if (mounted) {
                        messenger.showSnackBar(
                          SnackBar(content: Text(failureText)),
                        );
                      }
                      return;
                    }
                    if (mounted) {
                      setState(() {});
                      Navigator.pop(context);
                    }
                  },
                ),
              )
              .toList(),
        ),
      );
    } catch (e) {
      _logger.w('Failed to show mentor check-in frequency dialog: $e');
    }
  }

  String _getDailyCapLabel(AppLocalizations l10n) {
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
        builder: (_) => ListView(
          children: options
              .map(
                (m) => ListTile(
                  title: Text(m == 0 ? l10n.noLimit : l10n.minutesValue(m)),
                  trailing: m == current
                      ? Icon(
                          Icons.check,
                          color: Theme.of(context).colorScheme.primary,
                        )
                      : null,
                  onTap: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final failureText = l10n.somethingWentWrong;
                    final saveResult = await ref
                        .read(settingsRepositoryProvider)
                        .saveAuxiliaryValue('dailyCapMinutes', m);
                    if (saveResult.isFailure) {
                      _logger.w('Failed to set daily cap', saveResult.error);
                      if (mounted) {
                        messenger.showSnackBar(
                          SnackBar(content: Text(failureText)),
                        );
                      }
                      return;
                    }
                    ref.invalidate(settingsProvider);
                    if (mounted) Navigator.pop(context);
                  },
                ),
              )
              .toList(),
        ),
      );
    } catch (e) {
      _logger.w('Failed to show daily cap dialog: $e');
    }
  }

  void _showAutoBackupDialog() {
    final l10n = AppLocalizations.of(context)!;
    final options = [
      {'label': l10n.backupIntervalNever, 'value': 0},
      {'label': l10n.backupIntervalDaily, 'value': 1},
      {'label': l10n.backupIntervalWeekly, 'value': 7},
    ];

    try {
      final box = Hive.box(HiveBoxNames.settings);
      // Malformed persisted values (a double interval, a non-ISO date, a
      // path from another device) must neither crash this dialog nor
      // silently disable auto-backup (#1488).
      final current = AutoBackupSettings.intervalDays(box);
      final lastBackupDate = AutoBackupSettings.lastBackupDate(box);
      final lastBackupPath = AutoBackupSettings.lastBackupPath(box);

      showModalBottomSheet(
        context: context,
        builder: (ctx) => ListView(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 16,
                top: 16,
                end: 16,
                bottom: 8,
              ),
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
                padding: const EdgeInsetsDirectional.only(
                  start: 16,
                  top: 8,
                  end: 16,
                  bottom: 8,
                ),
                child: Text(
                  '${l10n.lastBackup}: ${DateFormat.yMd(l10n.localeName).format(lastBackupDate)}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (lastBackupPath != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: 16,
                  top: 0,
                  end: 16,
                  bottom: 8,
                ),
                child: TextButton.icon(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(ctx);
                    final failureText = l10n.somethingWentWrong;
                    final lastBackupFile = XFile(lastBackupPath);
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
                  label: Text(
                    l10n.shareLastBackup,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            ...options.map((opt) {
              final days = opt['value'] as int;
              return ListTile(
                title: Text(opt['label'] as String),
                trailing: current == days
                    ? Icon(
                        Icons.check,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : null,
                onTap: () async {
                  final messenger = ScaffoldMessenger.of(ctx);
                  final failureText = l10n.somethingWentWrong;
                  final saveResult = await ref
                      .read(settingsRepositoryProvider)
                      .saveAuxiliaryValue('autoBackupIntervalDays', days);
                  if (saveResult.isFailure) {
                    _logger.w(
                      'Failed to set auto-backup interval',
                      saveResult.error,
                    );
                    if (ctx.mounted) {
                      messenger.showSnackBar(
                        SnackBar(content: Text(failureText)),
                      );
                    }
                    return;
                  }
                  ref.invalidate(settingsProvider);
                  if (ctx.mounted) Navigator.pop(ctx);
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
    final initial = TimeOfDay(
      hour: settings.dailyReminderHour,
      minute: settings.dailyReminderMinute,
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      helpText: l10n.dailyReminderTimeHelp,
    );
    if (picked != null) {
      final saved = await _persistSettings(
        SettingsUpdate(
          dailyReminderHour: picked.hour,
          dailyReminderMinute: picked.minute,
        ),
        l10n,
      );
      if (!saved) return;
      // The reminder-time tile is only offered while daily reminders
      // are enabled, but re-check the persisted setting so an alarm can
      // never be registered while the feature is switched off.
      if (!ref.read(settingsProvider).dailyReminderEnabled) return;
      final notifService = ref.read(notificationServiceProvider);
      notifService.setAppLocalizations(l10n);
      await notifService.init();
      final reminderResult = await notifService.showDailyReminder(
        id: NotificationIds.dailyReminder,
        title: l10n.dailyReminderNotificationTitle,
        body: l10n.dailyReminderNotificationBody,
        remindAt: picked,
      );
      if (reminderResult.isFailure) {
        debugPrint(
          'Failed to schedule daily reminder: ${reminderResult.error}',
        );
      }
    }
  }

  void _showBreakDurationDialog(int currentSeconds) {
    final l10n = AppLocalizations.of(context)!;
    final options = [60, 120, 180, 300, 420, 600, 900];
    showModalBottomSheet(
      context: context,
      builder: (_) => ListView(
        children: options
            .map(
              (s) => ListTile(
                title: Text(l10n.minutesValue(s ~/ 60)),
                trailing: s == currentSeconds
                    ? Icon(
                        Icons.check,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : null,
                onTap: () async {
                  final saved = await _persistSettings(
                    SettingsUpdate(breakDurationSeconds: s),
                    l10n,
                  );
                  if (saved && mounted) Navigator.pop(context);
                },
              ),
            )
            .toList(),
      ),
    );
  }

  int _getSrValue(String key, int defaultValue) {
    final result = ref
        .read(settingsRepositoryProvider)
        .readAuxiliaryValue<int>(key, defaultValue: defaultValue);
    if (result.isFailure) {
      _logger.w('Failed to read SR config value for key "$key"', result.error);
      return defaultValue;
    }
    return result.data!;
  }

  Future<bool> _setSrValue(String key, int value, AppLocalizations l10n) async {
    final messenger = ScaffoldMessenger.of(context);
    final failureText = l10n.somethingWentWrong;
    final saveResult = await ref
        .read(settingsRepositoryProvider)
        .saveAuxiliaryValue(key, value);
    if (saveResult.isFailure) {
      _logger.w('Failed to set SR config', saveResult.error);
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text(failureText)));
      }
      return false;
    }
    ref.invalidate(settingsProvider);
    return true;
  }

  void _showSrMinIntervalDialog() {
    final l10n = AppLocalizations.of(context)!;
    final current = _getSrValue(
      SrConfig.keyMinIntervalDays,
      SrConfig.defaultMinIntervalDays,
    );
    final options = [1, 2, 3, 5, 7, 14, 30];
    showModalBottomSheet(
      context: context,
      builder: (_) => ListView(
        children: options
            .map(
              (d) => ListTile(
                title: Text('$d ${l10n.days}'),
                trailing: d == current
                    ? Icon(
                        Icons.check,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : null,
                onTap: () async {
                  final saved = await _setSrValue(
                    SrConfig.keyMinIntervalDays,
                    d,
                    l10n,
                  );
                  if (saved && mounted) Navigator.pop(context);
                },
              ),
            )
            .toList(),
      ),
    );
  }

  void _showSrMaxIntervalDialog() {
    final l10n = AppLocalizations.of(context)!;
    final current = _getSrValue(
      SrConfig.keyMaxIntervalDays,
      SrConfig.defaultMaxIntervalDays,
    );
    final options = [30, 60, 90, 180, 365];
    showModalBottomSheet(
      context: context,
      builder: (_) => ListView(
        children: options
            .map(
              (d) => ListTile(
                title: Text('$d ${l10n.days}'),
                trailing: d == current
                    ? Icon(
                        Icons.check,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : null,
                onTap: () async {
                  final saved = await _setSrValue(
                    SrConfig.keyMaxIntervalDays,
                    d,
                    l10n,
                  );
                  if (saved && mounted) Navigator.pop(context);
                },
              ),
            )
            .toList(),
      ),
    );
  }

  String _getDailyReviewLimitLabel(AppLocalizations l10n) {
    final limit = _getSrValue(
      SrConfig.keyDailyReviewLimit,
      SrConfig.defaultDailyReviewLimit,
    );
    return limit == 0 ? l10n.noLimit : l10n.questionsCount(limit);
  }

  void _showSrDailyReviewLimitDialog() {
    final l10n = AppLocalizations.of(context)!;
    final current = _getSrValue(
      SrConfig.keyDailyReviewLimit,
      SrConfig.defaultDailyReviewLimit,
    );
    final options = [0, 5, 10, 15, 20, 30, 50];
    showModalBottomSheet(
      context: context,
      builder: (_) => ListView(
        children: options
            .map(
              (d) => ListTile(
                title: Text(d == 0 ? l10n.noLimit : l10n.questionsCount(d)),
                trailing: d == current
                    ? Icon(
                        Icons.check,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : null,
                onTap: () async {
                  final saved = await _setSrValue(
                    SrConfig.keyDailyReviewLimit,
                    d,
                    l10n,
                  );
                  if (saved && mounted) Navigator.pop(context);
                },
              ),
            )
            .toList(),
      ),
    );
  }

  void _showSessionDurationDialog(int currentMinutes) {
    final l10n = AppLocalizations.of(context)!;
    final options = [15, 30, 45, 60, 90];
    showModalBottomSheet(
      context: context,
      builder: (_) => ListView(
        children: options
            .map(
              (m) => ListTile(
                title: Text(l10n.minutesValue(m)),
                trailing: m == currentMinutes
                    ? Icon(
                        Icons.check,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : null,
                onTap: () async {
                  final saved = await _persistSettings(
                    SettingsUpdate(sessionDurationMinutes: m),
                    l10n,
                  );
                  if (saved && mounted) Navigator.pop(context);
                },
              ),
            )
            .toList(),
      ),
    );
  }

  void _showAnalytics(SettingsBox settings) {
    final l10n = AppLocalizations.of(context)!;
    showModalBottomSheet(
      context: context,
      builder: (_) => Padding(
        padding: ResponsiveUtils.screenPadding(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(l10n.sessionsLabel),
              subtitle: Text(
                formatCompactNumber(
                  settings.totalSessionCount,
                  l10n.localeName,
                ),
              ),
            ),
            ListTile(
              title: Text(l10n.questionsLabel),
              subtitle: Text(
                formatCompactNumber(settings.totalQuestions, l10n.localeName),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportBackup() async {
    final l10n = AppLocalizations.of(context)!;

    if (!mounted) return;
    final includeSensitive = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.exportBackup),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.backupContainsSensitiveData),
            const SizedBox(height: 8),
            Text(
              l10n.sensitiveDataWillBeExcluded,
              style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(
                  ctx,
                ).colorScheme.errorContainer.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.warning_amber,
                        size: 20,
                        color: Theme.of(ctx).colorScheme.error,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.sensitiveDataWillBeExcluded,
                          style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: Theme.of(ctx).colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.apiKeyPlaintextWarning,
                    style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                      color: Theme.of(ctx).colorScheme.error,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.excludeSensitiveData),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.exportBackup),
          ),
        ],
      ),
    );

    // null = cancelled, false = full export, true = exclude sensitive
    if (includeSensitive == null || !mounted) return;

    try {
      var snapshot = _collectAllBoxData();
      if (snapshot.isFailure) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.backupExportFailedWithError(snapshot.error!)),
            ),
          );
        }
        return;
      }
      var boxData = snapshot.data!.boxData;

      // If user chose to exclude sensitive data, strip only credential
      // material: dropping the whole settings box also lost theme, font,
      // accessibility and prep-budget preferences on restore (#2077).
      if (includeSensitive == true) {
        DataBackupService.stripSensitiveSettings(boxData);
      } else {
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
                  l10n.backupExportFailedWithError(snapshot.error!),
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

      final boxSummaries =
          boxData.entries
              .where((e) => e.value.isNotEmpty)
              .map(
                (e) =>
                    '${_boxDisplayName(e.key)}: ${l10n.recordCount(e.value.length)}',
              )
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
                final tooShort =
                    password.isNotEmpty &&
                    password.length < _minBackupPasswordLength;
                final mismatch = !tooShort && password != confirmation;
                setInnerState(() {
                  passwordError = tooShort
                      ? l10n.backupPasswordTooShort(_minBackupPasswordLength)
                      : null;
                  confirmationError = mismatch
                      ? l10n.backupPasswordMismatch
                      : null;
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
                      if (includeSensitive == false) ...[
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Theme.of(
                              ctx,
                            ).colorScheme.errorContainer.withValues(alpha: 0.3),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.warning_amber,
                                size: 16,
                                color: Theme.of(ctx).colorScheme.error,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  l10n.apiKeyPlaintextWarning,
                                  style: Theme.of(ctx).textTheme.bodySmall
                                      ?.copyWith(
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
                        ...boxSummaries
                            .take(20)
                            .map(
                              (s) => Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 1,
                                ),
                                child: Text(
                                  s,
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                              ),
                            )
                      else ...[
                        ...boxSummaries
                            .take(19)
                            .map(
                              (s) => Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 1,
                                ),
                                child: Text(
                                  s,
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                              ),
                            ),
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
                            tooltip: revealPassword
                                ? l10n.hidePassword
                                : l10n.showPassword,
                            icon: Icon(
                              revealPassword
                                  ? Icons.visibility_off
                                  : Icons.visibility,
                            ),
                            onPressed: () => setInnerState(
                              () => revealPassword = !revealPassword,
                            ),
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

      final effectivePassword = encryptionPassword.isEmpty
          ? null
          : encryptionPassword;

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
                content: Text(
                  l10n.backupExportFailedWithError(
                    result.error ?? l10n.somethingWentWrong,
                  ),
                ),
              ),
            );
          }
          return;
        }
        late String sizeStr;
        if (kIsWeb) {
          sizeStr = '0 B';
        } else {
          final fileSize = await XFile(filePath).length();
          final localeName = l10n.localeName;
          sizeStr = fileSize > 1048576
              ? '${formatDecimal(fileSize / 1048576, localeName, maxFractionDigits: 1)} MB'
              : fileSize > 1024
              ? '${formatDecimal(fileSize / 1024, localeName, maxFractionDigits: 0)} KB'
              : '$fileSize B';
        }
        final shareText = l10n.exportBackup;
        // The export lives in the temp directory; delete it once the
        // share completes so the full backup does not linger there. A
        // failed share keeps the file so the user can retry (#921).
        final shareResult = await backupService.shareBackupFileAndCleanup(
          filePath: filePath,
          share: () => ShareHelper.shareWithOutcome(
            ShareParams(
              files: [XFile(filePath)],
              text:
                  '$shareText — ${DateTime.now().toIso8601String().substring(0, 10)}'
                  ' — ${l10n.recordCount(totalRecords)}, $sizeStr',
            ),
          ),
        );
        if (shareResult.isFailure) {
          _logger.w('Backup share failed', shareResult.error);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  l10n.backupExportFailedWithError(l10n.somethingWentWrong),
                ),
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
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(message)));
          }
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                l10n.backupExportFailedWithError(
                  result.error ?? l10n.somethingWentWrong,
                ),
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        _logger.w('Backup export failed', e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.backupExportFailedWithError(l10n.somethingWentWrong),
            ),
          ),
        );
      }
    }
  }

  String _boxDisplayName(String boxName) {
    final l10n = AppLocalizations.of(context)!;
    switch (boxName) {
      case HiveBoxNames.subjects:
        return l10n.backupBoxSubjects;
      case HiveBoxNames.topics:
        return l10n.backupBoxTopics;
      case HiveBoxNames.questions:
        return l10n.backupBoxQuestions;
      case HiveBoxNames.sources:
        return l10n.backupBoxSources;
      case HiveBoxNames.lessons:
        return l10n.backupBoxLessons;
      case HiveBoxNames.lessonBlocks:
        return l10n.backupBoxLessonBlocks;
      case HiveBoxNames.sessionsTyped:
        return l10n.backupBoxSessionsTyped;
      case HiveBoxNames.sessions:
        return l10n.backupBoxSessions;
      case HiveBoxNames.masteryStates:
        return l10n.backupBoxMasteryStates;
      case HiveBoxNames.questionMasteryStates:
        return l10n.backupBoxQuestionMasteryStates;
      case HiveBoxNames.questionEvaluations:
        return l10n.backupBoxQuestionEvaluations;
      case HiveBoxNames.learningPlans:
        return l10n.backupBoxLearningPlans;
      case HiveBoxNames.planAdherence:
        return l10n.backupBoxPlanAdherence;
      case HiveBoxNames.planAdherenceMetrics:
        return l10n.backupBoxPlanAdherenceMetrics;
      case HiveBoxNames.masteryImprovementMetrics:
        return l10n.backupBoxMasteryImprovementMetrics;
      case HiveBoxNames.conversations:
        return l10n.backupBoxConversations;
      case HiveBoxNames.tutorSessions:
        return l10n.backupBoxTutorSessions;
      case HiveBoxNames.topicDependencies:
        return l10n.backupBoxTopicDependencies;
      case HiveBoxNames.settings:
        return l10n.backupBoxSettings;
      case HiveBoxNames.profile:
        return l10n.backupBoxProfile;
      case HiveBoxNames.answers:
        return l10n.backupBoxAnswers;
      case HiveBoxNames.attempts:
        return l10n.backupBoxAttempts;
      case HiveBoxNames.badges:
        return l10n.backupBoxBadges;
      case HiveBoxNames.engagementNudges:
        return l10n.backupBoxEngagementNudges;
      case HiveBoxNames.focusSessions:
        return l10n.backupBoxFocusSessions;
      case HiveBoxNames.pendingActions:
        return l10n.backupBoxPendingActions;
      case HiveBoxNames.progress:
        return l10n.backupBoxProgress;
      case HiveBoxNames.tasks:
        return l10n.backupBoxTasks;
      case HiveBoxNames.studentAvailability:
        return l10n.backupBoxStudentAvailability;
      case HiveBoxNames.roadmaps:
        return l10n.backupBoxRoadmaps;
      case HiveBoxNames.llmTasks:
        return l10n.backupBoxLlmTasks;
      case HiveBoxNames.llmUsageRecords:
        return l10n.backupBoxLlmUsageRecords;
      case HiveBoxNames.agentMemory:
        return l10n.backupBoxAgentMemory;
      case HiveBoxNames.examResults:
        return l10n.backupBoxExamResults;
      case HiveBoxNames.studentId:
        return l10n.backupBoxStudentId;
      case HiveBoxNames.dashboardLayoutPrefs:
        return l10n.backupBoxDashboardLayout;
      case HiveBoxNames.dbVersion:
        return l10n.backupBoxDbVersion;
      default:
        return boxName;
    }
  }

  Future<void> _importBackup() async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final pickResult = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json', 'skbak'],
        dialogTitle: l10n.selectBackupFile,
      );
      if (pickResult == null || pickResult.files.isEmpty) return;
      final filePath = pickResult.files.single.path;
      if (filePath == null) return;
      // The picker can stay pending arbitrarily long; the screen may have
      // been popped while it was open, so `ref` is no longer usable here.
      if (!mounted) return;

      final backupService = ref.read(dataBackupServiceProvider);
      var result = await backupService.restoreData(filePath);
      if (result.error == DataBackupService.passwordRequired) {
        if (!mounted) return;
        var password = '';
        final enteredPassword = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.importBackup),
            content: TextField(
              autofocus: true,
              obscureText: true,
              decoration: InputDecoration(
                labelText: l10n.restoreBackupPassword,
              ),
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
          filePath,
          encryptionPassword: enteredPassword,
        );
      }
      if (result.isFailure) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                l10n.invalidBackupFileWithError(
                  result.error ?? l10n.somethingWentWrong,
                ),
              ),
            ),
          );
        }
        return;
      }

      final backupData = result.data;
      if (backupData == null) {
        _logger.w('Backup restore returned null payload');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                l10n.invalidBackupFileWithError(l10n.somethingWentWrong),
              ),
            ),
          );
        }
        return;
      }
      final data = backupData
        ..removeWhere(
          (name, _) =>
              !HiveBoxNames.allBackupBoxes.contains(name) ||
              !Hive.isBoxOpen(name),
        );
      if (!mounted) return;
      if (data.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.invalidBackupFileWithError(l10n.somethingWentWrong),
            ),
          ),
        );
        return;
      }

      // Show selective restore dialog
      final selectedBoxes = await _showSelectiveRestoreDialog(l10n, data);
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
          content: Text(l10n.selectedBoxesWillBeOverwritten),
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

      // Check for studentId mismatch (M2)
      String? backupStudentId;
      for (final records in filteredData.values) {
        for (final record in records) {
          if (record.containsKey('studentId') &&
              record['studentId'] is String) {
            backupStudentId = record['studentId'] as String;
            break;
          }
        }
        if (backupStudentId != null) break;
      }
      final currentStudentId =
          ref.read(studentIdServiceProvider).getStudentId().data ?? '';
      final idMismatch =
          backupStudentId != null && backupStudentId != currentStudentId;

      // Storage keys derived from the previous student id (availability and
      // plan-context entries, agent-memory keys). Passed to applyRestore so
      // restored records land under the current id instead of becoming
      // invisible under the old one.
      ({String previousId, String currentId})? studentIdRemap;
      if (idMismatch) {
        studentIdRemap = (
          previousId: backupStudentId,
          currentId: currentStudentId,
        );
      }

      if (idMismatch) {
        final reconcileStudentId = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.importConfirmTitle),
            content: Text(
              '${l10n.importPreview(1, 1)}\n\n'
              '${l10n.studentIdMismatchTitle}\n'
              '${l10n.studentIdMismatchBody(currentStudentId, backupStudentId!)}\n\n'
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

        // Rewrite all studentId fields to current ID
        for (final records in filteredData.values) {
          for (final record in records) {
            if (record.containsKey('studentId') &&
                record['studentId'] is String) {
              record['studentId'] = currentStudentId;
            }
          }
        }
      }

      // A legacy settings record may still carry plaintext API keys: older
      // builds persisted them in the settings JSON. Move them into secure
      // storage before the restore rewrites the record without them, so a
      // backup restore cannot silently discard the keys (#1371).
      final legacyCredentials = DataBackupService.extractLegacyCredentials(
        filteredData[HiveBoxNames.settings] ?? const [],
      );
      if (legacyCredentials.isNotEmpty) {
        final secure = ref.read(secureApiKeyServiceProvider);
        for (final entry in legacyCredentials.entries) {
          final saved = entry.key == 'apiKey'
              ? await secure.saveApiKey(entry.value)
              : await secure.saveBackupApiKey(entry.value);
          if (saved.isFailure) {
            _logger.w(
              'Failed to preserve legacy ${entry.key} during restore',
              saved.error,
            );
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    l10n.importFailedWithError(
                      saved.error ?? l10n.somethingWentWrong,
                    ),
                  ),
                ),
              );
            }
            return;
          }
        }
      }

      final restore = await backupService.applyRestore(
        filteredData,
        merge: restoreMethod == 'merge',
        deserialize: _deserializeRecord,
        studentIdRemap: studentIdRemap,
      );
      if (restore.isFailure) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                l10n.importFailedWithError(
                  restore.error ?? l10n.somethingWentWrong,
                ),
              ),
            ),
          );
        }
        return;
      }
      // The legacy session migration already ran inside applyRestore
      // (DatabaseMigration.resumeSessionMigrationAfterRestore): a v1 backup
      // restores legacy session boxes while db_version is device state, so
      // the service clears the one-shot flag and re-runs it exactly once.
      final restored = restore.data!;
      if (mounted) {
        ref.invalidate(settingsProvider);
        ref.invalidate(databaseProvider);
        ref.invalidate(subjectListProvider);
        ref.invalidate(masteryGraphServiceProvider);
        ref.invalidate(studyProgressTrackerProvider);
        ref.invalidate(mentorServiceProvider(currentStudentId));
        ref.invalidate(engagementSchedulerProvider);
        if (restored.allSkipped) {
          // Nothing was written (an all-skipped merge): reporting the
          // backup counts as a success would hide the dropped records.
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(l10n.importNothingRestored)));
          return;
        }
        final migrationError = restored.migrationError;
        if (migrationError != null) {
          // The data is restored but legacy sessions could not be migrated:
          // the providers above are already invalidated, so report the
          // partial success instead of a clean import.
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                l10n.importRestoredWithMigrationError(migrationError),
              ),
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
          SnackBar(
            content: Text(l10n.importFailedWithError(l10n.somethingWentWrong)),
          ),
        );
      }
    }
  }

  Future<Set<String>?> _showSelectiveRestoreDialog(
    AppLocalizations l10n,
    Map<String, List<Map<String, dynamic>>> data,
  ) async {
    final allKeys = data.keys.toList();
    final selected = Set<String>.from(allKeys);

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
                Row(
                  children: [
                    TextButton(
                      onPressed: () =>
                          setInnerState(() => selected.addAll(allKeys)),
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
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: selected.isNotEmpty
                  ? () => Navigator.pop(ctx, selected)
                  : null,
              child: Text(l10n.importBackup),
            ),
          ],
        ),
      ),
    );
  }

  Result<BackupSnapshot> _collectAllBoxData() {
    final service = ref.read(dataBackupServiceProvider);
    return service.collectAllBoxData();
  }

  dynamic _deserializeRecord(String boxName, Map<String, dynamic> json) {
    switch (boxName) {
      case HiveBoxNames.subjects:
        return Subject.fromJson(json);
      case HiveBoxNames.topics:
        return Topic.fromJson(json);
      case HiveBoxNames.questions:
        return Question.fromJson(json);
      case HiveBoxNames.sources:
        return Source.fromJson(json);
      case HiveBoxNames.lessons:
        return Lesson.fromJson(json);
      case HiveBoxNames.sessionsTyped:
        return Session.fromJson(json);
      case HiveBoxNames.masteryStates:
        return MasteryState.fromJson(json);
      case HiveBoxNames.questionMasteryStates:
        return QuestionMasteryState.fromJson(json);
      case HiveBoxNames.questionEvaluations:
        return QuestionEvaluation.fromJson(json);
      case HiveBoxNames.learningPlans:
        return PersonalLearningPlan.fromJson(json);
      case HiveBoxNames.planAdherence:
        return PlanAdherenceModel.fromJson(json);
      case HiveBoxNames.planAdherenceMetrics:
        // ok: stored as raw Map<String, dynamic> — metric aggregates
        return json;
      case HiveBoxNames.masteryImprovementMetrics:
        // Metrics export as maps but live in a typed box: rebuild the
        // object so the restore `accepts` check passes.
        return DataBackupService.decodeMasteryMetricRecord(json);
      case HiveBoxNames.conversations:
        return ConversationMessage.fromJson(json);
      case HiveBoxNames.tutorSessions:
        return TutorSession.fromJson(json);
      case HiveBoxNames.topicDependencies:
        return TopicDependency.fromJson(json);
      case HiveBoxNames.lessonBlocks:
        return LessonBlock.fromJson(json);
      case HiveBoxNames.attempts:
        return StudentAttempt.fromJson(json);
      case HiveBoxNames.badges:
        return BadgeModel.fromJson(json);
      case HiveBoxNames.engagementNudges:
        return EngagementNudgeModel.fromJson(json);
      case HiveBoxNames.focusSessions:
      case HiveBoxNames.sessions:
        return jsonEncode(json);
      case HiveBoxNames.pendingActions:
        return PendingActionModel.fromJson(json);
      case HiveBoxNames.tasks:
        return TaskModel.fromJson(json);
      case HiveBoxNames.settings:
        // The settings box mixes a SettingsBox payload with unrelated raw
        // values (prepBudgetCaps, quiet hours, ...): only the SettingsBox
        // record may go through SettingsBox.fromJson.
        return DataBackupService.decodeSettingsRecord(json);
      case HiveBoxNames.profile:
        return UserProfile.fromJson(json);
      case HiveBoxNames.studentAvailability:
        return StudentAvailabilityModel.fromJson(json);
      case HiveBoxNames.llmTasks:
        return LlmTask.fromJson(json).toJson();
      case HiveBoxNames.llmUsageRecords:
        return LlmUsageRecord.fromJson(json).toJson();
      case HiveBoxNames.answers:
        // Answers are stored as raw Map<String, dynamic>
        return json;
      case HiveBoxNames.progress:
        // Progress stats stored as raw Map<String, dynamic>
        return json;
      case HiveBoxNames.flashcards:
        return Flashcard.fromJson(json);
      case HiveBoxNames.studyGuides:
        return StudyGuide.fromJson(json);
      case HiveBoxNames.conceptMaps:
        return ConceptMap.fromJson(json);
      case HiveBoxNames.learningPreferences:
        return LearningPreference.fromMap(json);
      case HiveBoxNames.lessonRecaps:
        return LessonRecapModel.fromJson(json);
      case HiveBoxNames.lessonFeedback:
        return LessonFeedbackModel.fromJson(json);
      case HiveBoxNames.roadmaps:
        return RoadmapModel.fromJson(json);
      case HiveBoxNames.planAdvisorSuggestions:
        return PlanAdvisorSuggestionModel.fromJson(json);
      default:
        return json;
    }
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
              Text(
                l10n.usageSummary(
                  formatCurrency(totalCost, l10n.localeName),
                  formatDecimal(
                    totalTokens.toDouble(),
                    l10n.localeName,
                    minFractionDigits: 0,
                  ),
                  formatDecimal(avgCost, l10n.localeName, minFractionDigits: 4),
                ),
              ),
              const SizedBox(height: 16),
              if (perFeature.isNotEmpty) ...[
                const Divider(),
                ...perFeature.entries.map(
                  (e) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(tokenUsageFeatureLabel(e.key, l10n)),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            l10n.tokensLabel(
                              formatDecimal(
                                e.value.toDouble(),
                                l10n.localeName,
                                minFractionDigits: 0,
                              ),
                            ),
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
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
                  color: Theme.of(
                    ctx,
                  ).colorScheme.tertiaryContainer.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.info_outline,
                          size: 16,
                          color: Theme.of(ctx).colorScheme.tertiary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          l10n.signOutClearList,
                          style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            fontWeight: AppWeight.emphasis,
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
                    Row(
                      children: [
                        Icon(
                          Icons.check_circle_outline,
                          size: 16,
                          color: Theme.of(ctx).colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          l10n.signOutPreservesStudyData,
                          style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: Theme.of(ctx).colorScheme.primary,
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
            TextButton(
              onPressed: () => Navigator.pop(ctx, _SignOutResult.cancelled),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                ctx,
                clearData
                    ? (backupFirst
                          ? _SignOutResult.signOutBackupAndClear
                          : _SignOutResult.signOutAndClear)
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

    if (result == _SignOutResult.signOutAndClear ||
        result == _SignOutResult.signOutBackupAndClear) {
      final cleared = await ref
          .read(dataBackupServiceProvider)
          .clearStudyData();
      if (!mounted) return;
      if (cleared.isFailure) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.clearStudyDataFailed(cleared.error!))),
        );
        return;
      }
    }

    final keysCleared = await ref.read(secureApiKeyServiceProvider).clearAll();
    if (!mounted) return;
    if (keysCleared.isFailure) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.somethingWentWrong)));
      return;
    }

    final clearedSettings = await ref
        .read(settingsProvider.notifier)
        .updateSettings(
          const SettingsUpdate(
            apiKey: '',
            selectedModel: '',
            backupApiKey: '',
            backupModel: '',
          ),
        );
    if (!mounted) return;
    if (clearedSettings.isFailure) {
      _logger.w('Failed to clear settings on sign out', clearedSettings.error);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.somethingWentWrong)));
      return;
    }
    resetLlmConfig(ref);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.signOutComplete)));
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _showOnboardingTour(BuildContext context) async {
    await ref.read(onboardingServiceProvider).resetOnboarding();
    if (!context.mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const OnboardingDialog(),
    );
  }
}

enum _SignOutResult {
  cancelled,
  signOutOnly,
  signOutAndClear,
  signOutBackupAndClear,
}

final Logger _aboutDialogLogger = const Logger('SettingsScreen');

void _showAboutDialog(BuildContext context) async {
  final l10n = AppLocalizations.of(context)!;
  String version = l10n.aboutVersion;
  try {
    final info = await getPackageInfo().timeout(
      const Duration(milliseconds: 200),
    );
    if (info.version.isNotEmpty) {
      version = '${info.version}+${info.buildNumber}';
    }
  } catch (e) {
    _aboutDialogLogger.w('Failed to get package info: $e');
  }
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

Future<PackageInfo> getPackageInfo() => PackageInfo.fromPlatform();

class _AiModelLoadingSheet extends StatefulWidget {
  final String apiKey;
  final String currentModel;
  final LlmProvider llmProvider;
  final String apiBaseUrl;
  final Future<bool> Function(String modelId) onModelSelected;

  const _AiModelLoadingSheet({
    required this.apiKey,
    required this.currentModel,
    required this.llmProvider,
    this.apiBaseUrl = '',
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
    // A retry must clear the previous error first, otherwise a successful
    // reload would still render the stale error view.
    if (_error != null) {
      setState(() {
        _error = null;
        _isLoading = true;
      });
    }
    try {
      final modelService = ModelListingService(
        apiKey: widget.apiKey,
        baseUrl: widget.apiBaseUrl,
        provider: widget.llmProvider,
      );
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
      final items = models
          .map((m) => _ModelItem(name: m.name, provider: m.provider, id: m.id))
          .toList();
      setState(() {
        _models = items;
        _isLoading = false;
      });
    } on TimeoutException {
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
    }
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
            Text(
              loadError,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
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
                      .map(
                        (m) => ListTile(
                          title: Text(m.name),
                          subtitle: Text(m.provider),
                          trailing: m.id == widget.currentModel
                              ? Icon(
                                  Icons.check_circle,
                                  color: Theme.of(context).colorScheme.primary,
                                )
                              : null,
                          onTap: () async {
                            final saved = await widget.onModelSelected(m.id);
                            if (saved && context.mounted)
                              Navigator.pop(context);
                          },
                        ),
                      )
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

  @override
  void initState() {
    super.initState();
    _loadFailedCount();
  }

  Future<void> _loadFailedCount() async {
    try {
      final repo = SourceRepository();
      await repo.init();
      final failedResult = await repo.getFailed();
      if (failedResult.isFailure) {
        _logger.w('Failed to load failed count: ${failedResult.error}');
        return;
      }
      final failed = failedResult.data ?? [];
      if (mounted) setState(() => _failedCount = failed.length);
    } catch (e) {
      _logger.w('Failed to load failed count', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListTile(
      leading: _failedCount > 0
          ? Badge(
              label: Text(
                formatDecimal(
                  _failedCount.toDouble(),
                  l10n.localeName,
                  maxFractionDigits: 0,
                ),
              ),
              child: const Icon(Icons.error_outline),
            )
          : const Icon(Icons.error_outline),
      title: Text(l10n.failedUploads),
      subtitle: Text(
        _failedCount > 0
            ? l10n.sourceCountFailed(_failedCount)
            : l10n.noFailedUploads,
      ),
      trailing: DirectionalChevron(),
      onTap: () => Navigator.pushNamed(context, AppRoutes.contentLibrary),
    );
  }
}

class _AiTaskMonitorTile extends ConsumerStatefulWidget {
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
    _failedCount = _taskManager.tasks
        .where((t) => t.status == LlmTaskStatus.failed)
        .length;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final total = _activeCount + _failedCount;

    return ListTile(
      leading: total > 0
          ? Badge(
              label: Text(
                formatDecimal(
                  total.toDouble(),
                  l10n.localeName,
                  maxFractionDigits: 0,
                ),
              ),
              child: const Icon(Icons.monitor_heart),
            )
          : const Icon(Icons.monitor_heart),
      title: Text(l10n.aiTaskMonitor),
      subtitle: Text(
        _activeCount > 0 || _failedCount > 0
            ? l10n.viewActiveAiTasks
            : l10n.noActiveAiTasks,
      ),
      trailing: DirectionalChevron(),
      onTap: () => Navigator.pushNamed(context, AppRoutes.llmTasks),
    );
  }
}

class _ModelItem {
  final String name;
  final String provider;
  final String id;

  const _ModelItem({
    required this.name,
    required this.provider,
    required this.id,
  });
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
    final loadError =
        ref.watch(prepBudgetLoadErrorProvider) ?? controller.loadError;
    // A failed save reverts the edited value in the controller; show it too so
    // the student is not left wondering why the toggle jumped back (#1557).
    final saveError =
        ref.watch(prepBudgetSaveErrorProvider) ?? controller.saveError;
    // Edits are refused while the load is in flight (a late load would revert
    // them), so the controls are disabled until it finishes (#1557).
    final isLoading = controller.isLoading;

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
            onChanged: isLoading ? null : (v) => controller.setEnabled(v),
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
          onChanged: isLoading ? null : (v) => controller.setEnabled(v),
        ),
        const SizedBox(height: 8),
        ...PrepCategory.values.map(
          (category) => _PrepCategoryRow(
            category: category,
            percent: budget.percentFor(category),
            cap: budget.caps[category] ?? 0,
            spent: spending[category] ?? 0,
            remaining: service.remainingFor(category),
            cost: costs[category] ?? 0.0,
            onPercentChanged: isLoading
                ? null
                : (value) => controller.setCategoryPercent(category, value),
          ),
        ),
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
          onQuietHoursChanged: (start, end) =>
              controller.setQuietHours(startHour: start, endHour: end),
        ),
        const SizedBox(height: 8),
        _PerSubjectPrepSection(
          budget: budget,
          onSubjectToggled: isLoading
              ? null
              : (subjectId, enabled) =>
                    controller.setSubjectPrepEnabled(subjectId, enabled),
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
    final startHour = safeDropdown<int>(
      items: _hourItems,
      current: budget.quietHoursStart,
      fallback: (budget.quietHoursStart ?? 0).clamp(0, 23).toInt(),
    );
    final endHour = safeDropdown<int>(
      items: _hourItems,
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
              Text(
                l10n.quietHours,
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: AppWeight.medium),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.quietHoursDesc,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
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
                              ? (v) =>
                                    onQuietHoursChanged(v, budget.quietHoursEnd)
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
                              ? (v) => onQuietHoursChanged(
                                  budget.quietHoursStart,
                                  v,
                                )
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
                        ? () => _showStartHourPicker(context)
                        : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<DropdownMenuItem<int>> get _hourItems => _hours
      .map(
        (h) => DropdownMenuItem(
          value: h,
          child: Text('${h.toString().padLeft(2, '0')}:00'),
        ),
      )
      .toList();

  void _showStartHourPicker(BuildContext context) {
    showModalBottomSheet<int?>(
      context: context,
      builder: (_) => Column(
        mainAxisSize: MainAxisSize.min,
        children: _hours
            .map(
              (h) => ListTile(
                title: Text('${h.toString().padLeft(2, '0')}:00'),
                onTap: () => Navigator.pop(context, h),
              ),
            )
            .toList(),
      ),
    ).then((start) {
      if (start == null) return;
      if (!context.mounted) return;
      _showEndHourPicker(context, start);
    });
  }

  void _showEndHourPicker(BuildContext context, int startHour) {
    showModalBottomSheet<int?>(
      context: context,
      builder: (_) => Column(
        mainAxisSize: MainAxisSize.min,
        children: _hours
            .map(
              (h) => ListTile(
                title: Text('${h.toString().padLeft(2, '0')}:00'),
                onTap: () => Navigator.pop(context, h),
              ),
            )
            .toList(),
      ),
    ).then((end) {
      if (end == null) return;
      onQuietHoursChanged(startHour, end);
    });
  }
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
              Text(
                l10n.perSubjectPrep,
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: AppWeight.medium),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.perSubjectPrepDesc,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              subjectsAsync.when(
                data: (subjects) {
                  if (subjects.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        l10n.noSubjectsAdded,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    );
                  }
                  return Column(
                    children: subjects.map((subject) {
                      final isEnabled = budget.isPrepEnabledForSubject(
                        subject.id,
                      );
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
                error: (e, st) => Text(
                  l10n.failedToLoadSubjects,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrepCategoryRow extends StatelessWidget {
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
  Widget build(BuildContext context) {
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
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: AppWeight.medium,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                l10n.prepCapPercent(percent),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: AppWeight.emphasis,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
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
              formatCurrency(
                cost,
                l10n.localeName,
                minFractionDigits: 2,
                maxFractionDigits: 2,
              ),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 4),
          Slider(
            value: percent.toDouble(),
            min: 0,
            max: 100,
            divisions: 100,
            label: l10n.prepCapPercent(percent),
            activeColor: Theme.of(context).colorScheme.primary,
            inactiveColor: Theme.of(
              context,
            ).colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
            onChanged: onPercentChanged == null
                ? null
                : (value) => onPercentChanged!(value.round()),
          ),
        ],
      ),
    );
  }
}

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
