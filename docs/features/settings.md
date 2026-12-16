# Settings Feature

## Overview

The Settings feature provides comprehensive app configuration including API provider management, user profile, accessibility preferences, theme customization, data backup/restore, and LLM model selection. Settings are persisted in Hive with a dedicated settings box and profile box.

## Key Files

| Layer | Files |
|---|---|
| Services | `DataBackupService` |
| Repositories | `SettingsRepository` |
| Models | `SettingsBox`, `SettingsUpdate`, `UserProfile`, `ModelPrice`, `DynamicModel`, `AccessibilityPreferences`, `SettingsAPIKey`, `UsageRecord` |
| Providers | `dataBackupServiceProvider` |
| Screens | `SettingsScreen`, `ProfileScreen`, `ApiConfigScreen` |

## Core Services

### DataBackupService

Handles export and import of all app data:

- `collectAllBoxData()` — Collect records from all open Hive boxes
- `exportAllData({boxData, filename, outputDir, compress, encryptionPassword})` — Export to `.skbak` (gzip + optional AES encryption) or `.json`
- `exportSingleBox({boxName, records})` — Export a single Hive box
- `restoreData(filePath, {encryptionPassword})` — Restore from backup file, decrypting if needed
- Encrypts with AES-256-GCM using a key derived via PBKDF2-HMAC-SHA256 (600,000 iterations, random salt) when a password is provided. Backups written by older app versions (SHA-256-derived key, AES-256-CBC) still decrypt on restore; that legacy format is decrypt-only.

### SettingsRepository

Provides typed access to Hive-stored settings:

- `init()` — Open settings and profile boxes (and migrate legacy API-key fields)
- `saveApiKey({service, key})` / `getApiKey({service})` — API key management
- `updateSettings(update)` / `getSettings()` — Read `SettingsBox` and apply a partial `SettingsUpdate`
- `saveProfileData(profile)` / `getProfileData()` — Profile persistence

## Settings Categories

### AI Configuration (ApiConfigScreen)

- Provider selection (OpenRouter, Ollama, OpenAI, custom)
- Primary API key and base URL
- Backup LLM provider with separate API key, base URL, and model
- Test connection button with real-time validation
- Model selection via a dropdown of fetched model IDs, plus a dialog for entering a custom model ID (no search or pricing display)

### Profile (ProfileScreen)

- User name, avatar icon, learning goal
- Language/locale selection (English, Spanish)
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
| `SettingsBox` | Hive type adapter with fields for API key, base URL, model, theme, font size, study stats, reminders, accessibility flags |
| `SettingsUpdate` | Partial update model with all mutable settings fields as nullable properties |
| `UserProfile` | Hive-stored profile with name, student ID, avatar, learning goal, language, accessibility prefs |
| `AccessibilityPreferences` | Bold text, high contrast, reduce motion, large touch targets |
| `DynamicModel` | LLM model info with provider, name, pricing data, metadata |
| `ModelPrice` | Per-model pricing with input/output/cache read costs and context window |
| `SettingsAPIKey` | Provider-scoped API key with optional encryption password |

## Data Flow

1. **App Start:** `SettingsRepository.init()` opens Hive boxes; `settingsProvider` (from core) reads all settings
2. **Reading:** Screens use `ref.watch(settingsProvider)` or `ref.read(settingsRepositoryProvider)` for reactive access
3. **Writing:** Changes flow through `SettingsUpdate` objects to `SettingsRepository.updateSettings()` which writes to the Hive box
4. **Reactivity:** The `settingsProvider` notifier invalidates on writes, causing dependent widgets to rebuild
5. **Encryption:** API keys can be stored encrypted via `SecureApiKeyProvider` (from core)
