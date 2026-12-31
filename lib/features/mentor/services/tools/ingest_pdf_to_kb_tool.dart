import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/jev_document_service.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart'
    show PrepDeferralReason;
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/services/system_monitor_service.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/token_estimator.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';

/// Parse PDF / textbook / notes text into structured knowledge-base chunks
/// so that later lessons, questions, and embeddings can draw on pre-parsed
/// material (Vision Next-Term §4.1, §4.3).
///
/// This is an off-period prep tool — it is designed to be enqueued via
/// [LlmAgent.enqueuePrepTask] and tracked in [LlmTaskManagerScreen] under its
/// configured prep category.
class IngestPdfToKbTool extends PrepTool {
  static final Logger _logger = const Logger('IngestPdfToKbTool');

  final LlmService _llmService;
  final JevDocumentService? _jev;
  final String _modelId;
  final LlmTaskManager? _taskManager;
  // ignore: unused_field
  final LlmUsageMeter? _usageMeter;
  final PrepBudgetService? _budgetService;
  final SystemMonitorService? _systemMonitor;

  /// Persists parsed chunks so the knowledge base actually grows. Optional for
  /// backwards compatibility with callers that only wanted a dry parse, but
  /// [llmAgentToolsProvider] always supplies it (Vision Next-Term §4.1/§4.3).
  final SourceRepository? _sourceRepository;
  final StudentIdService? _studentIdService;

  IngestPdfToKbTool({
    required LlmService llmService,
    JevDocumentService? jev,
    required String modelId,
    LlmTaskManager? taskManager,
    LlmUsageMeter? usageMeter,
    PrepBudgetService? budgetService,
    SystemMonitorService? systemMonitor,
    SourceRepository? sourceRepository,
    StudentIdService? studentIdService,
  })  : _llmService = llmService,
        _jev = jev,
        _modelId = modelId,
        _taskManager = taskManager,
        _usageMeter = usageMeter,
        _budgetService = budgetService,
        _systemMonitor = systemMonitor,
        _sourceRepository = sourceRepository,
        _studentIdService = studentIdService;

  @override
  String get name => 'ingest_pdf_to_kb';

  @override
  String get description =>
      'Parse PDF or textbook text into structured knowledge-base chunks for '
      'offline reference during lessons. Call this after a student uploads '
      'study materials.';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'textContent': {
            'type': 'string',
            'description': 'Text content extracted from the PDF or document',
          },
          'title': {
            'type': 'string',
            'description':
                'Optional document title. When omitted, the first section '
                'heading or first line of the text is used.',
          },
          'subjectId': {
            'type': 'string',
            'description': 'Subject ID to associate chunks with',
          },
          'topicId': {
            'type': 'string',
            'description': 'Topic ID to associate chunks with',
          },
          'localeName': {
            'type': 'string',
            'description': 'Locale for chunk content',
            'default': 'en',
          },
        },
        'required': ['textContent'],
      };

  @override
  TokenEstimate estimateTokens(
    Map<String, dynamic> args, {
    Map<String, dynamic> context = const {},
  }) {
    // The document text is part of the arguments, so the estimate describes
    // the real payload at both call sites (scheduler stamp and in-execute
    // reservation): the prompt carries the text, and the structured chunks
    // the tool returns mirror it.
    final textContent = args['textContent'] as String? ?? '';
    return TokenEstimator.estimateCall(
      input: {
        'tool': name,
        'description': description,
        'schema': parameters,
        'arguments': args,
      },
      output: {
        'chunks': [
          {
            'content': textContent,
            'title': args['title'],
            'subjectId': AgentTool.subjectIdArg(args),
            'topicId': args['topicId'],
          },
        ],
      },
    );
  }

  @override
  PrepCpuClass get cpuClass => PrepCpuClass.heavy;

  @override
  PrepCategory get prepCategory => PrepCategory.pdfIngestion;

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final textContent = args['textContent'] as String? ?? '';
    final subjectId = AgentTool.subjectIdArg(args);
    final topicId = args['topicId'] as String? ?? '';
    final localeName = args['localeName'] as String? ?? 'en';
    final title = (args['title'] as String?)?.trim() ?? '';

    if (textContent.trim().isEmpty) {
      return {'success': false, 'error': 'textContent is required'};
    }

    // Vision Next-Term §4.3: this is a heavy (CPU + LLM) prep tool. The
    // [IdleExecutor] gates enqueued tasks on [SystemMonitorService.canRunHeavyPrepNow],
    // but the agent can invoke this tool *directly* during conversation, bypassing
    // that queue. Enforce the device gate here too, so a constrained device (low
    // battery, high CPU, battery-saver) never starts an LLM parse it cannot finish.
    // The failure is `deferrable` so an idle queue can retry it once conditions recover.
    if (cpuClass == PrepCpuClass.heavy &&
        _systemMonitor != null &&
        !_systemMonitor.canRunHeavyPrepNow) {
      _logger.w(
        'PDF ingestion deferred: device under load (cpuClass=$cpuClass)',
      );
      return {
        'success': false,
        'error': 'Device constrained: heavy prep deferred until conditions recover',
        'deferrable': true,
        'deferralReason': PrepDeferralReason.systemLoad.name,
      };
    }

    // Vision §4.2: per-subject opt-in. The IdleExecutor gates enqueued tasks,
    // but the agent can invoke this tool directly, so it enforces the gate
    // itself: no LLM call, no token spend, for a subject the student paused.
    final subjectGate = _budgetService;
    if (subjectGate != null &&
        subjectId.isNotEmpty &&
        !subjectGate.isPrepEnabledForSubject(subjectId)) {
      _logger.d(
        'PDF ingestion skipped: subject "$subjectId" disabled by student',
      );
      return {
        'success': false,
        'error': 'Subject $subjectId prep disabled by student',
        'deferrable': true,
        'deferralReason': PrepDeferralReason.subjectDisabled.name,
      };
    }

    // Vision §4.2: respect the preparation budget before spending tokens.
    // Atomic check-and-reserve (issue #1933): the estimate is held while the
    // task runs so a concurrent prep task cannot pass the same cap check.
    final budget = _budgetService;
    final estimate = estimateTokens(args);
    // #3442: reuse the enclosing idle-executor lease when this tool runs as an
    // executor task - only a direct (chat) invocation reserves here.
    final budgetReservation =
        reservePrepBudget(budget, prepCategory, estimate.total);
    if (budget != null && budgetReservation == null) {
      _logger.w(
        'PDF ingestion denied: prep budget exhausted for ${prepCategory.taskTypeKey}',
      );
      return {
        'success': false,
        'error': 'Preparation budget exhausted for pdf_ingestion',
        'deferrable': true,
        'deferralReason': PrepDeferralReason.budgetExhausted.name,
      };
    }

    // Kept for the failure payload: how many chunks were parsed before a
    // later step (persistence) failed, 0 when parsing itself failed.
    var parsedChunkCount = 0;
    try {
      // #405: one shared completion contract - every failure below fails the
      // task (never a done task for a failed ingestion) and success settles
      // it with the actual per-call usage instead of the pre-run estimate.
      final ingestionResult = await runPrepTask(
        taskManager: _taskManager,
        feature: 'pdf_ingestion',
        modelId: _modelId,
        body: () async {
          final result = await _parseText(
            textContent,
            subjectId,
            topicId,
            localeName,
          );
          if (result.isFailure) {
            // Unparseable/empty LLM output (or a failed LLM call) must not
            // be reported as a successful ingestion of zero chunks.
            return Result.failure(
              result.error ?? 'Failed to parse document into chunks',
            );
          }
          final chunks = result.data ?? const <Map<String, String>>[];
          parsedChunkCount = chunks.length;

          // Vision Next-Term §4.1/§4.3: the parsed chunks must become a
          // durable knowledge-base artefact, not just a token count. Without
          // this, the mentor's `search_sources`/RAG can never retrieve what
          // it just parsed.
          var sourceId = '';
          if (_sourceRepository != null && chunks.isNotEmpty) {
            final persisted = await _persistKnowledgeBase(
              chunks: chunks,
              rawText: textContent,
              title: title,
              subjectId: subjectId,
              topicId: topicId,
              localeName: localeName,
            );
            // A repository is wired in production, so a successful run must
            // yield a non-empty sourceId. A persistence result that succeeds
            // with no source id (or fails outright) is a failure, never a
            // reported successful ingestion of nothing.
            if (persisted.isFailure) {
              return Result.failure(
                persisted.error ?? 'Knowledge-base persistence failed',
              );
            }
            sourceId = persisted.data ?? '';
            if (sourceId.isEmpty) {
              return Result.failure(
                'Knowledge-base persistence returned no source',
              );
            }
          }

          return Result.success((
            chunkCount: chunks.length,
            sourceId: sourceId,
          ));
        },
      );

      if (ingestionResult.isFailure) {
        final error = ingestionResult.error ?? 'PDF ingestion failed';
        _logger.w('PDF ingestion failed: $error');
        return {
          'success': false,
          'error': error,
          'chunkCount': parsedChunkCount,
          'sourceId': '',
          'subjectId': subjectId,
          'topicId': topicId,
        };
      }
      final outcome = ingestionResult.data!;

      return {
        'success': true,
        'chunkCount': outcome.chunkCount,
        'sourceId': outcome.sourceId,
        'subjectId': subjectId,
        'topicId': topicId,
      };
    } catch (e) {
      _logger.w('PDF ingestion failed: $e', e);
      return {'success': false, 'error': e.toString()};
    } finally {
      budgetReservation?.release();
    }
  }

  /// Persists parsed chunks as a student-owned [Source] so chunk search and
  /// proactive mentor RAG can retrieve them. Returns the created source id,
  /// or a failure when no usable chunk can be persisted — an empty success
  /// here would let the caller report a successful ingestion of nothing.
  Future<Result<String>> _persistKnowledgeBase({
    required List<Map<String, String>> chunks,
    required String rawText,
    required String title,
    required String subjectId,
    required String topicId,
    required String localeName,
  }) async {
    final repository = _sourceRepository;
    if (repository == null) return Result.success('');

    final idService = _studentIdService;
    if (idService == null) {
      _logger.w('Cannot persist knowledge base: no student id service');
      return Result.failure('Unable to resolve studentId');
    }
    // A failed/empty student id is an error, never a query id.
    final (studentId: studentId, error: readError) = AgentTool.readStudentId(
      idService.getStudentId(),
      tool: name,
    );
    if (readError != null) {
      return Result.failure(
        readError['error'] as String? ?? 'Unable to resolve studentId',
      );
    }

    final sourceChunks = <SourceChunk>[];
    for (final chunk in chunks) {
      final heading = (chunk['heading'] ?? '').trim();
      final content = (chunk['content'] ?? '').trim();
      if (heading.isEmpty && content.isEmpty) continue;
      sourceChunks.add(SourceChunk(
        chunkIndex: sourceChunks.length,
        heading: heading.isEmpty ? null : heading,
        text: heading.isEmpty ? content : '$heading\n$content',
      ));
    }
    final body = sourceChunks.map((chunk) => chunk.text).join('\n\n');
    final contentHash = sha256.convert(utf8.encode(rawText)).toString();

    // Dedupe within this student's sources before spending storage (and
    // future retrieval noise) on a document that is already ingested: a
    // deferred/repeated mentor run must return the existing source id, not a
    // second copy of the same source and chunks (#1419).
    final existing = await repository.getByStudent(studentId!);
    if (existing.isFailure) {
      // Best effort: a failed lookup must not lose the newly parsed document.
      _logger.w(
        'Knowledge-base duplicate check failed for $studentId; proceeding',
        existing.error,
      );
    } else {
      for (final candidate in existing.data ?? const <Source>[]) {
        if (candidate.contentHash == contentHash) {
          _logger.d(
            'Knowledge base already ingested: reusing ${candidate.id} '
            'for $studentId',
          );
          return Result.success(candidate.id);
        }
      }
    }

    final source = Source(
      id: IdGenerator.generate('src'),
      title: _resolveTitle(title, sourceChunks, rawText),
      type: SourceType.textbook,
      content: rawText,
      subjectId: subjectId,
      topicId: topicId,
      studentId: studentId,
      language: localeName,
      processingStatus: ProcessingStatus.completed.name,
      extractedText: body,
      extractionMethod: 'agent_kb_parse',
      chunks: jsonEncode(sourceChunks.map((chunk) => chunk.toJson()).toList()),
      createdAt: DateTime.now(),
      contentHash: contentHash,
    );

    final saved = await repository.create(source);
    if (saved.isFailure) {
      _logger.w(
        'Failed to save knowledge-base source ${source.id}',
        saved.error,
      );
      return Result.failure(saved.error ?? 'Failed to save knowledge base');
    }
    _logger.d(
      'Knowledge base persisted: ${source.id} (${sourceChunks.length} chunks)',
    );
    return Result.success(source.id);
  }

  /// Prefers the caller-supplied document title, then the first section
  /// heading, then the first non-empty line of the source text. Content-derived
  /// so no hardcoded English title reaches the student's source library.
  String _resolveTitle(
    String title,
    List<SourceChunk> chunks,
    String rawText,
  ) {
    if (title.isNotEmpty) return _boundedTitle(title);
    for (final chunk in chunks) {
      final heading = chunk.heading?.trim() ?? '';
      if (heading.isNotEmpty) return _boundedTitle(heading);
    }
    for (final line in rawText.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty) return _boundedTitle(trimmed);
    }
    return '';
  }

  String _boundedTitle(String text) {
    const maxLength = 80;
    if (text.length <= maxLength) return text;
    return '${text.substring(0, maxLength).trimRight()}…';
  }

  // Only propose lossless splits of short, visibly structured material.
  // Jev verifies boundaries. It never writes headings or changes the text.
  List<Map<String, String>>? _proposedSections(String text) {
    if (text.length > 12000) return null;
    final blocks = text.trim().split(RegExp(r'\r?\n[ \t]*\r?\n+'));
    if (blocks.length < 2 || blocks.length > 24) return null;
    final sections = <Map<String, String>>[];
    for (final block in blocks) {
      final line = block.indexOf('\n');
      if (line <= 0 || line > 120) return null;
      final heading = block.substring(0, line).trim();
      final content = block.substring(line + 1).trim();
      if (heading.isEmpty || content.isEmpty || block.length > 3000) return null;
      sections.add({'heading': heading, 'content': content});
    }
    return sections;
  }

  Future<Result<List<Map<String, String>>>> _parseText(
    String textContent,
    String subjectId,
    String topicId,
    String localeName,
  ) async {
    if (_jev != null) {
      final sections = _proposedSections(textContent);
      if (sections != null) {
        final confirmation = await _jev.confirmSections(sections);
        if (confirmation.data == true) return Result.success(sections);
      }
    }

    final prompt = 'Parse the following text into structured knowledge-base '
        'chunks. Return ONLY a JSON array of objects, each with '
        '"heading" and "content" fields. Split by natural sections. '
        'No extra text.\n\nText:\n$textContent';

    final llmResult = await _llmService.chat(
      message: prompt,
      modelId: _modelId,
      localeName: localeName,
      feature: 'pdf_ingestion',
      taskType: prepCategory.taskTypeKey,
    );

    if (llmResult.isFailure) {
      return Result.failure(llmResult.error ?? 'LLM call failed');
    }

    return _parseChunks(llmResult.data ?? '');
  }

  /// Parses the LLM response into usable chunks. A non-empty response that
  /// does not decode to a list of chunk maps, and a list that yields zero
  /// usable chunks (both heading and content empty), are failures — the
  /// caller has already rejected empty input text, so returning success
  /// with zero chunks would falsely report a completed ingestion.
  Result<List<Map<String, String>>> _parseChunks(String response) {
    Object? decoded;
    try {
      final cleaned = response
          .replaceAll(RegExp(r'^```(?:json)?\s*', multiLine: true), '')
          .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
          .trim();
      decoded = jsonDecode(cleaned);
    } catch (e) {
      _logger.w('Failed to parse KB chunk JSON: $e', e);
      return Result.failure('LLM returned unparseable chunk JSON: $e');
    }
    if (decoded is! List) {
      _logger.w(
        'Failed to parse KB chunk JSON: expected a JSON array, '
        'got ${decoded.runtimeType}',
      );
      return Result.failure(
        'LLM returned unparseable chunk JSON: expected a JSON array '
        'of {"heading","content"} objects',
      );
    }
    final chunks = decoded
        .whereType<Map>()
        .map((m) => {
              'heading': m['heading']?.toString() ?? '',
              'content': m['content']?.toString() ?? '',
            })
        .where((c) =>
            c['heading']!.trim().isNotEmpty ||
            c['content']!.trim().isNotEmpty)
        .toList();
    if (chunks.isEmpty) {
      _logger.w(
        'Failed to parse KB chunk JSON: no usable chunks in LLM response',
      );
      return Result.failure('LLM returned no usable chunks for the document');
    }
    return Result.success(chunks);
  }
}
