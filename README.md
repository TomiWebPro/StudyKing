# StudyKing

StudyKing is a Flutter-based, AI-native learning platform designed to maximize
student learning efficiency and act as a complete long-term study companion.

It combines teaching, mentorship, planning, adaptive practice, content management,
and student progress intelligence into one cohesive system.

## Features

- **Teaching Mode** — conversational AI tutor with interactive lessons,
  follow-up questions, voice interaction, and immediate corrective feedback.
- **Mentor Mode** — an off-class companion for scheduling, long-term goal
  planning, roadmaps, motivation, accountability, and wellbeing support.
- **Adaptive Practice** — spaced repetition, mastery tracking, and practice
  sessions focused on weak areas.
- **Content Ingestion** — upload textbooks, PDFs, notes, question banks,
  syllabi, links, audio/video, and screenshots; content is processed,
  classified, and integrated into the knowledge system.
- **Planner** — long-term study plans ("Learn X in N days"), roadmaps,
  scheduling, and adherence tracking.
- **Question Bank** — organized, categorized questions linked to sources,
  topics, and syllabi, with generated variants.
- **Multi-Syllabus** — learn and track several syllabi simultaneously.
- **Model-Agnostic AI** — local and remote providers (OpenRouter, OpenAI,
  Ollama, and compatible endpoints) with token-usage tracking and an LLM
  task manager.
- **Localized** — internationalized strings and locale-aware formatting.

## Prerequisites

- **Flutter SDK:** ^3.11.5 (see `pubspec.yaml`)
- **Dart SDK:** ^3.11.5
- **Platform support:** Linux, macOS, Windows, Web, Android, iOS
  (OS notifications: Android, iOS and macOS; in-app reminders only on Linux;
  not available on Windows or Web)

## Getting Started

```bash
git clone <repository-url>
cd StudyKing

# Install dependencies
flutter pub get

# Generate localizations
flutter gen-l10n

# Generate the runner folder for each platform you target (see below)
flutter create --platforms=web --project-name studyking .

# Run the app
flutter run
# Or for a specific platform:
flutter run -d linux
flutter run -d chrome
```

### Platform folders

The runner folders (`android/`, `ios/`, `linux/`, `macos/`, `web/`,
`windows/`) are not tracked, so a fresh clone has to generate the ones it
targets before `flutter run` or `flutter build`:

```bash
flutter create --platforms=windows --project-name studyking .
```

Use `web`, `linux`, `macos`, `android` or `ios` in place of `windows`, or a
comma-separated list. `flutter create` also adds `test/widget_test.dart`, the
counter-app template test; delete it, as it does not compile against this app.

Each desktop or mobile target needs its own toolchain (`flutter doctor`
reports what is missing):

- **Windows:** Visual Studio with the "Desktop development with C++" workload,
  and Developer Mode turned on (plugins are linked with symlinks).
- **Linux:** the Flutter desktop packages plus `libsecret-1-dev`, which secure
  storage needs.
- **macOS and iOS:** Xcode and CocoaPods.
- **Android:** Android Studio with the Android SDK.

The generated Android, iOS and macOS projects do not declare the microphone,
camera or notification permissions that voice, capture and reminder features
need. Add them before using those features on these platforms. On iOS also add
`NSMotionUsageDescription` to `ios/Runner/Info.plist`: the experimental 1999
interface follows the way the phone is held. In a phone's browser it can do so
only when the page comes over HTTPS.

### Environment Configuration

Copy the environment template and fill in API keys:

```bash
cp .env.example .env
```

Keys are passed at build time, for example:

```bash
flutter run --dart-define=OPENROUTER_API_KEY=sk-...
flutter build apk --dart-define=APP_ENV=production
```

Supported variables: `OPENROUTER_API_KEY`, `GOOGLE_API_KEY`,
`APP_ENV`, `STUDYKING_ENCRYPTION_KEY`, and optional
model/base-URL overrides (see `.env.example` for the full list).

Audio/video transcription has no build-time key: when an OpenAI-compatible
provider is selected and configured in Settings → API configuration, the
Whisper ASR engine uses that provider's key and base URL; otherwise
transcription falls back to the text LLM.

## Testing

```bash
flutter analyze
flutter test
```

## Project Structure

```
lib/
  core/        # Shared services, providers, utils, models, widgets
  features/    # Feature modules (dashboard, mentor, teaching, planner, ...)
docs/          # Architecture, core, feature, and development guides
test/          # Unit and widget tests mirroring lib/ layout
```

## Documentation

- [Documentation index](docs/README.md) — architecture, features, development
- [AGENTS.md](AGENTS.md) — coding conventions, test placement, issue protocol
- [agent_must_read.md](agent_must_read.md) — product vision

## Acknowledgements

- **[@Zyyandrop](https://github.com/Zyyandrop)** — art direction and
  collaborative frontend work on the experimental **1999** and **2077**
  interfaces: room perspective and lighting, the material of the 1999 buttons,
  Simplified Chinese and German localization, and notes on rendering load across
  devices
  ([#4137](https://github.com/TomiWebPro/StudyKing/pull/4137),
  [#4179](https://github.com/TomiWebPro/StudyKing/pull/4179),
  [#4244](https://github.com/TomiWebPro/StudyKing/pull/4244),
  [#4245](https://github.com/TomiWebPro/StudyKing/pull/4245),
  [#4246](https://github.com/TomiWebPro/StudyKing/pull/4246)). Also bug-fix and
  Windows test sweeps
  ([#3293](https://github.com/TomiWebPro/StudyKing/pull/3293),
  [`f83cbae0d`](https://github.com/TomiWebPro/StudyKing/commit/f83cbae0d)).
  See also [Atelier Tavern](https://github.com/Zyyandrop/Atelier-Tavern), a
  local-first AI narrative runtime with its own 1999 and 2077 looks.

## License

See [LICENSE](LICENSE).
