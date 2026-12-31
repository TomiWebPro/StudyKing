// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/n77_shapes.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/config/locale_config.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show
        settingsRepositoryProvider,
        localeProvider,
        settingsProvider,
        notificationServiceProvider;

import '../data/models/settings_update.dart';

import 'package:studyking/core/errors/result.dart' show Result;
import 'package:studyking/core/providers/secure_api_key_provider.dart'
    show secureApiKeyServiceProvider;
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdProvider, studentIdServiceProvider;
import 'package:studyking/features/settings/providers/settings_providers.dart'
    show dataBackupServiceProvider;

import '../data/models/user_profile_model.dart';
import 'llm_config_reset.dart';

import 'package:studyking/l10n/generated/app_localizations.dart';

import '../../../../core/utils/logger.dart';
import '../../../../core/utils/string_extensions.dart';

import 'package:studyking/core/widgets/widgets.dart';

extension _AppLocaleLabel on AppLocale {
  String localizedLabel(AppLocalizations l10n) => switch (this) {
    AppLocale.en => l10n.localeEn,
    AppLocale.es => l10n.localeEs,
    AppLocale.zh => l10n.localeZh,
    AppLocale.de => l10n.localeDe,
  };
}

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  /// Human-readable name for a stored avatar icon key, e.g.
  /// `Icons.local_hospital` becomes `Local hospital`. Used for semantics
  /// labels so screen readers never announce developer tokens like
  /// `Icons.school` (#1501).
  @visibleForTesting
  static String avatarNameForKey(String iconKey) {
    const iconPrefix = 'Icons.';
    final rawName = iconKey.startsWith(iconPrefix)
        ? iconKey.substring(iconPrefix.length)
        : iconKey;
    final words = rawName.replaceAll('_', ' ').trim();
    if (words.isEmpty) return 'Avatar';
    return words[0].toUpperCase() + words.substring(1);
  }

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  static final Logger _logger = const Logger('ProfileScreen');
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _learningGoalController = TextEditingController();

  String? _avatarIconKey;
  bool _isLoading = true;
  String? _error;
  bool _errorIsLocalized = false;
  bool _isSaving = false;
  String _profileId = 'default_profile';
  bool _notificationsEnabled = true;
  // Last value known to be persisted in SettingsBox.studyRemindersEnabled
  // (the effective notifications gate). The Profile switch is wired to
  // that setting, not only to the legacy UserProfile.notificationsEnabled.
  bool _persistedNotificationsEnabled = true;
  // Profile as loaded from the repository, used as the merge base on save
  // so fields the form does not edit round-trip instead of being dropped.
  UserProfile? _loadedProfile;
  String _language = 'en';
  // Language last known to be persisted in the profile. The dropdown
  // persists on change, so this is only needed to revert the preview when
  // that write fails (#418).
  String _persistedLanguage = 'en';
  bool _isSavingLanguage = false;

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  Future<void> _loadUserData() async {
    setState(() {
      _isLoading = true;
      _error = null;
      _errorIsLocalized = false;
    });
    try {
      final repository = ref.read(settingsRepositoryProvider);
      final profileResult = await repository.getProfileData();

      if (profileResult.isFailure) {
        _logger.w('Error loading profile: ${profileResult.error}');
        if (mounted) {
          setState(() {
            _isLoading = false;
            _error = profileResult.error;
            _errorIsLocalized = false;
            _avatarIconKey = 'Icons.person';
          });
        }
        return;
      }

      final profile = profileResult.data;
      // The effective notifications gate is SettingsBox.studyRemindersEnabled
      // (consumed by EngagementScheduler); UserProfile.notificationsEnabled
      // is only a legacy mirror. Initialise the switch from the effective
      // setting and fall back to the profile field if settings cannot load.
      final settingsResult = await repository.getSettings();
      final bool effectiveNotifications;
      if (settingsResult.isSuccess && settingsResult.data != null) {
        effectiveNotifications = settingsResult.data!.studyRemindersEnabled;
      } else {
        _logger.w(
          'Error loading settings for notifications switch: ${settingsResult.error}',
        );
        effectiveNotifications = profile?.notificationsEnabled ?? true;
      }
      if (profile != null && mounted) {
        // '' means no language chosen yet: fall back to the active locale
        // (device-detected at startup) so the dropdown always has a value.
        final requestedLanguage = profile.language.normalized.isNotEmpty
            ? profile.language.normalized
            : ref.read(localeProvider).languageCode;
        final effectiveLanguage =
            AppLocale.values.any(
              (l) => l.locale.languageCode == requestedLanguage,
            )
            ? requestedLanguage
            : 'en';
        setState(() {
          _isLoading = false;
          _loadedProfile = profile;
          _profileId = profile.id;
          _avatarIconKey = profile.avatarIcon;
          _nameController.text = profile.name;
          _learningGoalController.text = profile.learningGoal ?? '';
          _notificationsEnabled = effectiveNotifications;
          _persistedNotificationsEnabled = effectiveNotifications;
          _language = effectiveLanguage;
          _persistedLanguage = effectiveLanguage;
        });
        ref.read(localeProvider.notifier).state = Locale(effectiveLanguage);
      } else if (mounted) {
        setState(() {
          _isLoading = false;
          _loadedProfile = null;
          _avatarIconKey = 'Icons.person';
          _notificationsEnabled = effectiveNotifications;
          _persistedNotificationsEnabled = effectiveNotifications;
          _persistedLanguage = ref.read(localeProvider).languageCode;
        });
      }
    } catch (e) {
      _logger.w('Error loading profile', e);
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorIsLocalized = true;
        });
      }
    }
  }

  /// Persists the Notifications switch to the settings master switch
  /// (SettingsBox.studyRemindersEnabled) through the settings controller,
  /// so EngagementScheduler (which main feeds from settingsProvider)
  /// actually suppresses reminders when it is off. Reverts the switch
  /// if the persisted update fails.
  Future<void> _setNotificationsEnabled(bool value) async {
    setState(() => _notificationsEnabled = value);
    final result = await ref
        .read(settingsProvider.notifier)
        .updateSettings(SettingsUpdate(studyRemindersEnabled: value));
    if (!mounted) return;
    if (result.isFailure) {
      _logger.w('Error updating notifications setting: ${result.error}');
      setState(() => _notificationsEnabled = _persistedNotificationsEnabled);
      showAppSnackBar(
        context,
        AppLocalizations.of(context)!.somethingWentWrong,
        kind: AppSnackBarKind.error,
      );
      return;
    }
    _persistedNotificationsEnabled = value;
  }

  /// Persists the language as soon as it is picked, so the previewed app
  /// locale and the stored profile never disagree (single source of truth,
  /// architect CONVERGE `locale-source-of-truth`, #418). On failure the
  /// preview is reverted and the error is surfaced.
  Future<void> _setLanguage(String value) async {
    final previousLanguage = _persistedLanguage;
    // Captured before the await: once this State is disposed `ref` is no
    // longer usable, but the locale preview is app-wide and must still be
    // reverted on failure (the notifier outlives the screen).
    final localeNotifier = ref.read(localeProvider.notifier);
    setState(() {
      _language = value;
      _isSavingLanguage = true;
    });
    localeNotifier.state = Locale(value);
    try {
      final repository = ref.read(settingsRepositoryProvider);
      final fallback =
          _loadedProfile ??
          UserProfile(id: _profileId, name: _nameController.text.trim());
      // Merges onto the profile as stored when the write runs, so a full
      // save that is queued earlier is not overwritten by this snapshot.
      final result = await repository.updateProfileLanguage(
        value,
        fallback: fallback,
      );
      if (result.isFailure) {
        _logger.w('Error persisting language: ${result.error}');
        localeNotifier.state = Locale(previousLanguage);
        if (!mounted) return;
        setState(() => _language = previousLanguage);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.somethingWentWrong),
          ),
        );
        return;
      }
      _persistedLanguage = value;
      _loadedProfile = result.data;
    } catch (e) {
      _logger.w('Error persisting language', e);
      localeNotifier.state = Locale(previousLanguage);
      if (!mounted) return;
      setState(() => _language = previousLanguage);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.somethingWentWrong),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSavingLanguage = false);
    }
  }

  Future<void> _saveProfile() async {
    final l10n = AppLocalizations.of(context)!;
    final trimmedName = _nameController.text.trim();
    if (trimmedName.isEmpty) {
      showAppSnackBar(
        context,
        l10n.nameIsRequired,
        kind: AppSnackBarKind.error,
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final repository = ref.read(settingsRepositoryProvider);

      // Persist any notifications toggle that has not reached the
      // effective settings gate yet (e.g. toggled just before Save).
      if (_notificationsEnabled != _persistedNotificationsEnabled) {
        final updateResult = await ref
            .read(settingsProvider.notifier)
            .updateSettings(
              SettingsUpdate(studyRemindersEnabled: _notificationsEnabled),
            );
        if (updateResult.isFailure) {
          _logger.w(
            'Error saving notifications setting: ${updateResult.error}',
          );
          if (mounted) {
            showAppSnackBar(
              context,
              l10n.errorSavingProfile(updateResult.error ?? l10n.somethingWentWrong),
              kind: AppSnackBarKind.error,
            );
          }
          return;
        }
        _persistedNotificationsEnabled = _notificationsEnabled;
      }

      // Merge onto the loaded profile so fields this form does not edit
      // (studentId, preferredStudyTime, accessibilityPrefs) round-trip
      // instead of being dropped by a freshly built record. Built
      // explicitly rather than via copyWith because copyWith cannot
      // clear the nullable edited fields (learningGoal/avatarIcon).
      final base =
          _loadedProfile ?? UserProfile(id: _profileId, name: trimmedName);
      final trimmedGoal = _learningGoalController.text.trim();
      final profile = UserProfile(
        id: base.id,
        name: trimmedName,
        studentId: base.studentId,
        avatarIcon: _avatarIconKey,
        learningGoal: trimmedGoal.isEmpty ? null : trimmedGoal,
        preferredStudyTime: base.preferredStudyTime,
        notificationsEnabled: _notificationsEnabled,
        language: _language,
        accessibilityPrefs: base.accessibilityPrefs,
      );

      // Save to repository
      final saveResult = await repository.saveProfileData(profile);
      if (saveResult.isFailure) {
        if (mounted) {
          showAppSnackBar(
            context,
            l10n.errorSavingProfile(saveResult.error ?? l10n.somethingWentWrong),
            kind: AppSnackBarKind.error,
          );
        }
        return;
      }

      _loadedProfile = profile;
      _persistedLanguage = _language;

      // A save that outlives its route must not pop the screen below
      // (#1880): `mounted` stays true during the pop animation, so also
      // require this route to still be the current one.
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      showAppSnackBar(
        context,
        l10n.profileSavedSuccessfully,
        kind: AppSnackBarKind.success,
      );
      Navigator.pop(context);
    } catch (e) {
      _logger.w('Error saving profile', e);
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      showAppSnackBar(
        context,
        l10n.somethingWentWrong,
        kind: AppSnackBarKind.error,
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  static const double _avatarOptionSize = 64;
  static const double _avatarOptionSpacing = 12;

  static const Map<String, IconData> _avatarOptions = {
    'Icons.person': Icons.person,
    'Icons.face': Icons.face,
    'Icons.school': Icons.school,
    'Icons.local_hospital': Icons.local_hospital,
    'Icons.leaderboard': Icons.leaderboard,
    'Icons.emoji_events': Icons.emoji_events,
    'Icons.sports_tennis': Icons.sports_tennis,
    'Icons.coffee': Icons.coffee,
    'Icons.pets': Icons.pets,
    'Icons.science': Icons.science,
    'Icons.music_note': Icons.music_note,
    'Icons.book': Icons.book,
    'Icons.computer': Icons.computer,
    'Icons.favorite': Icons.favorite,
    'Icons.star': Icons.star,
    'Icons.work': Icons.work,
  };

  static IconData _iconForKey(String iconKey) =>
      _avatarOptions[iconKey] ?? Icons.person;

  void _pickAvatar() {
    final l10n = AppLocalizations.of(context)!;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: ResponsiveUtils.screenPadding(context)
              .copyWith(top: 24, bottom: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.chooseAvatar,
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: AppWeight.emphasis),
              ),
              const SizedBox(height: 24),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: _avatarOptionSpacing,
                runSpacing: _avatarOptionSpacing,
                children: [
                  for (final iconKey in _avatarOptions.keys)
                    _buildAvatarChoice(iconKey),
                ],
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(l10n.cancel),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAvatarChoice(String iconKey) {
    final l10n = AppLocalizations.of(context);
    final IconData icon = _iconForKey(iconKey);
    final String avatarName = ProfileScreen.avatarNameForKey(iconKey);
    final bool isSelected = _avatarIconKey == iconKey;
    final colorScheme = Theme.of(context).colorScheme;
    final primary = colorScheme.primary;

    return Semantics(
      label: l10n?.selectAvatar(avatarName) ?? 'Select avatar $avatarName',
      selected: isSelected,
      button: true,
      child: InkWell(
        onTap: () {
          setState(() => _avatarIconKey = iconKey);
          Navigator.pop(context);
        },
        customBorder: _avatarShape(16),
        child: Container(
          width: _avatarOptionSize,
          height: _avatarOptionSize,
          decoration: _avatarPlate(
            16,
            isSelected ? primary : colorScheme.surfaceContainerHighest,
            BorderSide(
              color: isSelected ? primary : colorScheme.outlineVariant,
              width: isSelected ? 3 : 1.5,
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                icon,
                size: 32,
                color: isSelected
                    ? colorScheme.onPrimary
                    : colorScheme.onSurfaceVariant,
              ),
              if (isSelected)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colorScheme.onPrimary,
                      border: Border.all(color: primary, width: 2),
                    ),
                    child: Icon(Icons.check, size: 16, color: primary),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Decoration _avatarPlate(
    double cut,
    Color color, [
    BorderSide edge = BorderSide.none,
  ]) => N77Style.maybeOf(context) == null
      ? BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: edge == BorderSide.none ? null : Border.fromBorderSide(edge),
        )
      : ShapeDecoration(
          shape: _avatarShape(cut).copyWith(side: edge),
          color: color,
        );

  /// Round, or without its corners where nothing is round.
  OutlinedBorder _avatarShape(double cut) => N77Style.maybeOf(context) == null
      ? const CircleBorder()
      : N77CutBorder(
          cuts: N77Cuts(
            topLeft: cut,
            topRight: cut,
            bottomRight: cut,
            bottomLeft: cut,
          ),
        );

  @override
  void dispose() {
    _nameController.dispose();
    _learningGoalController.dispose();
    super.dispose();
  }

  IconData _getIconFromAvatar() =>
      _iconForKey(_avatarIconKey ?? 'Icons.person');

  @override
  Widget build(BuildContext context) {
    ref.watch(localeProvider);
    final l10n = AppLocalizations.of(context)!;
    final languageDropdown = safeDropdown<String>(
      items: AppLocale.values.map(
        (appLocale) => DropdownMenuItem(
          value: appLocale.locale.languageCode,
          child: Text(appLocale.localizedLabel(l10n)),
        ),
      ),
      current: _language,
      fallback: AppLocale.values.first.locale.languageCode,
    );

    if (_isLoading) {
      return const Scaffold(body: LoadingScreen());
    }

    if (_error != null || _errorIsLocalized) {
      return Scaffold(
        appBar: AppBar(title: N77Head(l10n.profile)),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.error_outline,
                size: 64,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: 16),
              Text(
                l10n.somethingWentWrong,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  _errorIsLocalized ? l10n.somethingWentWrong : _error!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _loadUserData,
                icon: const Icon(Icons.refresh),
                label: Text(l10n.retry),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: N77Head(l10n.profile),
        actions: [
          if (_isSaving)
            ResponsiveUtils.loaderInTouchTarget()
          else
            IconButton(
              icon: const Icon(Icons.save),
              onPressed: _saveProfile,
              tooltip: l10n.save,
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: ResponsiveUtils.screenPadding(context),
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Avatar
            Center(
              child: Semantics(
                label: l10n.chooseAvatar,
                button: true,
                child: InkWell(
                  key: const Key('avatarPickerTrigger'),
                  onTap: _pickAvatar,
                  customBorder: _avatarShape(24),
                  child: Container(
                    width: 100,
                    height: 100,
                    decoration: _avatarPlate(
                      24,
                      Theme.of(context).colorScheme.primary
                          .withValues(alpha: 0.1),
                    ),
                    child: _avatarIconKey != null
                        ? Icon(
                            _getIconFromAvatar(),
                            size: 50,
                            color: Theme.of(context).colorScheme.primary,
                          )
                        : Icon(
                            Icons.person,
                            size: 50,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 32),

            // Form fields
            FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FocusTraversalOrder(
                    order: const NumericFocusOrder(1),
                    child: _buildTextField(
                      controller: _nameController,
                      label: l10n.fullName,
                      hintText: l10n.enterYourName,
                      prefixIcon: Icons.person,
                      required: true,
                      inputFormatters: [LengthLimitingTextInputFormatter(60)],
                    ),
                  ),
                  const SizedBox(height: 16),

                  FocusTraversalOrder(
                    order: const NumericFocusOrder(2),
                    child: _buildTextField(
                      controller: _learningGoalController,
                      label: l10n.learningGoal,
                      hintText: l10n.learningGoalHint,
                      prefixIcon: Icons.school,
                      inputType: TextInputType.text,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),

            // Account Information
            Card(
              child: Padding(
                padding: ResponsiveUtils.cardPadding(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.accountInformation,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: AppWeight.emphasis),
                    ),
                    const SizedBox(height: 16),
                    Semantics(
                      label: l10n.language,
                      child: ListTile(
                        leading: const Icon(Icons.language),
                        title: Text(l10n.language),
                        subtitle: Text(
                          AppLocale.values
                                  .where(
                                    (l) => l.locale.languageCode == _language,
                                  )
                                  .firstOrNull
                                  ?.displayName ??
                              _language,
                        ),
                        trailing: DropdownButton<String>(
                          // Keep master's #209 sanitized value/items; keep the
                          // PR's #418 persist-immediately handler (the locale
                          // preview is updated inside _setLanguage only after
                          // the persisted value is accepted).
                          value: languageDropdown.value,
                          items: languageDropdown.items,
                          onChanged: _isSavingLanguage
                              ? null
                              : (value) {
                                  if (value != null && value != _language) {
                                    unawaited(_setLanguage(value));
                                  }
                                },
                        ),
                      ),
                    ),
                    Semantics(
                      label: l10n.notifications,
                      child: SwitchListTile(
                        value: _notificationsEnabled,
                        onChanged: _setNotificationsEnabled,
                        secondary: const Icon(Icons.notifications_active),
                        title: Text(l10n.notifications),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 32),

            // Delete Account Warning
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: ResponsiveUtils.cardPadding(context),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning,
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        l10n.deleteAccountWarning,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _showDeleteConfirmation(context),
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context)
                            .colorScheme
                            .onErrorContainer,
                      ),
                      child: Text(l10n.delete),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  void _showDeleteConfirmation(BuildContext context) {
    showDialog<void>(
      context: context,
      // Dismissing the dialog mid-purge used to close it while the purge kept
      // running, losing the success/error feedback (#2378). The dialog now
      // owns the purge and cannot be dismissed while it is in flight.
      barrierDismissible: false,
      builder: (context) => const _DeleteAccountDialog(),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required String hintText,
    required IconData prefixIcon,
    TextInputType inputType = TextInputType.text,
    bool required = false,
    List<TextInputFormatter>? inputFormatters,
  }) {
    final theme = Theme.of(context);
    final hintStyle = theme.textTheme.bodyLarge?.copyWith(
      color:
          theme.inputDecorationTheme.hintStyle?.color ??
          theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(fontWeight: AppWeight.emphasis),
              ),
            ),
            if (required) ...[
              const SizedBox(width: 4),
              Semantics(
                label: AppLocalizations.of(context)!.requiredField,
                child: Text(
                  AppLocalizations.of(context)!.requiredFieldIndicator,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        // The visible heading above is not associated with the field, so give
        // the field itself an accessible name; the example stays visual only
        // (#2710).
        Semantics(
          label: label,
          child: TextField(
            controller: controller,
            keyboardType: inputType,
            inputFormatters: inputFormatters,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              hint: ExcludeSemantics(child: Text(hintText, style: hintStyle)),
              border: const OutlineInputBorder(),
              prefixIcon: Icon(prefixIcon),
            ),
          ),
        ),
      ],
    );
  }
}

/// Confirmation dialog for the delete-account flow.
///
/// Owns the purge so its outcome cannot be lost: the dialog is not
/// barrier-dismissible, the back gesture cannot pop it while the purge is
/// running ([PopScope]), and both buttons are disabled meanwhile (#2378).
/// On failure it stays open so the user can retry or cancel; on success it
/// replaces the stack with the restart-required surface (#3340).
class _DeleteAccountDialog extends ConsumerStatefulWidget {
  const _DeleteAccountDialog();

  @override
  ConsumerState<_DeleteAccountDialog> createState() =>
      _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends ConsumerState<_DeleteAccountDialog> {
  static final Logger _logger = const Logger('DeleteAccountDialog');

  static const _steps = <String>[
    'notifications',
    'studyData',
    'backupFiles',
    'apiKeys',
    'settings',
    'profile',
    'studentIdentity',
    'storageKey',
  ];

  bool _purging = false;

  /// Steps still to run. A retry repeats only what failed: re-running a
  /// destructive step that already succeeded would be pointless at best.
  List<String> _pendingSteps = _steps;
  final List<String> _deletedSteps = <String>[];
  String? _report;

  Future<Result<void>> _runStep(String step) async {
    final settings = ref.read(settingsRepositoryProvider);
    return switch (step) {
      'notifications' =>
        await ref.read(notificationServiceProvider).cancelAll(),
      'studyData' =>
        await ref.read(dataBackupServiceProvider).clearStudyData(),
      // The auto-backup generations are a readable copy of the study data,
      // so they are deleted with it (#3715).
      'backupFiles' =>
        await ref.read(dataBackupServiceProvider).purgeBackupFiles(),
      'apiKeys' => await ref.read(secureApiKeyServiceProvider).clearAll(),
      'settings' => await settings.clearSettings(),
      'profile' => await settings.clearProfile(),
      // The student id must not survive deletion (#1481): keeping it makes a
      // restored pre-deletion backup look like the current account and get
      // silently merged.
      'studentIdentity' => await ref.read(studentIdServiceProvider).reset(),
      // Last: this closes Hive and deletes its key, so every box-backed
      // step above must finish first (#1184).
      _ => await ref.read(dataBackupServiceProvider).clearStorageKey(),
    };
  }

  String _stepLabel(AppLocalizations l10n, String step) => switch (step) {
    'notifications' => l10n.purgeStepNotifications,
    'studyData' => l10n.purgeStepStudyData,
    'backupFiles' => l10n.purgeStepBackupFiles,
    'apiKeys' => l10n.purgeStepApiKeys,
    'settings' => l10n.purgeStepSettings,
    'profile' => l10n.purgeStepProfile,
    'studentIdentity' => l10n.purgeStepStudentIdentity,
    'storageKey' => l10n.purgeStepStorageKey,
    _ => step,
  };

  /// Identity steps and the storage key wait while an earlier step has
  /// failed: deleting the profile while study data could not be purged would
  /// orphan the data behind a deleted account (#1816), and the storage key
  /// closes Hive (#1184).
  bool _isBlocked(String step, List<String> remaining) {
    if (step == 'storageKey' || step == 'studentIdentity') {
      return remaining.isNotEmpty;
    }
    if (step == 'profile') {
      return remaining.any(
        (failed) => failed != 'profile' && failed != 'storageKey',
      );
    }
    return false;
  }

  Future<void> _purge() async {
    final l10n = AppLocalizations.of(context)!;
    // Captured before any await: looking these up through a deactivated
    // context would throw.
    final navigator = Navigator.of(context);

    setState(() => _purging = true);
    try {
      if (_pendingSteps.contains('settings')) {
        // The auto-backup file is an unencrypted copy of the profile and
        // study data, and the settings box cleared below holds the only
        // pointer to it: remove it first. Best-effort; a failure is logged
        // and must not abort the rest of the purge (#2209).
        final backupPurge =
            await ref.read(dataBackupServiceProvider).deleteAutoBackupFile();
        if (backupPurge.isFailure) {
          _logger.w(
            'Delete account purge could not remove the auto-backup file: '
            '${backupPurge.error}',
          );
        }
      }
      final remaining = <String>[];
      for (final step in _pendingSteps) {
        if (_isBlocked(step, remaining)) {
          remaining.add(step);
          continue;
        }
        final result = await _runStep(step);
        if (!mounted) return;
        if (result.isFailure) {
          _logger.w('Delete account purge failed at $step: ${result.error}');
          remaining.add(step);
        } else if (!_deletedSteps.contains(step)) {
          _deletedSteps.add(step);
        }
      }
      _pendingSteps = remaining;
      if (!mounted) return;
      if (remaining.isNotEmpty) {
        // Keep the dialog open so the user can retry or cancel.
        final left = remaining.map((s) => _stepLabel(l10n, s)).join(', ');
        setState(() {
          _report = _deletedSteps.isEmpty
              ? l10n.deleteAccountPurgeFailed(left)
              : l10n.deleteAccountPurgeIncomplete(
                  _deletedSteps.map((s) => _stepLabel(l10n, s)).join(', '),
                  left,
                );
        });
        return;
      }
      // Drop the cached id so every reader sees the freshly minted one.
      ref.invalidate(studentIdProvider);
      // Clear cached credentials and account-scoped providers after the purge
      // (also invalidates settingsProvider and resets the live LLM config,
      // #1375/#2639/#1837).
      resetAccountScopedState(
        ref,
        currentStudentId:
            ref.read(studentIdServiceProvider).getStudentId().data ?? '',
      );
      // The purge just closed Hive and deleted its data key, so no box-backed
      // screen can work anymore. Replace the whole stack (dialog included)
      // with the restart-required surface instead of returning to the
      // Dashboard (#3340).
      navigator.pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) => const RestartRequiredScreen(),
        ),
        (route) => false,
      );
    } finally {
      if (mounted) setState(() => _purging = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return PopScope(
      canPop: !_purging,
      child: AlertDialog(
        scrollable: true,
        title: Text(l10n.deleteAccount),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.deleteAccountConfirmation),
            if (_report != null) ...[
              const SizedBox(height: 12),
              Text(
                _report!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _purging ? null : () => Navigator.pop(context),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: _purging ? null : _purge,
            style: AppTheme.destructiveButtonStyle(context),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
  }
}
