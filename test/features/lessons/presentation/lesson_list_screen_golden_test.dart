// Golden (visual) tests for `LessonListScreen` using the `flutter_to_image`
// package — the first consumer of the package on a top-level screen
// (per `docs/vision_next_term.md` §1.1: at least one golden test per
// top-level screen: dashboard, planner, teaching, mentor, practice, lessons).
//
// These goldens catch pixel-level regressions (layout overflow, contrast,
// density, stale-l10n, desktop-width truncation) that the structural widget
// tests in `lesson_list_screen_test.dart` cannot.
//
// See: docs/development/visual-testing.md

import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdValueProvider;
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/lessons/providers/lesson_providers.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/lessons/presentation/lesson_list_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/visual_goldens.dart';

/// Hand-written fake in place of Hive-backed `LessonRepository`.
/// No Hive I/O — returns in-memory data per AGENTS.md.
class _FakeLessonRepository extends LessonRepository {
  final List<Lesson> _lessons;

  _FakeLessonRepository({List<Lesson>? lessons, this.result})
    : _lessons = lessons ?? [];
  final Future<Result<List<Lesson>>>? result;

  @override
  Future<Result<List<Lesson>>> getAll() =>
      result ?? Future.value(Result.success(_lessons));

  @override
  Future<Result<Lesson?>> get(String id) async =>
      Result.success(_lessons.where((l) => l.id == id).firstOrNull);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(Lesson lesson) async => Result.success(null);
}

/// Hand-written fake in place of Hive-backed `SessionRepository`.
/// No Hive I/O — returns in-memory data per AGENTS.md.
class _FakeSessionRepository extends SessionRepository {
  final List<Session> _sessions;

  _FakeSessionRepository({List<Session>? sessions})
    : _sessions = sessions ?? [];

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async {
    return Result.success(_sessions);
  }

  @override
  Future<Result<List<Session>>> getAll() async => Result.success(_sessions);

  @override
  Future<Result<void>> init() async => Result.success(null);
}

/// Test data: a small lesson list + session so the golden images are visually
/// meaningful (not empty states) and locale differences are clearly visible.
final _lessons = [
  Lesson(
    id: 'l1',
    subjectId: 's1',
    title: 'Introduction to Algebra',
    topicId: 't1',
    blocks: [
      LessonBlock(
        id: 'b1',
        subjectId: 's1',
        lessonId: 'l1',
        type: LessonBlockType.text,
        content: 'Content',
        order: 0,
      ),
    ],
    createdAt: DateTime.now(),
  ),
  Lesson(
    id: 'l2',
    subjectId: 's1',
    title: 'Linear Equations',
    topicId: 't1',
    blocks: [],
    createdAt: DateTime.now(),
  ),
];

final _sessions =
    <Session>[]; // No sessions → no status chips in ListTile subtitles

/// Builds `LessonListScreen` wrapped in `MaterialApp` + `ProviderScope` with
/// fakes, so the widget can read its Riverpod dependencies without Hive I/O.
///
/// `MaterialApp` is required because `LessonListScreen`'s `AppBar` contains a
/// `Tooltip` (inside `IconButton`) that needs an `Overlay` ancestor — which
/// `MaterialApp` provides via its internal `Navigator`.
///
/// Since `MaterialApp` creates its own Theme/MediaQuery/Directionality, we
/// loop manually instead of using `renderGoldenMatrixFull`/`renderGoldenTextScaleSweep`
/// (which would apply the same widget across multiple renders, and the
/// package's theme/locale/textScale would be overridden by MaterialApp's own).
///
/// Each call creates a fresh `MaterialApp` widget tree, so `OverlayEntry`
/// objects from previous renders don't conflict.
///
/// fixedStudentId per AGENTS.md — avoids StudentIdService singleton / Hive I/O.
Widget buildLessonGolden(
  Locale locale,
  ThemeMode theme,
  double textScale, {
  Future<Result<List<Lesson>>>? result,
}) {
  final themeData = theme == ThemeMode.dark
      ? AppTheme.darkTheme()
      : AppTheme.lightTheme();
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: themeData,
    darkTheme: themeData,
    themeMode: theme,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    // LessonListScreen already contains its own Scaffold, so no extra Scaffold
    // is needed here — nested scaffds would constrain the body.
    home: ProviderScope(
      overrides: [
        lessonRepositoryProvider.overrideWithValue(
          _FakeLessonRepository(lessons: _lessons, result: result),
        ),
        sessionRepositoryProvider.overrideWithValue(
          _FakeSessionRepository(sessions: _sessions),
        ),
        studentIdValueProvider.overrideWith((ref) => 'test-student'),
      ],
      child: LessonListScreen(
        args: const LessonListArgs(
          topicId: 't1',
          topicTitle: 'Algebra',
          subjectId: 's1',
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(loadScreenshotFonts);
  visualMatrix('lesson_list', buildLessonGolden);
}
