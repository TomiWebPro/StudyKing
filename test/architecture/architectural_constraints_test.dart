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
        // Backup restores models from the feature-owned Hive boxes.
        'lib/features/settings/services/data_backup_service.dart',
        // Provider and tool wiring invokes the corresponding feature APIs.
        'lib/features/planner/providers/syllabus_providers.dart',
        'lib/features/teaching/services/lesson_plan_context_builder.dart',
        'lib/features/mentor/services/tools/add_subject_to_plan_tool.dart',
        'lib/features/mentor/services/tools/enqueue_question_variants_tool.dart',
        'lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart',
        'lib/features/mentor/services/tools/pre_generate_lesson_tool.dart',
        'lib/features/mentor/services/tools/read_source_content_tool.dart',
        'lib/features/mentor/services/tools/review_mistakes_tool.dart',
        'lib/features/mentor/services/tools/revisit_sources_tool.dart',
        'lib/features/mentor/services/tools/schedule_rest_day_tool.dart',
        'lib/features/mentor/services/tools/search_sources_tool.dart',
        // Mentor screen needs access to planner, session, and teaching providers
        'lib/features/mentor/presentation/mentor_screen.dart',
        'lib/features/mentor/presentation/widgets/',
        // Dashboard aggregates data from practice and planner
        'lib/features/dashboard/presentation/',
        // Intentional cross-feature imports accepted by the current architecture.
        'lib/features/ingestion/providers/ingestion_providers.dart',
        'lib/features/ingestion/services/content_pipeline.dart',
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
        'lib/features/mentor/services/tools/generate_lesson_blocks_tool.dart',
        'lib/features/mentor/services/tools/create_plan_tool.dart',
        'lib/features/mentor/services/tools/modify_plan_tool.dart',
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
          if (allowlist.any((a) => file.startsWith(a))) continue;

          final content = File('$projectRoot/$file').readAsStringSync();
          // #2729: match every import URI, then normalize package: and
          // relative (`./`, `../`) forms to a lib-relative path before
          // comparing features — relative cross-feature imports must not
          // slip past the guard.
          final importUris = RegExp(
            r"""import\s+['\"]([^'\"]+)['\"]""",
          ).allMatches(content).map((m) => m.group(1)!);

          final currentFeature = file.split('/')[2]; // lib/features/{feature}/...

          for (final uri in importUris) {
            final importedFeature = importedFeatureOf(file, uri);
            if (importedFeature != null && importedFeature != currentFeature) {
              violations.add('$file → $importedFeature');
            }
          }
        }

        if (violations.isNotEmpty) {
          fail('Feature-to-feature import violations (${violations.length}):\n'
              '${violations.join('\n')}');
        }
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
        'lib/core/services/llm_usage_meter.dart',
        'lib/core/services/badge_service.dart',
        'lib/core/services/engagement_scheduler.dart',
        'lib/core/services/handwriting_recognition_service.dart',
        'lib/core/services/conversation_memory.dart',
        'lib/core/services/plan_adherence_orchestrator.dart',
        'lib/core/services/answer_validation_service.dart',
        'lib/core/services/long_term_memory.dart',
        'lib/core/services/prerequisite_check_service.dart',
        'lib/core/routes/app_router.dart',
        'lib/core/widgets/practice_performance_card.dart',
        'lib/core/data/repositories/attempt_repository.dart',
        'lib/core/data/repositories/plan_adherence_repository.dart',
        'lib/core/data/repositories/engagement_nudge_repository.dart',
        // LLM chat service prices usage via the settings-owned UsageRecord
        // cost helper, same rationale as llm_usage_meter.dart above (#2729).
        'lib/core/services/llm/llm_chat_service.dart',
      ];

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

          final content = File('$projectRoot/$file').readAsStringSync();
          // #2729: same normalization as the feature→feature guard —
          // relative core→feature imports are violations too.
          final importUris = RegExp(
            r"""import\s+['\"]([^'\"]+)['\"]""",
          ).allMatches(content).map((m) => m.group(1)!);

          final featureImportCount = importUris
              .where((uri) => importedFeatureOf(file, uri) != null)
              .length;

          if (featureImportCount > 0) {
            violations.add('$file ($featureImportCount import(s))');
          }
        }

        if (violations.isNotEmpty) {
          fail('Core-to-feature import violations (${violations.length}):\n'
              '${violations.join('\n')}');
        }
      });
    });

    group('Relative import normalization (#2729)', () {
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
          normalizeImportToLibPath('lib/features/lessons/x.dart', 'package:flutter/material.dart'),
          isNull,
        );
      });

      test('seeded relative cross-feature fixture fails detection', () {
        // Regression fixture (#2729): a real file with a relative
        // cross-feature import must be flagged by the same detection the
        // feature→feature guard above runs; a same-feature relative import
        // in the same file must not be.
        final fixture = File('$libDir/features/lessons/providers/arch_guard_fixture_2729.dart');
        try {
          fixture.writeAsStringSync(
            "import '../../teaching/providers/teaching_providers.dart';\n"
            "import '../services/lesson_agent_service.dart';\n",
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
        } finally {
          if (fixture.existsSync()) fixture.deleteSync();
        }
      });

      test('seeded relative core-to-feature fixture fails detection', () {
        final fixture = File('$libDir/core/services/arch_guard_fixture_2729.dart');
        try {
          fixture.writeAsStringSync(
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
        } finally {
          if (fixture.existsSync()) fixture.deleteSync();
        }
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
            RegExp('@useResult\\s+Future<Result<void>>\\s+$method\\b')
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
        'lib/core/services/llm/llm_chat_service.dart': 39,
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
        // Throw inside Result.capture is converted to a Result.failure.
        'lib/core/services/secure_api_key_service.dart': 1,
        // Private _ensureBox helper; every caller in this file catches.
        'lib/features/ingestion/services/page_metadata.dart': 1,
        // Stream generator rethrows after persisting the partial turn.
        'lib/features/mentor/services/mentor_service.dart': 1,
        // Stream generators rethrow after cleanup/partial persistence.
        'lib/features/teaching/services/conversation_manager.dart': 2,
        // Rethrow / Future.error after rolling back a failed lesson start.
        'lib/features/teaching/services/tutor_service.dart': 2,
      };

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

        // Matches `throw`, `rethrow` and `Future.error` anywhere on a line,
        // so inline forms such as `if (x) throw ...;` are counted too. The
        // previous `startsWith('throw ')` prefix check missed all of these.
        final throwPattern = RegExp(r'\bthrow\b|\brethrow\b|\bFuture\.error\b');

        final violations = <String>[];
        for (final relative in scannedFiles) {
          final allowed = throwBaselineAllowlist[relative] ?? 0;
          final content = File('$projectRoot/$relative').readAsStringSync();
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

          if (count > allowed) {
            final baseline = throwBaselineAllowlist.containsKey(relative)
                ? ' (allowed baseline: $allowed)'
                : '';
            violations.add(
              '$relative: $count throw/rethrow/Future.error site(s)$baseline',
            );
          }
        }

        if (violations.isNotEmpty) {
          fail('Raw throw violations in services/repositories (${violations.length}):\n'
               '${violations.join('\n')}');
        }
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
        if (violations.isNotEmpty) {
          fail('Tautological hashCode assertions (${violations.length}):\n'
              '${violations.join('\n')}');
        }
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
  });
}
