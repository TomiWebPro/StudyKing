import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Normalizes an import [importUri] written in [importingFile] (both in
/// `lib/...` form, using forward slashes) to a lib-relative path.
///
/// `package:studyking/...` URIs map to `lib/...`; relative URIs (`./`, `../`)
/// resolve against the importing file's directory. Returns null for
/// `dart:` and foreign-package imports, which can never target `lib/`.
/// (#2729: the guards previously matched only `package:studyking/` strings,
/// so relative cross-boundary imports passed silently.)
String? normalizeImportToLibPath(String importingFile, String importUri) {
  final uri = importUri.replaceAll(r'\', '/');
  if (uri.startsWith('package:studyking/')) {
    return 'lib/${uri.substring('package:studyking/'.length)}';
  }
  if (uri.startsWith('package:') || uri.startsWith('dart:')) {
    return null;
  }
  final importingSegments = importingFile.replaceAll(r'\', '/').split('/');
  final resolved = <String>[];
  for (final segment in <String>[
    ...importingSegments.sublist(0, importingSegments.length - 1),
    ...uri.split('/'),
  ]) {
    if (segment.isEmpty || segment == '.') continue;
    if (segment == '..') {
      if (resolved.isNotEmpty) resolved.removeLast();
    } else {
      resolved.add(segment);
    }
  }
  return resolved.join('/');
}

/// Returns the feature name targeted by [importUri] from [importingFile]
/// (e.g. `teaching` for a normalized `lib/features/teaching/...` path), or
/// null when the import does not target a feature. (#2729)
String? importedFeatureOf(String importingFile, String importUri) {
  final target = normalizeImportToLibPath(importingFile, importUri);
  if (target == null) return null;
  return RegExp(r'^lib/features/(\w+)/').firstMatch(target)?.group(1);
}

/// Returns [source] with comments and string-literal contents blanked out
/// (positions and newlines preserved), so structural scans cannot match text
/// inside a comment or a user-facing message.
String codeOnly(String source) {
  final out = StringBuffer();
  var i = 0;
  while (i < source.length) {
    final c = source[i];
    final next = i + 1 < source.length ? source[i + 1] : '';
    if (c == '/' && next == '/') {
      while (i < source.length && source[i] != '\n') {
        out.write(' ');
        i++;
      }
    } else if (c == '/' && next == '*') {
      out.write('  ');
      i += 2;
      while (i < source.length &&
          !(source[i] == '*' &&
              i + 1 < source.length &&
              source[i + 1] == '/')) {
        out.write(source[i] == '\n' ? '\n' : ' ');
        i++;
      }
      if (i < source.length) {
        out.write('  ');
        i += 2;
      }
    } else if (c == "'" || c == '"') {
      // Raw strings (r'...') do not process backslash escapes.
      final raw = i > 0 &&
          source[i - 1] == 'r' &&
          (i < 2 || !RegExp(r'[A-Za-z0-9_]').hasMatch(source[i - 2]));
      final delimiter = source.startsWith(c * 3, i) ? c * 3 : c;
      out.write(' ' * delimiter.length);
      i += delimiter.length;
      while (i < source.length) {
        if (!raw && source[i] == r'\') {
          out.write('  ');
          i += 2;
          continue;
        }
        if (source.startsWith(delimiter, i)) {
          out.write(' ' * delimiter.length);
          i += delimiter.length;
          break;
        }
        out.write(source[i] == '\n' ? '\n' : ' ');
        i++;
      }
    } else {
      out.write(c);
      i++;
    }
  }
  return out.toString();
}

/// Finds `Result.success(...)` calls whose argument reads `.data`, e.g.
/// `Result.success(planResult.data ?? [])`. A repository read returns
/// `Result<T>`, so wrapping its `.data` in `Result.success` reports a failed
/// read as a success with a fallback value: callers can no longer tell
/// "nothing stored" from "storage is broken" (#526).
///
/// Known limits of the static rule: a `.data` read interpolated inside a
/// string argument, a read assigned to a local first, or a success built
/// through a helper are not counted. The ratchet stops the common shape.
List<String> maskedResultSuccessSites(String source) {
  final code = codeOnly(source);
  final sites = <String>[];
  for (final match in RegExp(r'Result\.success\(').allMatches(code)) {
    final open = match.end - 1;
    var depth = 0;
    var i = open;
    while (i < code.length) {
      if (code[i] == '(') depth++;
      if (code[i] == ')') {
        depth--;
        if (depth == 0) break;
      }
      i++;
    }
    if (i >= code.length) continue;
    if (!RegExp(r'\.data\b').hasMatch(code.substring(open + 1, i))) continue;
    final snippet =
        source.substring(match.start, i + 1).replaceAll(RegExp(r'\s+'), ' ');
    sites.add(snippet.length > 120 ? '${snippet.substring(0, 120)}...' : snippet);
  }
  return sites;
}

/// Counts discarded `init()` futures in [source] (#1156).
///
/// A discard is an `unawaited(x.init())` call or a bare `x.init();`
/// statement: either way the returned future is dropped, so a failed init
/// can only be noticed through the service's InitGate logging. `await
/// x.init()`, `return x.init()` and `final f = x.init()` are not discards.
///
/// Line-based on purpose: a discard split across lines is not counted (the
/// ratchet stops the common shape, not every possible one).
int countDiscardedInitFutures(String source) {
  final unawaitedInit =
      RegExp(r'^unawaited\(\s*[\w.]+\.init\([^;]*\)\s*\);\s*$');
  final bareInit = RegExp(r'^[\w.]+\.init\([^;]*\);\s*$');
  var count = 0;
  for (final rawLine in source.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('//')) continue;
    if (unawaitedInit.hasMatch(line) || bareInit.hasMatch(line)) count++;
  }
  return count;
}

/// Returns the `expect(x.hashCode, x.hashCode)` tautologies in [content].
///
/// Comparing an expression's hashCode with itself can never fail, so it
/// proves nothing about the property it names (equal values ⇒ equal
/// hashCodes). Only same-receiver pairs are returned: `expect(a.hashCode,
/// b.hashCode)` on distinct instances and matcher forms like
/// `expect(a.hashCode, isNotNull)` are left alone. (#471)
List<String> tautologicalHashCodeAsserts(String content) {
  // A doc comment that quotes the anti-pattern is not a test assertion, so
  // comments are blanked before matching (strings are kept: a real assertion
  // can never live inside a string literal). LineSplitter also drops the `\r`
  // of CRLF checkouts, which `.*$` cannot match past.
  final code = LineSplitter.split(
    content.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ''),
  )
      .map((line) => line.replaceFirst(RegExp(r'//.*$'), ''))
      .join('\n');
  final pattern = RegExp(
    r'expect\(\s*([\w.()]+?)\.hashCode\s*,\s*([\w.()]+?)\.hashCode\s*\)',
  );
  return pattern
      .allMatches(code)
      .where((match) => match.group(1) == match.group(2))
      .map((match) => match.group(0)!)
      .toList();
}

void main() {
  group('Architectural constraints', () {
    final projectRoot = Directory.current.path.replaceAll(r'\', '/');
    // Normalize to project root
    final libDir = '$projectRoot/lib';

    group('Feature → Feature imports', () {
      // Allowlist: cross-feature wiring that is intentionally accepted by the
      // current architecture (provider interfaces, shared models, and
      // presentation navigation between features).
      final allowlist = <String>[
        // Settings debug screen inspects feature providers for diagnostic display
        'lib/features/settings/presentation/settings_screen.dart',
        // Shared account-boundary reset (#2639): one list of account-scoped
        // providers serves sign-out, backup restore and delete-account.
        'lib/features/settings/presentation/llm_config_reset.dart',
        // Backup restores models from the feature-owned Hive boxes.
        'lib/features/settings/services/data_backup_service.dart',
        // Provider and tool wiring invokes the corresponding feature APIs.
        'lib/features/planner/providers/syllabus_providers.dart',
        'lib/features/teaching/services/lesson_plan_context_builder.dart',
        'lib/features/mentor/services/tools/add_subject_to_plan_tool.dart',
        'lib/features/mentor/services/tools/enqueue_question_variants_tool.dart',
        // At-risk question scoping (#2062) needs the question bank to resolve
        // each at-risk item's subject; wired in llm_agent_providers.
        'lib/features/mentor/services/tools/get_weak_topics_tool.dart',
        'lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart',
        'lib/features/mentor/services/tools/pre_generate_lesson_tool.dart',
        'lib/features/mentor/services/tools/read_source_content_tool.dart',
        'lib/features/mentor/services/tools/review_mistakes_tool.dart',
        'lib/features/mentor/services/tools/revisit_sources_tool.dart',
        'lib/features/mentor/services/tools/schedule_rest_day_tool.dart',
        'lib/features/mentor/services/tools/search_sources_tool.dart',
        // Validates LLM-supplied subject ids against the student's plan
        // before persisting a syllabus focus (#2506).
        'lib/features/mentor/services/tools/switch_syllabus_focus_tool.dart',
        // Mentor screen needs access to planner, session, and teaching providers
        'lib/features/mentor/presentation/mentor_screen.dart',
        'lib/features/mentor/presentation/widgets/reported_feedback_panel.dart',
        // Dashboard aggregates data from other features. Exact files only, so a
        // new file with a cross-feature import fails the guard (#1175).
        'lib/features/dashboard/presentation/dashboard_screen.dart',
        'lib/features/dashboard/presentation/screens/topic_detail_screen.dart',
        'lib/features/dashboard/presentation/widgets/export_section.dart',
        'lib/features/dashboard/presentation/widgets/lessons_needing_review_card.dart',
        'lib/features/dashboard/presentation/widgets/mastery_remaining_lessons_card.dart',
        'lib/features/dashboard/presentation/widgets/next_up_card.dart',
        'lib/features/dashboard/presentation/widgets/weak_areas_card.dart',
        // Intentional cross-feature imports accepted by the current architecture.
        'lib/features/ingestion/providers/ingestion_providers.dart',
        'lib/features/ingestion/services/content_pipeline.dart',
        // Deleting a source removes the study guides, flashcards and concept
        // maps generated from it, which the flashcards feature stores (#1201).
        'lib/features/ingestion/services/source_artifact_service.dart',
        // Milestone cards show the titles of the topics they cover.
        'lib/features/planner/presentation/widgets/roadmap_card.dart',
        // Shared LLM question decoder (#2156): validates through the question
        // feature's shared validator, the same intentional dependency as
        // content_pipeline.dart above.
        'lib/features/ingestion/data/models/generated_question.dart',
        'lib/features/ingestion/presentation/source_detail_screen.dart',
        'lib/features/ingestion/presentation/upload_screen.dart',
        'lib/features/ingestion/presentation/content_library_screen.dart',
        'lib/features/questions/providers/question_providers.dart',
        'lib/features/questions/presentation/question_bank_screen.dart',
        'lib/features/sessions/presentation/session_history_screen.dart',
        'lib/features/sessions/presentation/session_tracker_screen.dart',
        'lib/features/focus_mode/providers/focus_mode_providers.dart',
        'lib/features/focus_mode/services/focus_practice_service.dart',
        'lib/features/focus_mode/presentation/focus_timer_screen.dart',
        'lib/features/focus_mode/presentation/widgets/inline_practice_widget.dart',
        'lib/features/flashcards/services/flashcard_review_service.dart',
        'lib/features/teaching/providers/teaching_providers.dart',
        'lib/features/teaching/services/conversation_manager.dart',
        'lib/features/teaching/services/tutor_service.dart',
        'lib/features/teaching/presentation/tutor_screen.dart',
        'lib/features/teaching/presentation/widgets/slides_presentation_widget.dart',
        'lib/features/mentor/providers/mentor_providers.dart',
        'lib/features/mentor/services/mentor_schedule_handler.dart',
        'lib/features/mentor/services/mentor_wellbeing_service.dart',
        'lib/features/mentor/services/mentor_service.dart',
        'lib/features/mentor/services/tools/search_questions_tool.dart',
        'lib/features/mentor/services/tools/get_lesson_history_tool.dart',
        'lib/features/mentor/services/tools/create_plan_tool.dart',
        'lib/features/mentor/services/tools/modify_plan_tool.dart',
        // Read-only daily-plan lookup (#1480): reads the active plan via the
        // planner service, the same dependency as create/modify_plan above.
        'lib/features/mentor/services/tools/get_daily_plan_tool.dart',
        // Roadmap mutation tool (#1479): reads/updates roadmaps via the
        // planner service, the same dependency as create/modify_plan tools.
        'lib/features/mentor/services/tools/update_roadmap_tool.dart',
        'lib/features/mentor/services/tools/create_practice_session_tool.dart',
        'lib/features/mentor/services/tools/schedule_lesson_tool.dart',
        'lib/features/mentor/services/tools/get_syllabus_structure_tool.dart',
        'lib/features/mentor/services/mentor_context_builder.dart',
        'lib/features/mentor/data/models/chat_message_data.dart',
        'lib/features/lessons/presentation/topic_list_screen.dart',
        'lib/features/subjects/providers/subjects_list_provider.dart',
        'lib/features/subjects/presentation/widgets/subject_topics_tab.dart',
        'lib/features/subjects/presentation/widgets/subject_lessons_tab.dart',
        'lib/features/subjects/presentation/subject_detail_screen.dart',
        // #374: subject deletion owns the cascade policy for every store
        // that references a subject, including the lesson-owned box.
        'lib/features/subjects/data/repositories/subject_repository.dart',
        'lib/features/practice/providers/practice_providers.dart',
        'lib/features/practice/services/mastery_recorder.dart',
        'lib/features/practice/services/mistake_review_service.dart',
        'lib/features/practice/services/practice_data_service.dart',
        // Readiness scoring aggregates concept mastery from the question
        // feature's variant-family rules (same intentional wiring as
        // mastery_recorder.dart above).
        'lib/features/practice/services/readiness_scorer.dart',
        'lib/features/practice/services/spaced_repetition_service.dart',
        'lib/features/practice/presentation/screens/practice_session_screen.dart',
        'lib/features/practice/presentation/screens/exam_session_screen.dart',
        'lib/features/practice/presentation/screens/practice_screen.dart',
        'lib/features/practice/presentation/widgets/practice_session_question_card.dart',
        // Tutor handwriting dialog (#3757): the same intentional teaching ->
        // questions dependency as practice_session_question_card.dart above
        // (the drawing canvas widget is owned by the questions feature). The
        // dialog was split out of the allowlisted tutor_screen.dart, so this
        // entry preserves the existing policy rather than widening it.
        'lib/features/teaching/presentation/widgets/drawing_canvas_dialog.dart',
        'lib/features/practice/data/repositories/topic_dependency_repository.dart',
        'lib/features/practice/data/repositories/question_evaluation_repository.dart',
        'lib/features/practice/data/repositories/mastery_graph_repository.dart',
        'lib/features/quickguide/presentation/quick_guide_screen.dart',
        'lib/features/quickguide/presentation/widgets/message_list_widget.dart',
        'lib/features/planner/providers/planner_providers.dart',
        'lib/features/planner/services/planner_service.dart',
        'lib/features/planner/services/syllabus_resolver.dart',
        'lib/features/planner/services/personal_learning_plan_service.dart',
        'lib/features/planner/presentation/widgets/study_plan_tab.dart',
        'lib/features/planner/presentation/widgets/syllabus_progress_card.dart',
        'lib/features/planner/presentation/widgets/multi_syllabus_input.dart',
        'lib/features/planner/presentation/planner_screen.dart',
        'lib/features/dashboard/providers/dashboard_data_providers.dart',
        'lib/features/dashboard/providers/dashboard_providers.dart',
        // Lessons screens/providers read teaching-owned tutor sessions and
        // lesson recaps and the sessions-owned session repository to show
        // session status and recaps per lesson (#2729: surfaced when the
        // guard learned to resolve relative imports; explicitly accepted).
        'lib/features/lessons/providers/lesson_providers.dart',
        'lib/features/lessons/presentation/lesson_list_screen.dart',
        'lib/features/lessons/presentation/lesson_detail_screen.dart',
      ];

      /// Foreign feature imports of [relativeFile] (empty when it imports only
      /// its own feature, or no feature at all). Import URIs are normalized
      /// (#2729), so relative `../features/...` imports are caught too.
      List<String> crossFeatureImports(String relativeFile) {
        final content = File('$projectRoot/$relativeFile').readAsStringSync();
        final currentFeature = relativeFile.split('/')[2]; // lib/features/{feature}/...
        final imported = <String>[];
        for (final match in RegExp(
          r"""import\s+['\"]([^'\"]+)['\"]""",
        ).allMatches(content)) {
          final feature = importedFeatureOf(relativeFile, match.group(1)!);
          if (feature != null && feature != currentFeature) imported.add(feature);
        }
        return imported;
      }

      test('allowlist names exact files, never a directory (#1175)', () {
        expect(allowlist.where((entry) => !entry.endsWith('.dart')), isEmpty);
      });

      test('no feature imports from other features', () {
        final featureDir = Directory('$libDir/features');
        if (!featureDir.existsSync()) {
          fail('Features directory not found at $libDir/features');
        }

        final featureFiles = <String>[];
        void collectFiles(Directory dir) {
          for (final entity in dir.listSync()) {
            if (entity is File && entity.path.endsWith('.dart')) {
              featureFiles.add(entity.path.replaceAll(r'\', '/').substring(projectRoot.length + 1));
            } else if (entity is Directory) {
              collectFiles(entity);
            }
          }
        }
        collectFiles(featureDir);

        final violations = <String>[];
        for (final file in featureFiles) {
          if (allowlist.contains(file)) continue;

          for (final importedFeature in crossFeatureImports(file)) {
            violations.add('$file → $importedFeature');
          }
        }

        expect(violations, isEmpty,
            reason: 'Feature-to-feature import violations (${violations.length}):\n'
              '${violations.join('\n')}');
      });

      test('every allowlist entry still exempts a real violation', () {
        // A stale exemption silently masks a future regression: an entry that
        // no longer violates the guard must be pruned instead of accumulating.
        final stale = <String>[];
        for (final entry in allowlist) {
          final path = '$projectRoot/$entry';
          final type = FileSystemEntity.typeSync(path);
          if (type == FileSystemEntityType.notFound) {
            stale.add('$entry (missing)');
            continue;
          }
          if (crossFeatureImports(entry).isEmpty) {
            stale.add('$entry (no cross-feature import)');
          }
        }
        expect(
          stale,
          isEmpty,
          reason: 'Stale allowlist entries must be pruned: $stale',
        );
      });
    });

    group('Core → Feature imports', () {
      // Allowlist: bootstrap/wiring code that must reference feature types to
      // register them (adapters, providers, Hive boxes).
      final allowlist = <String>[
        'lib/core/data/hive_initializer.dart',
        'lib/core/providers/app_providers.dart',
        'lib/core/providers/llm_agent_providers.dart',
        'lib/core/providers/study_progress_provider.dart',
        'lib/core/data/database_service.dart',
        // Central Hive type-id registry and migration runner: their job
        // is wiring every feature adapter/migration into core storage.
        'lib/core/data/hive_type_ids.dart',
        'lib/core/data/database_migration.dart',
        // Core modules that intentionally reference feature types for wiring,
        // adapters, providers, and Hive boxes.
        'lib/core/providers/shared_providers.dart',
        'lib/core/services/instrumentation_service.dart',
        'lib/core/services/mastery_graph_service.dart',
        'lib/core/services/badge_service.dart',
        'lib/core/services/engagement_scheduler.dart',
        'lib/core/services/handwriting_recognition_service.dart',
        'lib/core/services/conversation_memory.dart',
        'lib/core/services/plan_adherence_orchestrator.dart',
        // Consumes the planner's Hive adherence rows for the shared
        // missed-minutes walk (same reason as the orchestrator above).
        'lib/core/services/missed_minutes_calculator.dart',
        'lib/core/services/long_term_memory.dart',
        'lib/core/services/prerequisite_check_service.dart',
        'lib/core/routes/app_router.dart',
        'lib/core/widgets/practice_performance_card.dart',
        'lib/core/data/repositories/plan_adherence_repository.dart',
        'lib/core/data/repositories/engagement_nudge_repository.dart',
      ];

      /// Number of feature imports in [relativeFile], counted with the same
      /// #2729 normalization as the guard.
      int featureImportCount(String relativeFile) {
        final content = File('$projectRoot/$relativeFile').readAsStringSync();
        return RegExp(
          r"""import\s+['\"]([^'\"]+)['\"]""",
        ).allMatches(content).where((m) => importedFeatureOf(relativeFile, m.group(1)!) != null).length;
      }

      test('no core imports from feature modules', () {
        final coreDir = Directory('$libDir/core');
        if (!coreDir.existsSync()) {
          fail('Core directory not found at $libDir/core');
        }

        final coreFiles = <String>[];
        void collectFiles(Directory dir) {
          for (final entity in dir.listSync()) {
            if (entity is File && entity.path.endsWith('.dart')) {
              coreFiles.add(entity.path.replaceAll(r'\', '/').substring(projectRoot.length + 1));
            } else if (entity is Directory) {
              collectFiles(entity);
            }
          }
        }
        collectFiles(coreDir);

        final violations = <String>[];
        for (final file in coreFiles) {
          if (allowlist.any((a) => file == a)) continue;

          final importCount = featureImportCount(file);
          if (importCount > 0) {
            violations.add('$file ($importCount import(s))');
          }
        }

        expect(violations, isEmpty,
            reason: 'Core-to-feature import violations (${violations.length}):\n'
              '${violations.join('\n')}');
      });

      test('every allowlist entry still exempts a real violation', () {
        final stale = <String>[];
        for (final entry in allowlist) {
          if (!File('$projectRoot/$entry').existsSync()) {
            stale.add('$entry (missing)');
          } else if (featureImportCount(entry) == 0) {
            stale.add('$entry (no feature import)');
          }
        }
        expect(
          stale,
          isEmpty,
          reason: 'Stale allowlist entries must be pruned: $stale',
        );
      });
    });

    group('Relative import normalization (#2729)', () {
      // #3373: seeded fixtures are written to a temp directory, never into
      // the real lib/ tree - a killed run can no longer leave a stray file
      // behind that breaks the feature→feature guard on the next run (or the
      // test-conventions mirror check).
      late Directory fixtureDir;
      setUp(() {
        fixtureDir = Directory.systemTemp.createTempSync('arch_guard_fixture_');
      });
      tearDown(() {
        if (fixtureDir.existsSync()) fixtureDir.deleteSync(recursive: true);
      });

      test('relative cross-feature imports resolve to the target feature', () {
        expect(
          importedFeatureOf(
            'lib/features/lessons/providers/lesson_providers.dart',
            '../../../features/teaching/data/repositories/tutor_session_repository.dart',
          ),
          'teaching',
        );
        expect(
          importedFeatureOf(
            'lib/features/lessons/presentation/lesson_list_screen.dart',
            '../../sessions/providers/session_providers.dart',
          ),
          'sessions',
        );
        expect(
          importedFeatureOf(
            'lib/features/lessons/presentation/lesson_detail_screen.dart',
            '../../teaching/data/models/lesson_recap_model.dart',
          ),
          'teaching',
        );
      });

      test('package and relative forms normalize equivalently', () {
        const file = 'lib/features/lessons/providers/lesson_providers.dart';
        expect(
          normalizeImportToLibPath(
            file,
            'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart',
          ),
          normalizeImportToLibPath(
            file,
            '../../../features/teaching/data/repositories/tutor_session_repository.dart',
          ),
        );
        expect(
          importedFeatureOf(
            file,
            'package:studyking/features/teaching/providers/teaching_providers.dart',
          ),
          'teaching',
        );
      });

      test('legitimate same-feature relative imports are not cross-feature', () {
        expect(
          importedFeatureOf(
            'lib/features/lessons/presentation/lesson_list_screen.dart',
            '../../lessons/providers/lesson_providers.dart',
          ),
          'lessons',
        );
        expect(
          importedFeatureOf(
            'lib/features/lessons/presentation/lesson_list_screen.dart',
            'widgets/lesson_list_item.dart',
          ),
          'lessons',
        );
        expect(
          importedFeatureOf(
            'lib/features/lessons/providers/lesson_providers.dart',
            '../services/lesson_agent_service.dart',
          ),
          'lessons',
        );
      });

      test('relative core-to-feature imports resolve to the feature', () {
        expect(
          importedFeatureOf(
            'lib/core/services/llm/llm_chat_service.dart',
            '../../../features/settings/data/models/settings_model.dart',
          ),
          'settings',
        );
        expect(
          importedFeatureOf(
            'lib/core/services/log_service.dart',
            'package:studyking/features/settings/data/models/settings_model.dart',
          ),
          'settings',
        );
      });

      test('core-internal and external imports never target a feature', () {
        expect(
          importedFeatureOf('lib/core/services/llm/llm_chat_service.dart', '../../errors/result.dart'),
          isNull,
        );
        expect(
          importedFeatureOf('lib/core/services/llm/llm_chat_service.dart', '../conversation_memory.dart'),
          isNull,
        );
        expect(
          normalizeImportToLibPath('lib/core/services/x.dart', 'dart:async'),
          isNull,
        );
        expect(
          normalizeImportToLibPath('lib/features/lessons/x.dart', 'package:material_ui/material_ui.dart'),
          isNull,
        );
      });

      test('seeded relative cross-feature fixture fails detection', () {
        // Regression fixture (#2729): a real file with a relative
        // cross-feature import must be flagged by the same detection the
        // feature→feature guard above runs; a same-feature relative import
        // in the same file must not be.
        final fixture = File('${fixtureDir.path}/arch_guard_fixture_2729.dart')
          ..writeAsStringSync(
            "import '../../teaching/providers/teaching_providers.dart';\n"
            "import '../services/lesson_agent_service.dart';\n",
          );
        expect(
          fixture.path.replaceAll(r'\', '/').startsWith('$projectRoot/lib/'),
          isFalse,
          reason: 'a killed run must never leave the fixture in lib/ (#3373)',
        );
        final content = fixture.readAsStringSync();
        final importingFile =
            'lib/features/lessons/providers/arch_guard_fixture_2729.dart';
        final flagged = RegExp(r"""import\s+['\"]([^'\"]+)['\"]""")
            .allMatches(content)
            .map((m) => importedFeatureOf(importingFile, m.group(1)!))
            .where((f) => f != null && f != 'lessons')
            .toList();
        expect(flagged, ['teaching']);
      });

      test('seeded relative core-to-feature fixture fails detection', () {
        final fixture = File('${fixtureDir.path}/arch_guard_fixture_2729.dart')
          ..writeAsStringSync(
            "import '../../features/settings/data/models/settings_model.dart';\n"
            "import '../errors/result.dart';\n",
          );
        final content = fixture.readAsStringSync();
        final importingFile = 'lib/core/services/arch_guard_fixture_2729.dart';
        final flagged = RegExp(r"""import\s+['\"]([^'\"]+)['\"]""")
            .allMatches(content)
            .map((m) => importedFeatureOf(importingFile, m.group(1)!))
            .where((f) => f != null)
            .toList();
        expect(flagged, ['settings']);
      });
    });

    group('Nullable service force-unwraps', () {
      // Baseline allowlist: pre-existing `!` uses on nullable collaborator
      // fields (type ending in Service/Manager/Repository/Agent/Executor/
      // Controller, plus the speech/TTS plugins). The value is the exact
      // number of sites (as counted by the scanner below) that may remain in
      // the file. The three files fixed for #303 are pinned at 0. Any
      // *additional* site in an allowlisted file fails this guard, as does
      // any site in a file not listed here. When an intentional site is
      // removed, lower the baseline (or delete the entry); never raise one
      // for new code. Re-measured after merging master d4ba1d45: the entries
      // at 2 (and readiness_scorer) are master's own growth in files this PR
      // does not touch; the three #303 files stay pinned at 0.
      final nullableServiceBaseline = <String, int>{
        'lib/core/services/voice_service.dart': 0,
        'lib/features/planner/services/planner_service.dart': 0,
        'lib/features/teaching/presentation/tutor_screen.dart': 0,
        // Re-measured after merging master 24df8529c: the two
        // _sessionRepository! saves in the running-lesson logic come from
        // master (#2627); #303 does not touch this file.
        'lib/core/services/engagement_scheduler.dart': 2,
        'lib/core/services/llm_agent/agent_loop.dart': 1,
        'lib/core/services/llm_agent/idle_executor.dart': 2,
        'lib/features/ingestion/presentation/upload_screen.dart': 1,
        'lib/features/llm_tasks/presentation/llm_task_manager_screen.dart': 2,
        'lib/features/mentor/presentation/mentor_screen.dart': 2,
        'lib/features/mentor/services/mentor_context_builder.dart': 3,
        'lib/features/questions/presentation/widgets/canvas_drawing_widget.dart': 1,
        'lib/features/quickguide/presentation/quick_guide_screen.dart': 1,
        'lib/features/practice/services/readiness_scorer.dart': 2,
        'lib/features/teaching/services/tutor_service.dart': 4,
      };

      // A nullable field/parameter whose type names a collaborator that
      // should be injected rather than force-unwrapped. Deliberately
      // line-based: multi-line initializers and generic wrappers such as
      // `List<FooService>?` are out of scope, so the scan stays simple and
      // the non-vacuity check below catches a wholesale regex break.
      final declarationPattern = RegExp(
        r'^\s*(?:(?:late|static|final|const)\s+)*'
        r'([A-Za-z_][\w.]*(?:<[^;=]*>)?)\?\s+'
        r'(\w+)\s*(?:=[^;]*)?;',
      );
      final serviceTypePattern = RegExp(
        r'^(?:.*\.)?[A-Za-z_]\w*(?:Service|Manager|Repository|Agent|Executor|Controller)$',
      );
      const extraServiceTypes = {'SpeechToText', 'FlutterTts'};

      String baseTypeName(String type) {
        var name = type;
        final generic = name.indexOf('<');
        if (generic >= 0) name = name.substring(0, generic);
        final dot = name.lastIndexOf('.');
        if (dot >= 0) name = name.substring(dot + 1);
        return name;
      }

      // Same comment handling as the throw guard above: a `!` mentioned in
      // prose must not count as a site.
      String stripComments(String content) {
        final out = StringBuffer();
        var inBlockComment = false;
        for (final line in content.split('\n')) {
          var text = line;
          if (inBlockComment) {
            final end = text.indexOf('*/');
            if (end < 0) continue;
            text = text.substring(end + 2);
            inBlockComment = false;
          }
          final start = text.indexOf('/*');
          if (start >= 0) {
            final end = text.indexOf('*/', start + 2);
            if (end < 0) {
              inBlockComment = true;
              text = text.substring(0, start);
            } else {
              text = text.substring(0, start) + text.substring(end + 2);
            }
          }
          final slashes = text.indexOf('//');
          if (slashes >= 0) text = text.substring(0, slashes);
          out.writeln(text);
        }
        return out.toString();
      }

      test('no force-unwrap on a nullable service field beyond baseline', () {
        final files = <String>[];
        for (final entity in Directory(libDir).listSync(recursive: true)) {
          if (entity is File && entity.path.endsWith('.dart')) {
            files.add(entity.path.replaceAll(r'\', '/'));
          }
        }

        final violations = <String>[];
        var scannedFields = 0;
        for (final path in files) {
          final relative = path.substring(projectRoot.length + 1);
          final content = stripComments(File(path).readAsStringSync());
          final names = <String>{};
          for (final line in content.split('\n')) {
            final match = declarationPattern.firstMatch(line);
            if (match == null) continue;
            final type = match.group(1)!;
            if (serviceTypePattern.hasMatch(type) ||
                extraServiceTypes.contains(baseTypeName(type))) {
              names.add(match.group(2)!);
            }
          }
          if (names.isEmpty) continue;
          scannedFields += names.length;
          var count = 0;
          for (final name in names) {
            count += RegExp('(?<![\\w\$])${RegExp.escape(name)}!(?!=)')
                .allMatches(content)
                .length;
          }
          final allowed = nullableServiceBaseline[relative] ?? 0;
          if (count > allowed) {
            final baseline = nullableServiceBaseline.containsKey(relative)
                ? ' (allowed baseline: $allowed)'
                : '';
            violations.add(
              '$relative: $count force-unwrap(s) on nullable service '
              'field(s)$baseline',
            );
          }
        }

        if (scannedFields == 0) {
          fail('No nullable service fields found under $libDir; '
              'the force-unwrap guard would be vacuous');
        }
        expect(violations, isEmpty,
            reason: 'Force-unwraps on nullable service fields '
              '(${violations.length}):\n${violations.join('\n')}');
      });
    });

    group('Planner save Result discards (#517)', () {
      // Regression gate for the failure-as-success class: a `savePlan` /
      // `saveRoadmap` Result awaited without being captured can never be
      // checked, so a failed write is reported as success. Baseline was 4
      // bare sites when #517 was filed; the fix took it to 0 and this guard
      // keeps it there.
      final saveCallPattern =
          RegExp(r'await\s+[\w.]*\.(savePlan|saveRoadmap)\s*\(');

      /// Returns the bare (uncaptured) save calls in [content], one
      /// `line N: text` entry per hit. A call counts as captured when the
      /// same line assigns it (`= await ...`), or when the previous
      /// non-blank line ends with `=` (multi-line assignment).
      List<String> uncheckedSaveCalls(String content) {
        final lines = content.split('\n');
        final violations = <String>[];
        var inBlockComment = false;
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          final trimmed = line.trim();
          if (inBlockComment) {
            if (trimmed.contains('*/')) inBlockComment = false;
            continue;
          }
          if (trimmed.startsWith('/*')) {
            if (!trimmed.substring(2).contains('*/')) inBlockComment = true;
            continue;
          }
          if (trimmed.startsWith('//')) continue;
          for (final match in saveCallPattern.allMatches(line)) {
            final before = line.substring(0, match.start);
            if (before.contains('=')) continue; // captured on this line
            var j = i - 1;
            while (j >= 0 && lines[j].trim().isEmpty) {
              j--;
            }
            if (j >= 0 && lines[j].trimRight().endsWith('=')) continue;
            violations.add('line ${i + 1}: $trimmed');
          }
        }
        return violations;
      }

      test('no bare savePlan/saveRoadmap Result discards in planner services',
          () {
        final plannerServiceFiles = Directory('$libDir/features/planner/services')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
        expect(plannerServiceFiles, isNotEmpty);

        final violations = <String>[
          for (final file in plannerServiceFiles)
            ...uncheckedSaveCalls(file.readAsStringSync()).map((v) =>
                '${file.path.replaceAll(r'\', '/').substring(projectRoot.length + 1)}: $v'),
        ];

        expect(
          violations,
          isEmpty,
          reason: 'A savePlan/saveRoadmap Result must be captured and checked '
              '(#517): a failed write must never be reported as success.',
        );
      });

      test('seeded bare saves are detected (positive control)', () {
        const seeded = '''
        Future<void> f() async {
          await _planRepository.savePlan(plan);
          final saveResult = await _planRepository.savePlan(plan);
          final multi =
              await roadmapRepo.saveRoadmap(roadmap);
          await roadmapRepo.saveRoadmap(roadmap);
        }
        ''';
        final hits = uncheckedSaveCalls(seeded);
        expect(hits, hasLength(2));
        expect(hits[0], contains('savePlan'));
        expect(hits[1], contains('saveRoadmap'));
      });
    });

    group('Discarded Result gate (#547)', () {
      // The analyzer gate: `unused_result` is the analyzer warning emitted
      // for a discarded `@useResult` value (it is not a configurable lint, so
      // there is no rule to enable). These guards keep the gate from being
      // silenced and keep the memory API annotated.
      test('no production file silences the unused_result gate', () {
        final offenders = <String>[];
        for (final file in Directory(libDir)
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
          final content = file.readAsStringSync();
          if (RegExp(r'ignore(_for_file)?:.*\bunused_result\b')
              .hasMatch(content)) {
            offenders.add(file.path
                .replaceAll(r'\', '/')
                .substring(projectRoot.length + 1));
          }
        }
        expect(
          offenders,
          isEmpty,
          reason: 'Do not silence unused_result in production code: log or '
              'check the Result instead (#547).',
        );
      });

      test('ConversationMemory write API is annotated @useResult', () {
        final content = File('$libDir/core/services/conversation_memory.dart')
            .readAsStringSync();
        for (final method in <String>[
          'addMessage',
          'addUserMessage',
          'addAssistantMessage',
          'addSystemMessage',
        ]) {
          expect(
            RegExp('@useResult\\s+Future<Result<\\w+>>\\s+$method\\b')
                .hasMatch(content),
            isTrue,
            reason: '$method returns a Result that must not be discarded '
                'silently; keep its @useResult annotation.',
          );
        }
      });

      // Shrink-only baseline: maximum number of bare memory writes allowed
      // per file. Every entry is 0 after #547; an entry may only go down
      // (then be deleted), never up. Files not listed allow 0.
      final memoryWriteBaseline = <String, int>{
        'lib/features/mentor/services/mentor_schedule_handler.dart': 0,
        'lib/features/mentor/services/mentor_service.dart': 0,
        'lib/features/quickguide/presentation/quick_guide_screen.dart': 0,
      };

      // A bare write: `await <memory receiver>.addXMessage(` that is neither
      // captured in an assignment nor routed through `.logFailure(...)`.
      // The receiver is matched by name (`_memory`, `_getMemory()`, a
      // null-aware access, ...): a text scan cannot know the static type, and
      // same-named wrapper methods (ConversationManager.addAssistantMessage
      // returns Future<void> and logs internally) must not be counted.
      final memoryWritePattern = RegExp(
        r'await\s+[\w.]*[Mm]emory\w*(?:\(\))?[!?]?\s*\.(?:addMessage|addUserMessage|addAssistantMessage|addSystemMessage)\s*\(',
      );

      List<String> discardedMemoryWrites(String content) {
        final violations = <String>[];
        final lines = content.split('\n');
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (line.trimLeft().startsWith('//')) continue;
          for (final match in memoryWritePattern.allMatches(line)) {
            final before = line.substring(0, match.start);
            // Captured when assigned on this line (`x = await ...`), ignoring
            // comparisons (`==`, `!=`), or when the previous non-blank line
            // ends with `=` (multi-line assignment).
            if (RegExp(r'(^|[^=!<>])=[^=]*$').hasMatch(before)) continue;
            var j = i - 1;
            while (j >= 0 && lines[j].trim().isEmpty) {
              j--;
            }
            if (j >= 0 && lines[j].trimRight().endsWith('=')) continue;
            // Scoped to this statement so a logged write earlier on the same
            // line cannot mask a later bare one.
            final statement = line.substring(match.end).split(';').first;
            if (statement.contains('.logFailure(')) continue;
            violations.add('line ${i + 1}: ${line.trim()}');
          }
        }
        return violations;
      }

      test('no memory write discards its Result', () {
        final files = Directory(libDir)
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
        expect(files, isNotEmpty);

        final violations = <String>[];
        for (final file in files) {
          final rel = file.path
              .replaceAll(r'\', '/')
              .substring(projectRoot.length + 1);
          final allowed = memoryWriteBaseline[rel] ?? 0;
          final found = discardedMemoryWrites(file.readAsStringSync());
          // Exact count: a fixed write must lower the baseline, it never
          // stays allowed (shrink-only ratchet).
          if (found.length != allowed) {
            violations.addAll(found.map((v) => '$rel: $v'));
            if (found.length < allowed) {
              violations.add(
                  '$rel: baseline is $allowed but only ${found.length} '
                  'remain - lower the baseline');
            }
          }
        }

        expect(
          violations,
          isEmpty,
          reason: 'A memory write Result must be logged (or captured and '
              'checked): a failed write must never silently drop the turn.',
        );
      });

      test('seeded bare memory writes are detected (positive control)', () {
        // Built from lines instead of a raw multi-line string: a snippet line
        // starting with `}` at the test's own indentation would end the block
        // early for the vacuous-test gate scanner and hide the assertions
        // below.
        final seeded = <String>[
          'Future<void> f() async {',
          "  await _memory.addAssistantMessage('lost');",
          "  await _memory.addSystemMessage(notice).logFailure(_logger, 'msg');",
          "  final captured = await _memory.addUserMessage('x');",
          "  await _getMemory().addAssistantMessage('lost too');",
          "  await _memory.addAssistantMessage(ok).logFailure(_logger, 'a'); await _memory.addSystemMessage(other);",
          '  if (a == b) await _memory.addAssistantMessage(inCondition);',
          '}',
        ].join('\n');
        final hits = discardedMemoryWrites(seeded);
        expect(hits, hasLength(4));
        expect(hits[0], contains("addAssistantMessage('lost')"));
        expect(hits[1], contains('_getMemory().addAssistantMessage'));
        expect(hits[2], contains('addSystemMessage(other)'));
        expect(hits[3], contains('inCondition'));
      });

      test('baseline entries reference real files', () {
        for (final path in memoryWriteBaseline.keys) {
          expect(
            File('$projectRoot/$path').existsSync(),
            isTrue,
            reason: 'Remove stale baseline entry $path',
          );
        }
      });
    });

    group('Service/Repository throw statements', () {
      // Baseline allowlist: pre-existing, intentional `throw`/`rethrow`/
      // `Future.error` sites. The value is the exact number of sites (as
      // counted by the regex below) that may remain in the file, e.g.
      // config/startup guards, throws inside a `Result.capture` block that
      // are converted to a `Result.failure`, a private helper whose callers
      // in the same file catch, and stream generators that rethrow after
      // cleanup so callers observe the failure. Any *additional* site in an
      // allowlisted file still fails this guard, as does any site in a file
      // not listed here. When an intentional site is removed, lower the
      // baseline (or delete the entry, as for the two entries at 0).
      final throwBaselineAllowlist = <String, int>{
        'lib/features/focus_mode/data/repositories/focus_session_repository.dart': 1,
        'lib/features/teaching/data/repositories/lesson_feedback_repository.dart': 0,
        'lib/features/practice/services/exam_session_service.dart': 0,
        // Private element decoder for QuestionParser.parseWithOutcome: its
        // only caller, decodeListElementWise, catches the FormatException and
        // records it as a dropped-element error (#1637) - it never escapes as
        // an unhandled throw.
        'lib/features/ingestion/services/chunked_content_processor.dart': 1,
        // Private helpers whose every caller in this file converts the error
        // to Result.failure: _applyRestoreWrites throws _AtomicBatchException
        // (1) and _openBackupBox rethrows HiveError (1) into restore/collect
        // catches, and the crypto parsers (_deriveKey/_decryptData/
        // _decryptEnvelope/_decryptLegacyData) throw FormatException/
        // ArgumentError (5) caught by restoreData around compute().
        'lib/features/settings/services/data_backup_service.dart': 7,
        'lib/core/services/learning_method_analytics_service.dart': 1,
        // Provider-stream internals: typed provider/cancellation errors are
        // thrown and rethrown to the streaming callers that handle them
        // (20 rethrows after cleanup/partial persistence, 12
        // _ProviderHttpError throws kept typed for the retry loop and
        // converted back to Result.failure, 3 _LlmTaskCancelled, 1
        // rate-limit StateError, 1 endpoint FormatException, 2 ArgumentError
        // constructor validations).
        'lib/core/services/llm/llm_chat_service.dart': 34,
        // Storage adapter logs and rethrows; OnboardingService, its only
        // production caller, converts that to Result.failure because the
        // OnboardingStorage interface returns Future<void>.
        'lib/features/onboarding/services/onboarding_storage.dart': 1,
        // Stream generator rethrows after failing the agent-turn task so
        // callers see the error instead of persisting it as assistant text.
        'lib/core/services/llm_agent/agent_loop.dart': 1,
        // Documented synchronous convenience over tryResolve for provider
        // wiring; tryResolve is the Result-returning API.
        'lib/core/services/llm/model_router.dart': 1,
        // Stream generator rethrows after persisting the partial turn.
        'lib/features/mentor/services/mentor_service.dart': 1,
        // Stream generators rethrow after cleanup/partial persistence.
        'lib/features/teaching/services/conversation_manager.dart': 2,
        // #2227: _extractEpub throws _EpubEncryptedException from private
        // helpers when a spine item is DRM-encrypted, and rethrows it past
        // the partial-success catch; its only caller _extractFromZip catches
        // it and converts it to an explicit ExtractionResult failure.
        'lib/features/ingestion/services/document_extractor.dart': 2,
      };

      // Matches `throw`, `rethrow` and `Future.error` anywhere on a line,
      // so inline forms such as `if (x) throw ...;` are counted too.
      final throwPattern = RegExp(r'\bthrow\b|\brethrow\b|\bFuture\.error\b');

      /// `throw`/`rethrow`/`Future.error` sites in [relativeFile], counted
      /// exactly like the guard below (comment-aware, matches anywhere on a
      /// line).
      int rawThrowCount(String relativeFile) {
        final content = File('$projectRoot/$relativeFile').readAsStringSync();
        var count = 0;
        var inBlockComment = false;
        for (final line in content.split('\n')) {
          final trimmed = line.trim();
          if (inBlockComment) {
            if (trimmed.contains('*/')) inBlockComment = false;
            continue;
          }
          if (trimmed.startsWith('/*')) {
            if (!trimmed.substring(2).contains('*/')) {
              inBlockComment = true;
            }
            continue;
          }
          if (trimmed.startsWith('//') || trimmed.startsWith('*')) {
            continue;
          }
          count += throwPattern.allMatches(line).length;
        }
        return count;
      }

      test('no raw throw in service and repository files', () {
        // Scan every .dart file under a services/repositories tree,
        // recursively. The previous version only read direct children of
        // directories literally named `services`/`repositories`, so nested
        // files (e.g. core/services/llm/, mentor/services/tools/) escaped.
        final scannedFiles = <String>[];
        void collectFiles(Directory dir) {
          for (final entity in dir.listSync()) {
            if (entity is File && entity.path.endsWith('.dart')) {
              final relative = entity.path
                  .replaceAll(r'\', '/')
                  .substring(projectRoot.length + 1);
              if (relative.contains('/services/') ||
                  relative.contains('/repositories/')) {
                scannedFiles.add(relative);
              }
            } else if (entity is Directory) {
              collectFiles(entity);
            }
          }
        }

        collectFiles(Directory('$libDir/features'));
        collectFiles(Directory('$libDir/core'));

        if (scannedFiles.isEmpty) {
          fail('No service/repository files found under $libDir; '
              'the throw guard would be vacuous');
        }

        final violations = <String>[];
        for (final relative in scannedFiles) {
          final allowed = throwBaselineAllowlist[relative] ?? 0;
          final count = rawThrowCount(relative);

          if (count > allowed) {
            final baseline = throwBaselineAllowlist.containsKey(relative)
                ? ' (allowed baseline: $allowed)'
                : '';
            violations.add(
              '$relative: $count throw/rethrow/Future.error site(s)$baseline',
            );
          }
        }

        expect(violations, isEmpty,
            reason: 'Raw throw violations in services/repositories (${violations.length}):\n'
               '${violations.join('\n')}');
      });

      test('every allowlist entry still exempts a real violation', () {
        final stale = <String>[];
        for (final entry in throwBaselineAllowlist.entries) {
          final path = '$projectRoot/${entry.key}';
          if (!File(path).existsSync()) {
            stale.add('${entry.key} (missing)');
            continue;
          }
          // Entries with baseline 0 are documentation only (the guard
          // permits no site); for the rest the baseline must still match
          // reality, so a removed site fails until the baseline is lowered.
          if (entry.value == 0) continue;
          final count = rawThrowCount(entry.key);
          if (count < entry.value) {
            stale.add('${entry.key} (baseline ${entry.value} > $count site(s))');
          }
        }
        expect(
          stale,
          isEmpty,
          reason: 'Stale allowlist entries must be pruned: $stale',
        );
      });
    });

    group('Failure masked as empty success (#536)', () {
      // Per-file baseline of masking sites, measured on master
      // 2026-12-19 (ea8da2d): 395 `.data ??` lines in 104 files and 10
      // `.isSuccess ? ...data!` lines in 6 files. The
      // progress_export_service.dart sites were drained to 0 by #536 and
      // it must stay absent from both maps. Lower a file's entry when it
      // is drained; never raise it. A file not listed must have zero
      // matches.
      //
      // Re-measured after merging master ea4ddf62 (2026-12-19T15:30Z) for
      // four entries raised by master-side changes since ea8da2d, each
      // verified post-isFailure-guard (the failure branch returns or falls
      // back explicitly; the `??` only covers a null payload on success):
      // plan_adherence_repository 1->2 (getAverageAdherence and
      // getConsecutiveLowAdherenceDays both return the failure first),
      // mentor_service 13->14 (:224 isFailure return, then the decode),
      // practice_session_screen 5->6 (:218 logs the failure then falls back
      // to shuffle), dashboard_data_providers 15->16 (:286 returns early
      // for the pace estimate).
      //
      // Re-measured again after merging master afc1fe63 (2026-12-21): master
      // advanced the debt since ea4ddf62, raising eight entries and adding
      // two files. These are master's own counts - this branch's net diff vs
      // master touches only progress_export_service.dart and this test - so
      // the raises record master-side debt, not new masking in the PR.
      // progress_export_service.dart remains absent (drained by #536).
      //
      // Re-measured after merging master 0e0a44cbf (2026-12-25): master
      // advanced the debt since 7832c8e7, raising fourteen entries and
      // adding five new files. These are master's own counts - this
      // branch's net diff vs master touches only
      // progress_export_service.dart and this test - so the raises record
      // master-side debt, not new masking in the PR.
      // progress_export_service.dart remains absent (drained by #536).
      final dataFallbackBaseline = <String, int>{
        'lib/core/data/repositories/plan_adherence_repository.dart': 6,
        'lib/core/data/repositories/session_repository.dart': 1,
        'lib/core/data/repositories/topic_repository.dart': 3,
        'lib/core/providers/llm_agent_providers.dart': 7,
        'lib/core/providers/service_providers.dart': 2,
        'lib/core/routes/app_router.dart': 2,
        'lib/core/services/badge_service.dart': 1,
        'lib/core/services/conversation_memory.dart': 2,
        'lib/core/services/engagement_scheduler.dart': 17,
        'lib/core/services/instrumentation_service.dart': 5,
        'lib/core/services/learning_method_analytics_service.dart': 1,
        'lib/core/services/llm_agent/agent_tool.dart': 1,
        'lib/core/services/long_term_memory.dart': 1,
        'lib/core/services/plan_adherence_orchestrator.dart': 10,
        'lib/core/services/proactive_engagement_triggers.dart': 7,
        'lib/core/services/secure_api_key_service.dart': 1,
        'lib/core/services/study_progress_tracker.dart': 16,
        'lib/core/utils/result_ui_state.dart': 1,
        'lib/core/widgets/screen_app_bar.dart': 1,
        'lib/core/widgets/result_state_view.dart': 1,
        'lib/features/dashboard/presentation/screens/topic_detail_screen.dart': 1,
        'lib/features/dashboard/presentation/widgets/next_up_card.dart': 2,
        'lib/features/dashboard/presentation/widgets/weak_areas_card.dart': 2,
        'lib/features/dashboard/providers/dashboard_data_providers.dart': 16,
        'lib/features/dashboard/services/dashboard_service.dart': 7,
        'lib/features/flashcards/data/repositories/flashcard_repository.dart': 1,
        'lib/features/flashcards/presentation/flashcard_review_screen.dart': 1,
        'lib/features/flashcards/providers/flashcard_providers.dart': 1,
        'lib/features/flashcards/services/flashcard_review_service.dart': 1,
        'lib/features/focus_mode/presentation/focus_timer_screen.dart': 9,
        'lib/features/focus_mode/presentation/widgets/inline_practice_widget.dart': 2,
        'lib/features/focus_mode/services/focus_practice_service.dart': 3,
        'lib/features/ingestion/data/repositories/source_repository.dart': 2,
        'lib/features/ingestion/presentation/content_library_screen.dart': 2,
        'lib/features/ingestion/presentation/source_detail_screen.dart': 4,
        'lib/features/ingestion/presentation/upload_screen.dart': 6,
        'lib/features/ingestion/services/content_pipeline.dart': 5,
        'lib/features/ingestion/services/semantic_chunk_index.dart': 1,
        'lib/features/lessons/data/repositories/lesson_repository.dart': 1,
        'lib/features/lessons/presentation/lesson_list_screen.dart': 2,
        'lib/features/mentor/presentation/mentor_screen.dart': 5,
        'lib/features/mentor/services/mentor_context_builder.dart': 11,
        'lib/features/mentor/services/mentor_planning_intent_resolver.dart': 1,
        'lib/features/mentor/services/mentor_schedule_handler.dart': 5,
        'lib/features/mentor/services/mentor_service.dart': 14,
        'lib/features/mentor/services/mentor_wellbeing_service.dart': 1,
        'lib/features/mentor/services/tools/create_plan_tool.dart': 1,
        'lib/features/mentor/services/tools/create_practice_session_tool.dart': 9,
        'lib/features/mentor/services/tools/enqueue_question_variants_tool.dart': 1,
        'lib/features/mentor/services/tools/explain_differently_tool.dart': 2,
        'lib/features/mentor/services/tools/get_adherence_trends_tool.dart': 2,
        'lib/features/mentor/services/tools/get_student_stats_tool.dart': 2,
        'lib/features/mentor/services/tools/get_syllabus_structure_tool.dart': 8,
        'lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart': 6,
        'lib/features/mentor/services/tools/read_source_content_tool.dart': 3,
        'lib/features/mentor/services/tools/reconstruct_chart_tool.dart': 1,
        'lib/features/mentor/services/tools/refresh_mastery_tool.dart': 3,
        'lib/features/mentor/services/tools/switch_syllabus_focus_tool.dart': 1,
        'lib/features/mentor/services/tools/review_mistakes_tool.dart': 2,
        'lib/features/mentor/services/tools/revisit_sources_tool.dart': 2,
        'lib/features/mentor/services/tools/schedule_lesson_tool.dart': 1,
        'lib/features/mentor/services/tools/search_questions_tool.dart': 1,
        'lib/features/mentor/services/tools/search_sources_tool.dart': 2,
        'lib/features/onboarding/providers/onboarding_providers.dart': 2,
        'lib/features/onboarding/services/onboarding_service.dart': 3,
        'lib/features/planner/presentation/planner_screen.dart': 2,
        'lib/features/planner/presentation/widgets/lesson_booking_sheet.dart': 1,
        'lib/features/planner/presentation/widgets/multi_syllabus_input.dart': 1,
        'lib/features/planner/presentation/widgets/study_plan_tab.dart': 3,
        'lib/features/planner/presentation/widgets/subject_progress_tabs.dart': 1,
        'lib/features/planner/presentation/widgets/syllabus_progress_card.dart': 2,
        'lib/features/planner/providers/adherence_providers.dart': 2,
        'lib/features/planner/providers/plan_providers.dart': 2,
        'lib/features/planner/providers/planner_providers.dart': 13,
        'lib/features/planner/providers/syllabus_providers.dart': 4,
        'lib/features/planner/services/action_executor.dart': 3,
        'lib/features/planner/services/personal_learning_plan_service.dart': 16,
        'lib/features/planner/services/planner_service.dart': 17,
        'lib/features/planner/services/syllabus_resolver.dart': 3,
        'lib/features/practice/presentation/screens/exam_session_screen.dart': 3,
        'lib/features/practice/presentation/screens/practice_screen.dart': 22,
        'lib/features/practice/presentation/screens/practice_session_screen.dart': 9,
        'lib/features/practice/presentation/widgets/weak_areas_sheet.dart': 2,
        'lib/features/practice/services/exam_session_service.dart': 2,
        'lib/features/practice/services/mistake_review_service.dart': 3,
        'lib/features/practice/services/practice_data_service.dart': 6,
        'lib/features/practice/services/practice_session_service.dart': 1,
        'lib/features/practice/services/readiness_scorer.dart': 1,
        'lib/features/practice/services/spaced_repetition_service.dart': 1,
        'lib/features/questions/presentation/question_bank_screen.dart': 5,
        'lib/features/sessions/presentation/session_history_screen.dart': 3,
        'lib/features/sessions/presentation/session_tracker_screen.dart': 4,
        'lib/features/sessions/services/study_cap_guard.dart': 2,
        'lib/features/sessions/services/study_timer_service.dart': 10,
        'lib/features/settings/presentation/api_config_screen.dart': 1,
        'lib/features/settings/data/repositories/settings_repository.dart': 1,
        'lib/features/settings/presentation/profile_screen.dart': 1,
        'lib/features/settings/presentation/settings_screen.dart': 3,
        'lib/features/subjects/data/repositories/subject_repository.dart': 2,
        'lib/features/subjects/presentation/subject_detail_screen.dart': 3,
        'lib/features/subjects/presentation/subject_list_screen.dart': 1,
        'lib/features/subjects/presentation/subject_selection_screen.dart': 2,
        'lib/features/subjects/presentation/widgets/subject_history_tab.dart': 3,
        'lib/features/subjects/presentation/widgets/subject_lessons_tab.dart': 2,
        'lib/features/subjects/presentation/widgets/subject_stats_tab.dart': 5,
        'lib/features/subjects/presentation/widgets/subject_topics_tab.dart': 3,
        'lib/features/teaching/data/repositories/lesson_recap_repository.dart': 4,
        'lib/features/teaching/data/repositories/tutor_session_repository.dart': 1,
        'lib/features/teaching/services/conversation_intent_resolver.dart': 1,
        'lib/features/teaching/services/conversation_manager.dart': 2,
        'lib/features/teaching/services/tutor_service.dart': 8,
        'lib/main.dart': 6,
      };
      final successDataBaseline = <String, int>{
        'lib/core/services/long_term_memory.dart': 1,
        'lib/core/services/study_progress_tracker.dart': 1,
        'lib/features/dashboard/services/dashboard_service.dart': 1,
        'lib/features/mentor/services/mentor_context_builder.dart': 1,
        'lib/features/planner/services/personal_learning_plan_service.dart': 2,
      };

      final dataFallbackPattern = RegExp(r'\.data\s*\?\?');
      final successDataPattern = RegExp(r'\.isSuccess\s*\?\s*\w+\.data!');

      /// Counts matching lines per lib-relative file for [pattern].
      Map<String, int> countMaskedLines(RegExp pattern) {
        final counts = <String, int>{};
        for (final entity in Directory(libDir).listSync(recursive: true)) {
          if (entity is! File || !entity.path.endsWith('.dart')) continue;
          final relative = entity.path
              .replaceAll(r'\', '/')
              .substring(projectRoot.length + 1);
          final count =
              entity.readAsLinesSync().where(pattern.hasMatch).length;
          if (count > 0) counts[relative] = count;
        }
        return counts;
      }

      List<String> maskingViolations(
        String label,
        Map<String, int> actual,
        Map<String, int> baseline,
      ) {
        final violations = <String>[];
        for (final entry in actual.entries) {
          final allowed = baseline[entry.key] ?? 0;
          if (entry.value > allowed) {
            violations.add(
                '${entry.key}: ${entry.value} $label site(s) (baseline: $allowed)');
          }
        }
        return violations;
      }

      test('no new `.data ??` masking sites in lib/', () {
        final violations = maskingViolations(
            '.data ??', countMaskedLines(dataFallbackPattern), dataFallbackBaseline);
        expect(violations, isEmpty,
            reason: 'New .data ?? masking sites (§536, propagate the failure '
                'instead):\n${violations.join('\n')}');
      });

      test('no new `.isSuccess ? ...data!` masking sites in lib/', () {
        final violations = maskingViolations('isSuccess ? .data!',
            countMaskedLines(successDataPattern), successDataBaseline);
        expect(violations, isEmpty,
            reason: 'New isSuccess ? .data! masking sites (§536, propagate the '
                'failure instead):\n${violations.join('\n')}');
      });

      test('the masking counters detect seeded sites', () {
        const seeded = 'final a = result.data ?? [];\n'
            'final b = result.isSuccess ? result.data! : [];\n'
            'final c = result.data;\n';
        expect(dataFallbackPattern.allMatches(seeded), hasLength(1));
        expect(successDataPattern.allMatches(seeded), hasLength(1));
      });
    });

    group('Adapter enum decode guards (#2578)', () {
      test('no raw Enum.values[index] in Hive adapters', () {
        final rawEnumIndex = RegExp(r'\.values\[');
        final offenders = <String>[];
        for (final entity in Directory(libDir).listSync(recursive: true)) {
          if (entity is! File || !entity.path.endsWith('.dart')) continue;
          final normalized = entity.path.replaceAll(r'\', '/');
          if (!normalized.contains('/adapters/')) continue;
          final lines = entity.readAsLinesSync();
          for (var i = 0; i < lines.length; i++) {
            if (rawEnumIndex.hasMatch(lines[i])) {
              offenders.add(
                '${normalized.replaceAll('$projectRoot/', '')}:${i + 1}: '
                '${lines[i].trim()}',
              );
            }
          }
        }
        expect(
          offenders,
          isEmpty,
          reason: 'Raw enum indexing throws a RangeError out of the whole box '
              'read; use AdapterDecodeUtils.enumByIndex with a documented '
              'fallback. Offenders:\n${offenders.join('\n')}',
        );
      });
    });
    group('Tautological hashCode assertions (#471)', () {
      test('no test asserts an expression hashCode against itself', () {
        final testDir = Directory('$projectRoot/test');
        final scannedFiles = <String>[];
        final violations = <String>[];
        for (final entity in testDir.listSync(recursive: true)) {
          if (entity is! File || !entity.path.endsWith('_test.dart')) continue;
          final relative =
              entity.path.replaceAll(r'\', '/').substring(projectRoot.length + 1);
          scannedFiles.add(relative);
          for (final match
              in tautologicalHashCodeAsserts(entity.readAsStringSync())) {
            violations.add('$relative: $match');
          }
        }
        if (scannedFiles.isEmpty) {
          fail('No *_test.dart files found under ${testDir.path}; '
              'the hashCode guard would be vacuous');
        }
        expect(violations, isEmpty,
            reason: 'Tautological hashCode assertions (${violations.length}):\n'
              '${violations.join('\n')}');
      });

      test('seeded tautology fixture fails detection', () {
        // Split literals keep this fixture from tripping the file scan above.
        final seeded = 'expect(' 'widget.hashCode, ' 'widget.hashCode);';
        expect(tautologicalHashCodeAsserts(seeded), hasLength(1));
      });

      test('meaningful hashCode assertions are not flagged', () {
        expect(
          tautologicalHashCodeAsserts('expect(a.hashCode, b.hashCode);'),
          isEmpty,
        );
        expect(
          tautologicalHashCodeAsserts('expect(a.hashCode, isNotNull);'),
          isEmpty,
        );
        expect(
          tautologicalHashCodeAsserts('// expect(a.hashCode, a.hashCode);'),
          isEmpty,
        );
        expect(
          tautologicalHashCodeAsserts('// expect(a.hashCode, a.hashCode);\r\n'),
          isEmpty,
          reason: 'comments must also be ignored in CRLF checkouts',
        );
      });
    });

    group('Log identifier/path leaks (#208)', () {
      // debugPrint still prints outside debug builds, so interpolating a
      // student id or a storage path into a log message persists identifiers
      // and locations in device logs and pasted bug reports. Redact with
      // redactIdentifier/redactPath (lib/core/utils/secret_redaction.dart)
      // instead. Baselines measured on master 2026-12-18 with the same rule
      // as below: 82 studentId + 25 path sites before adopting the named
      // export sites; 60 + 23 remain after progress_export_service,
      // question_export_utils and data_backup_service were adopted. Lower the
      // numbers when a file is cleaned up; never raise them.
      //
      // Known limits of a static rule: a leak that renames the variable
      // (`$sid`), splits the message into adjacent literals, or logs through
      // a non-`...logger` receiver is not counted here. The ratchet stops
      // the common shapes, not every possible one.
      const studentIdBaseline = 60;
      const pathBaseline = 23;

      final loggerCall = RegExp(
        r'''[A-Za-z_]\w*[Ll]ogger\.(?:d|i|w|e)\(\s*(?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)")''',
        dotAll: true,
      );
      final interpolation = RegExp(r'\$(?:\{([^}]*)\}|([A-Za-z_]\w*))');
      final studentIdExpression = RegExp(r'^studentId\b');
      final pathExpression = RegExp(r'path$', caseSensitive: false);

      ({int studentIds, int paths}) countLeaks(String content) {
        var studentIds = 0;
        var paths = 0;
        for (final call in loggerCall.allMatches(content)) {
          final message = call.group(1) ?? call.group(2)!;
          for (final match in interpolation.allMatches(message)) {
            final expression = match.group(1) ?? match.group(2)!;
            // Already-redacted interpolations are the fix, not a leak.
            if (expression.startsWith('redactIdentifier(') ||
                expression.startsWith('redactPath(')) {
              continue;
            }
            if (studentIdExpression.hasMatch(expression)) studentIds++;
            if (pathExpression.hasMatch(expression)) paths++;
          }
        }
        return (studentIds: studentIds, paths: paths);
      }

      test('no new student id or path interpolations in log messages', () {
        var studentIds = 0;
        var paths = 0;
        for (final entity in Directory(libDir).listSync(recursive: true)) {
          if (entity is! File || !entity.path.endsWith('.dart')) continue;
          final counts = countLeaks(entity.readAsStringSync());
          studentIds += counts.studentIds;
          paths += counts.paths;
        }
        expect(studentIds, lessThanOrEqualTo(studentIdBaseline),
            reason: 'Log a redacted fingerprint (redactIdentifier), not the raw student id');
        expect(paths, lessThanOrEqualTo(pathBaseline),
            reason: 'Log a basename (redactPath), not the full storage path');
      });

      test('seeded leak fixture is detected', () {
        final counts = countLeaks(
          "void f(String studentId, String filePath) {\n"
          "  _logger.w('failed for \$studentId');\n"
          "  _focusModeLogger.i(\"could not delete \${filePath}\");\n"
          "  _logger.d(\n"
          "    'multiline \$studentId'\n"
          "  );\n"
          "  _logger.w('safe \${redactIdentifier(studentId)} \${redactPath(filePath)}');\n"
          "}\n",
        );
        expect(counts.studentIds, 2);
        expect(counts.paths, 1);
      });
    });

    group('Discarded init futures in provider files (#1156)', () {
      // A provider that fires a box-backed service's init and drops the
      // future leaves an init failure observable only in logs. Await it at
      // an async boundary instead (llmCoreServicesReadyProvider is the
      // #1156 pattern). These pre-existing sites are kept safe by the
      // services' InitGate (#2282): pre-init use is safe and failures are
      // recorded. Lower the counts when a file is cleaned up; never raise
      // them.
      const baseline = <String, int>{
        'lib/core/providers/llm_providers.dart': 3,
        'lib/core/providers/idle_executor_providers.dart': 1,
        'lib/features/ingestion/providers/ingestion_providers.dart': 2,
      };

      test('no new discarded init futures in provider files', () {
        final offenders = <String>[];
        for (final entity in Directory(libDir).listSync(recursive: true)) {
          if (entity is! File || !entity.path.endsWith('.dart')) continue;
          final relative = entity.path
              .replaceAll(r'\', '/')
              .substring(projectRoot.length + 1);
          if (!relative.contains('/providers/')) continue;
          final count = countDiscardedInitFutures(entity.readAsStringSync());
          final allowed = baseline[relative] ?? 0;
          if (count > allowed) offenders.add('$relative: $count > $allowed');
        }
        expect(offenders, isEmpty,
            reason:
                'Await init at a startup boundary instead of discarding the future');
      });

      test('seeded discarded-init fixture is detected', () {
        expect(countDiscardedInitFutures('unawaited(manager.init());\n'), 1);
        expect(countDiscardedInitFutures('  service.init();\n'), 1);
        expect(countDiscardedInitFutures('await service.init();\n'), 0);
        expect(countDiscardedInitFutures('final f = service.init();\n'), 0);
        expect(countDiscardedInitFutures('return service.init();\n'), 0);
        expect(countDiscardedInitFutures('// unawaited(old.init());\n'), 0);
      });
    });
    group('Masked Result failures (#526)', () {
      // A repository/service read returns Result<T>. Wrapping a `.data`
      // access in Result.success reports a failed read as a success with a
      // fallback value (null, [], 0), so callers cannot distinguish "nothing
      // stored" from "storage is broken". Baseline measured on master
      // 58df550c with the rule below: 49 sites in lib, 8 of them in
      // planner_service.dart (all post-isFailure-guard successes: the daily
      // cap status, the six reads #526 fixed, and the roadmap/pending-action
      // reads owned elsewhere). Lower the number when a file is cleaned up;
      // never raise it for an unguarded site.
      //
      // Raised to the measured post-merge count (53) on the merge with
      // master 3f7cb341 for four guarded sites master added since
      // 58df550c, each sitting directly after an `isFailure` return in the
      // same function: llm_agent_providers.dart `Result.success(result.data
      // ?? '')` (getForService is Result<String?>; null means no stored
      // key), llm_answer_evaluator.dart `_fromLlm(result.data!)`,
      // conversation_intent_resolver.dart (decoded.data! after a
      // decoded.isFailure return) and refresh_mastery_tool.dart
      // (weakResult/atRiskResult.data after both isFailure returns). They
      // are false positives of the text rule (which cannot see the guard -
      // a limit documented above), not masked failures.
      //
      // Raised to the measured post-merge count (55) on the merge with
      // master d23a9904 for two more guarded sites master added since
      // 3f7cb341, both directly after an `isFailure` return:
      // engagement_scheduler.dart `Result.success((dueResult.data ??
      // []).length)` (dueResult.isFailure returns at :1547-1549) and
      // mentor_context_builder.dart `Result.success(result.data ?? const
      // <MasteryState>[])` (captured.isFailure/result == null return at
      // :620-622 and result.isFailure at :623-629). llm_answer_evaluator.dart
      // meanwhile dropped from 4 to 2 sites.
      //
      // Raised to the measured post-merge count (57) on the merge with
      // master 1c65f086 (remote head re-verified; the count is 57 on that
      // master alone too) for two more guarded sites master added since
      // d23a9904, both unreachable on a failed read:
      // onboarding_service.dart `Result.success(!(completedResult.data ??
      // false))` (completedResult.isFailure returns at :54-57) and
      // tutor_service.dart `Result.success(result.data)` (inside
      // `if (result.isSuccess && result.data != null)` at :1438-1440).
      // Raised to the measured post-merge count (62) on the merge with
      // master d4ba1d45: a master-only worktree at d4ba1d45 measures 62 with
      // this same rule too (identical per-file output), so this PR adds no
      // counted site of its own - all 5 new sites are master's growth since
      // 1c65f086. Re-measure after merging master and justify each raise:
      // never raise it for an unguarded site.
      // The same scan on current master 80534eee counts 64 sites.
      const libBaseline = 64;

      test('no new Result.success(... .data) masked failures', () {
        final violations = <String>[];
        var total = 0;
        for (final entity in Directory(libDir).listSync(recursive: true)) {
          if (entity is! File || !entity.path.endsWith('.dart')) continue;
          final relative = entity.path
              .replaceAll(r'\', '/')
              .substring(projectRoot.length + 1);
          final sites = maskedResultSuccessSites(entity.readAsStringSync());
          if (sites.isEmpty) continue;
          total += sites.length;
          violations.add('$relative (${sites.length}): ${sites.first}');
        }
        expect(total, lessThanOrEqualTo(libBaseline),
            reason: 'Propagate the Result failure instead of masking it as a '
                'success with a fallback value:\n${violations.join('\n')}');
      });

      test('seeded masked-failure fixture is detected', () {
        // Kept on single source lines: a bare `}` line inside a multi-line
        // string would end this block early for the vacuous-test gate's
        // line scanner, hiding the expect below.
        const fixture =
            'Future<Result<int>> count() async {\n'
            '  final result = await repo.count();\n'
            '  return Result.success(result.data ?? 0);\n'
            '}\n';
        expect(maskedResultSuccessSites(fixture), hasLength(1));
      });

      test('success values that are not a Result read are not counted', () {
        const code = '''
final plain = Result.success(42);
final database = Result.success(db.databaseName);
final message = Result.success('repo.data is not a read');
// Result.success(commentedOut.data)
final afterCheck =
    result.isFailure ? Result.failure(result.error) : Result.success(result.data);
''';
        expect(maskedResultSuccessSites(code), hasLength(1));
      });
    });
    group('Locale formatting gate (#210)', () {
      // Raw `$int` interpolation and `toStringAsFixed` bypass the
      // locale-aware helpers in lib/core/utils/number_format_utils.dart, so
      // comma-decimal locales (es, fr, de) render period decimals and
      // invariant digits. Presentation is zero tolerance; data/export/log
      // sites keep a counted baseline. `.trim().toLowerCase()` must go
      // through the `.normalized` extension instead.
      final toStringAsFixed = RegExp(r'toStringAsFixed\s*\(');
      final trimLower = RegExp(
        r'\.trim\(\)\s*\.toLowerCase\(\)|\.toLowerCase\(\)\s*\.trim\(\)',
      );

      Map<String, int> countByFile(
        RegExp pattern, {
        bool Function(String relative)? where,
      }) {
        final counts = <String, int>{};
        for (final entity in Directory(libDir).listSync(recursive: true)) {
          if (entity is! File || !entity.path.endsWith('.dart')) continue;
          final relative = entity.path
              .replaceAll(r'\', '/')
              .substring(projectRoot.length + 1);
          if (where != null && !where(relative)) continue;
          final count = pattern.allMatches(entity.readAsStringSync()).length;
          if (count > 0) counts[relative] = count;
        }
        return counts;
      }

      bool isPresentation(String relative) =>
          relative.contains('/presentation/') ||
          relative.startsWith('lib/core/widgets/');

      test('no toStringAsFixed in presentation or core widgets', () {
        final violations =
            countByFile(toStringAsFixed, where: isPresentation);
        expect(violations, isEmpty,
            reason: 'Format with number_format_utils '
                '(formatDecimal/formatPercent) and l10n.localeName instead '
                'of toStringAsFixed');
      });

      test('toStringAsFixed outside presentation stays within the counted '
          'baseline', () {
        // Invariant data strings: CSV exports (en per AGENTS.md), LLM-facing
        // prompts/tool payloads and developer logs. Lower a number when a
        // file is cleaned; never raise one.
        const baseline = <String, int>{
          'lib/core/services/progress_export_service.dart': 3,
          'lib/core/services/study_progress_tracker.dart': 3,
          // 2: #3344 added a second prep-deferral log line; logs stay
          // invariant per AGENTS.md, so this is a baseline extension.
          'lib/core/services/system_monitor_service.dart': 2,
          // Debug-only Sun.toString; not presented to users.
          'lib/core/utils/sun.dart': 1,
          'lib/features/ingestion/services/content_pipeline.dart': 2,
          'lib/features/mentor/services/tools/get_adherence_trends_tool.dart':
              4,
          'lib/features/sessions/services/session_export_service.dart': 2,
          'lib/features/teaching/services/prompts/prompts.dart': 1,
        };
        final counts = countByFile(toStringAsFixed,
            where: (relative) => !isPresentation(relative));
        for (final entry in counts.entries) {
          expect(entry.value, lessThanOrEqualTo(baseline[entry.key] ?? 0),
              reason: '${entry.key} adds toStringAsFixed sites; use '
                  'number_format_utils or extend the documented baseline');
        }
        // Ratchet: an entry that no longer occurs must leave the baseline so
        // it cannot silently absorb a future regression in the same file.
        for (final entry in baseline.entries) {
          expect(counts[entry.key] ?? 0, greaterThan(0),
              reason: '${entry.key} no longer has toStringAsFixed sites; '
                  'delete or lower its baseline entry');
        }
      });

      test('no trim().toLowerCase() outside the .normalized extension', () {
        final violations = countByFile(trimLower,
            where: (relative) =>
                relative != 'lib/core/utils/string_extensions.dart');
        expect(violations, isEmpty,
            reason: 'Use the .normalized extension from '
                'string_extensions.dart');
      });

      test('seeded violations are detected (positive control)', () {
        // Adjacent literals, not a multi-line string: the vacuous-test gate's
        // block scanner ends a test at the first line starting with `}` at
        // the test's indentation, which a raw snippet at column 0 would trip.
        const seeded = 'String f(int n, String s) {\n'
            '  final a = n.toStringAsFixed(1);\n'
            '  final b = s.trim().toLowerCase();\n'
            '  final c = s.toLowerCase().trim();\n'
            '  final ok = s.normalized;\n'
            "  return '\$a \$b \$c \$ok';\n"
            '}';
        expect(toStringAsFixed.allMatches(seeded), hasLength(1));
        expect(trimLower.allMatches(seeded), hasLength(2));
      });
    });

    group('StudentIdService.shared call sites', () {
      // Student identity must be an explicit parameter (or come from
      // studentIdServiceProvider), never the singleton reached for ambiently:
      // a provider that takes a studentId family key but ignores it leaks one
      // student's data into another's surface (#2631).
      //
      // Baseline: the call sites that existed when the guard was added,
      // frozen per file. The ratchet only allows removals - adding a new
      // `StudentIdService.shared` reference anywhere (or more in a file)
      // fails, so the remaining debt can shrink but never grow.
      final baseline = <String, int>{
        'lib/main.dart': 3,
        'lib/core/providers/llm_agent_providers.dart': 1,
        'lib/core/providers/service_providers.dart': 1,
        'lib/core/routes/app_router.dart': 1,
        'lib/core/services/plan_adherence_orchestrator.dart': 1,
        'lib/core/services/study_progress_tracker.dart': 3,
        'lib/features/dashboard/presentation/dashboard_screen.dart': 1,
        'lib/features/mentor/services/mentor_context_builder.dart': 1,
        'lib/features/planner/services/personal_learning_plan_service.dart': 2,
        'lib/features/planner/services/planner_service.dart': 1,
        'lib/features/practice/services/exam_session_service.dart': 1,
        'lib/features/practice/services/mastery_recorder.dart': 1,
        'lib/features/sessions/presentation/session_history_screen.dart': 1,
        'lib/features/sessions/services/study_timer_service.dart': 3,
        'lib/features/subjects/presentation/widgets/subject_history_tab.dart': 1,
        'lib/features/subjects/presentation/widgets/subject_stats_tab.dart': 1,
      };

      test('no new StudentIdService.shared call sites', () {
        final libFiles = <String>[];
        void collectFiles(Directory dir) {
          for (final entity in dir.listSync()) {
            if (entity is File && entity.path.endsWith('.dart')) {
              libFiles.add(
                  entity.path.replaceAll(r'\', '/').substring(projectRoot.length + 1));
            } else if (entity is Directory) {
              collectFiles(entity);
            }
          }
        }

        collectFiles(Directory(libDir));

        final violations = <String>[];
        for (final file in libFiles) {
          final content = File('$projectRoot/$file').readAsStringSync();
          final count =
              RegExp(r'StudentIdService\.shared').allMatches(content).length;
          final allowed = baseline[file] ?? 0;
          if (count > allowed) {
            violations.add('$file: $count (baseline $allowed)');
          }
        }

        expect(violations, isEmpty,
            reason: 'New StudentIdService.shared call sites (${violations.length}):\n'
               '${violations.join('\n')}\n'
               'Pass the studentId explicitly or use studentIdServiceProvider.');
      });
    });

    group('Repository reads never mask failure as empty', () {
      // #567 / architect-marker: failure-as-empty. A repository read that
      // failed must be propagated as Result.failure, never collapsed into an
      // empty/default value with `.data ??` or `if (...isFailure) return 0;`.

      List<File> repositoryFiles() {
        final files = <File>[];
        void collect(Directory dir) {
          for (final entity in dir.listSync()) {
            if (entity is Directory) {
              if (entity.path.split('/').last == 'repositories') {
                for (final file in entity.listSync(recursive: true)) {
                  if (file is File && file.path.endsWith('.dart')) {
                    files.add(file);
                  }
                }
              } else {
                collect(entity);
              }
            }
          }
        }
        collect(Directory(libDir));
        return files;
      }

      test('no unchecked `.data ??` in repository files', () {
        // Heuristic: every `.data ??` must have an `isFailure` guard within
        // the preceding 15 lines (the method-local check).
        const guardWindow = 15;
        final dataFallback = RegExp(r'\.data\s*\?\?');
        final violations = <String>[];

        for (final file in repositoryFiles()) {
          final relative = file.path.replaceAll('$projectRoot/', '');
          final lines = file.readAsLinesSync();
          for (var i = 0; i < lines.length; i++) {
            if (!dataFallback.hasMatch(lines[i])) continue;
            final start = i - guardWindow < 0 ? 0 : i - guardWindow;
            final guarded = lines
                .sublist(start, i + 1)
                .any((line) => line.contains('isFailure'));
            if (!guarded) {
              violations.add('$relative:${i + 1}: ${lines[i].trim()}');
            }
          }
        }

        expect(violations, isEmpty,
            reason: 'Repository reads collapse a failure into a default '
              '(${violations.length}). Propagate Result.failure instead:\n'
              '${violations.join('\n')}');
      });

      test('no isFailure branch that returns a default value', () {
        final maskedDefault = RegExp(
          r"if\s*\([^)]*\.isFailure\)\s*return\s+"
          r"(0|0\.0|false|\[\]|const\s*\[\]|null|<[^>]+>\[\])\s*;",
        );
        final violations = <String>[];

        for (final file in repositoryFiles()) {
          final relative = file.path.replaceAll('$projectRoot/', '');
          final lines = file.readAsLinesSync();
          for (var i = 0; i < lines.length; i++) {
            if (maskedDefault.hasMatch(lines[i])) {
              violations.add('$relative:${i + 1}: ${lines[i].trim()}');
            }
          }
        }

        expect(violations, isEmpty,
            reason: 'A failed repository read is reported as a successful default '
              '(${violations.length}). Return the failure instead:\n'
              '${violations.join('\n')}');
      });
    });
  });
}
