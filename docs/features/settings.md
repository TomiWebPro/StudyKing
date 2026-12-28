# Settings Feature

## Overview

The Settings feature provides comprehensive app configuration including API provider management, user profile, accessibility preferences, theme customization, data backup/restore, and LLM model selection. Settings are persisted in Hive with a dedicated settings box and profile box.

## Key Files

| Layer | Files |
|---|---|
| Services | `DataBackupService` |
| Repositories | `SettingsRepository` |
| Models | `SettingsBox`, `SettingsUpdate`, `UserProfile`, `ModelPrice`, `DynamicModel`, `AccessibilityPreferences`, `LLMSettingsModel`, `UsageRecord` |
| Providers | `dataBackupServiceProvider` |
| Screens | `SettingsScreen`, `ProfileScreen`, `ApiConfigScreen` |

## Core Services

### DataBackupService

Handles export and import of all app data:

- `collectAllBoxData({excludeSensitive})` — Collect records from all open Hive boxes (optionally stripping secrets)
- `exportAllData({boxData, filename, outputDir, compress, encryptionPassword})` — Export to `.skbak` (gzip + optional AES encryption) or `.json`
- `exportSingleBox({boxName, records})` — Export a single Hive box
- `restoreData(filePath, {encryptionPassword})` — Restore from backup file, decrypting if needed
- Encrypts with PBKDF2-HMAC-SHA256 (600,000 iterations) + AES-256-GCM when a password is provided; the `.skbak` SKB4 header records the KDF id and iteration count so they can evolve without breaking older files
- Legacy envelopes are decrypted on restore only: SKB3 (PBKDF2 + AES-256-GCM with fixed parameters) and the oldest `sha256`-derived AES-256-CBC format. The CBC path is a migration-only format (#1428): its payload must match the documented version 1/2 envelope (string `exportedAt`, `boxes` map of record lists) and the app logs that the backup should be re-exported. Removal plan: drop the CBC path once pre-SKB3 backups are no longer expected.

### SettingsRepository

Provides typed access to Hive-stored settings:

- `init()` — Open settings and profile boxes
- `saveApiKey({service, key})` / `getApiKey({service})` — API key management (delegates to the secure key store)
- `updateSettings(update)` / `getSettings()` — Apply a `SettingsUpdate` / read the `SettingsBox`
- `saveProfileData(profile)` / `getProfileData()` / `clearProfile()` — Profile storage

## Settings Categories

### AI Configuration (ApiConfigScreen)

- Provider selection (OpenRouter, Ollama, OpenAI, custom)
- Primary API key and base URL
- Backup LLM provider with separate API key, base URL, and model
- Test connection button with real-time validation
- Model selection from a list, or a custom model name

### Profile (ProfileScreen)

- User name, avatar icon, learning goal
- Language/locale selection (English, Spanish, Simplified Chinese, German)
- Notification preferences toggle

### Accessibility & Display

- Theme mode (light/dark/system)
- Font size adjustment
- High contrast mode
- Bold text
- Reduce motion (disables animations)
- Large touch targets

### Study Reminders

- Study reminders toggle
- Daily reminder time (hour/minute)
- Revision reminders
- Lesson notifications
- Overwork alerts
- Plan adjustment notifications

### Data Backup

- Export all data as `.skbak` (compressed, optionally encrypted) or `.json`
- Restore from backup file via file picker
- Web support limitations noted

## Key Models

| Model | Purpose |
|---|---|
| `SettingsBox` | Hive type adapter with fields for base URL, model, theme, font size, study stats, reminders, accessibility flags |
| `SettingsUpdate` | Partial update model with all mutable settings fields as nullable properties |
| `UserProfile` | Hive-stored profile with name, student ID, avatar, learning goal, preferred study time (stored but not editable in the UI), notification preference, language, accessibility prefs |
| `AccessibilityPreferences` | Bold text, high contrast, reduce motion, large touch targets |
| `DynamicModel` | LLM model info with provider, name, pricing data, metadata |
| `ModelPrice` | Per-model pricing with input/output/cache read costs and context window |
| `LLMSettingsModel` | In-memory model pricing and usage history (`ChangeNotifier`); API keys are deliberately not stored here |

## Data Flow

1. **App Start:** `SettingsRepository.init()` opens Hive boxes; `settingsProvider` (from core) reads all settings
2. **Reading:** Screens use `ref.watch(settingsProvider)` or `ref.read(settingsRepositoryProvider)` for reactive access
3. **Writing:** Changes flow through `SettingsUpdate` objects to `SettingsRepository.updateSettings()` (or `SettingsController.updateSettings`, which also persists the selected LLM provider) which writes to the Hive box
4. **Reactivity:** After a write the `settingsProvider` notifier reloads the box and replaces its state, causing dependent widgets to rebuild
5. **Secrets:** API keys are stored outside the settings box via `SecureApiKeyService` (from core, backed by `flutter_secure_storage`; per-provider and backup slots)
