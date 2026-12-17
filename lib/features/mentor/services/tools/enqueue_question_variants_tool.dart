import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart'
    show PrepDeferralReason;
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/token_estimator.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/services/question_variant_service.dart';

/// Generate concept-preserving, value-varying question variants as an
/// off-period prep task (Vision Next-Term §4.1, §4.3).
///
/// Enqueues variant generation for a specific question so that spaced
/// repetition can re-test the same concept with different values.
class EnqueueQuestionVariantsTool extends PrepTool {
  static final Logger _logger = const Logger('EnqueueQuestionVariantsTool');

  /// Default number of variants when the caller does not specify `count`.
  static const int defaultVariantCount = 3;

  /// Hard upper bound for `count`. The LLM may request an arbitrarily large
  /// number, but generation (and the prep-budget charge) must stay bounded,
  /// so requests above this are clamped before any LLM call.
  static const int maxVariantCount = 5;

  /// Clamps a requested variant [count] into the supported 1..[maxVariantCount]
  /// range.
  static int clampedVariantCount(int count) =>
      count.clamp(1, maxVariantCount);

  final QuestionVariantService _variantService;
  final QuestionRepository _questionRepo;
  final LlmTaskManager? _taskManager;
  // ignore: unused_field
  final LlmUsageMeter? _usageMeter;
  final PrepBudgetService? _budgetService;

  EnqueueQuestionVariantsTool({
    required QuestionVariantService variantService,
    required QuestionRepository questionRepo,
    LlmTaskManager? taskManager,
    LlmUsageMeter? usageMeter,
    PrepBudgetService? budgetService,
  })  : _variantService = variantService,
        _questionRepo = questionRepo,
        _taskManager = taskManager,
        _usageMeter = usageMeter,
        _budgetService = budgetService;

  @override
  String get name => 'enqueue_question_variants';

  @override
  String get description =>
      'Generate concept-preserving, value-varying variants of an existing '
      'question for adaptive practice and spaced repetition.';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'questionId': {
            'type': 'string',
            'description': 'ID of the source question to variant',
          },
          'count': {
            'type': 'integer',
            'description':
                'Number of variants to generate (1-$maxVariantCount; '
                'larger requests are clamped)',
            'minimum': 1,
            'maximum': maxVariantCount,
            'default': defaultVariantCount,
          },
        },
        'required': ['questionId'],
      };

  @override
  TokenEstimate estimateTokens(
    Map<String, dynamic> args, {
    Map<String, dynamic> context = const {},
  }) {
    final count = clampedVariantCount(
      AgentTool.intArg(args, 'count') ?? defaultVariantCount,
    );
    // At execution time the fetched source question is the best description
    // of what the model must return (one variant per requested count); the
    // enqueue-time call only has the arguments.
    final source = context['source'];
    // Price the effective invocation: an over-limit request is clamped, so
    // it must not be charged (or discounted) by the raw requested number.
    final effectiveArgs = {...args, 'count': count};
    return TokenEstimator.estimateCall(
      input: {
        'tool': name,
        'description': description,
        'schema': parameters,
        'arguments': effectiveArgs,
        'instruction': 'Generate $count concept-preserving, value-varying '
            'variants of the source question.',
        if (source != null) 'source': source,
      },
      output: {
        'variants': List<Object?>.filled(count, source ?? effectiveArgs),
      },
    );
  }

  @override
  PrepCpuClass get cpuClass => PrepCpuClass.heavy;

  @override
  PrepCategory get prepCategory => PrepCategory.questionVariants;

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final questionId = args['questionId'] as String? ?? '';
    final requestedCount =
        AgentTool.intArg(args, 'count') ?? defaultVariantCount;

    if (questionId.isEmpty) {
      return {'success': false, 'error': 'questionId is required'};
    }
    if (requestedCount <= 0) {
      return {'success': false, 'error': 'count must be a positive integer'};
    }
    // Bound the request before any LLM call or budget charge: an
    // over-limit count is clamped, never passed through to generation.
    final count = clampedVariantCount(requestedCount);
    if (count != requestedCount) {
      _logger.w(
        'Question variant count $requestedCount clamped to $count '
        '(max $maxVariantCount)',
      );
    }
    // Fetch the source question before creating an LlmTask so the per-subject
    // opt-in gate can be consulted before any task is registered. A subject
    // the student has paused must never appear as a running/failed prep job in
    // the task-manager portal (Vision §4.2). Mirrors the guard pattern in
    // IngestPdfToKbTool and PreGenerateLessonTool. The question also lets the
    // budget charge describe the real payload (count variants shaped like the
    // source) instead of a fixed per-feature fee.
    final fetchResult = await _questionRepo.get(questionId);
    final question = fetchResult.data;

    if (question == null) {
      return {'success': false, 'error': 'Question not found: $questionId'};
    }

    // Vision §4.2: per-subject opt-in. The question carries its subjectId;
    // if the student toggled that syllabus off, skip variant generation
    // entirely — no LLM call, no token spend, no task created.
    final budget = _budgetService;
    if (budget != null &&
        question.subjectId.isNotEmpty &&
        !budget.isPrepEnabledForSubject(question.subjectId)) {
      _logger.d(
        'Question variant generation skipped: subject "${question.subjectId}" disabled by student',
      );
      return {
        'success': false,
        'error': 'Subject ${question.subjectId} prep disabled by student',
        'deferrable': true,
        'deferralReason': PrepDeferralReason.subjectDisabled.name,
      };
    }

    final estimate = estimateTokens(
      args,
      context: {'source': question.toJson()},
    );

    // Vision §4.2: respect the preparation budget before spending tokens.
    // Atomic check-and-reserve (issue #1933): the estimate is held while the
    // task runs so a concurrent prep task cannot pass the same cap check.
    // #3442: reuse the enclosing idle-executor lease when this tool runs as an
    // executor task - only a direct (chat) invocation reserves here.
    final budgetReservation =
        reservePrepBudget(budget, prepCategory, estimate.total);
    if (budget != null && budgetReservation == null) {
      _logger.w(
        'Question variant generation denied: prep budget exhausted for ${prepCategory.taskTypeKey}',
      );
      return {
        'success': false,
        'error': 'Preparation budget exhausted for question_variants',
        'deferrable': true,
        'deferralReason': PrepDeferralReason.budgetExhausted.name,
      };
    }

    try {
      // #405: one shared completion contract - the task is failed on a
      // failed generation and completed with the actual per-call usage on
      // success, never with the pre-run estimate.
      final variantResult = await runPrepTask(
        taskManager: _taskManager,
        feature: 'question_variants',
        modelId: 'variant_generation',
        body: () => _generateVariants(question, count),
      );
      if (variantResult.isFailure) {
        return {
          'success': false,
          'error': variantResult.error ?? 'Variant generation failed',
        };
      }

      final variants = variantResult.data ?? [];

      return {
        'success': true,
        'count': count,
        'variantCount': variants.length,
        'variantIds': variants.map((v) => v.id).toList(),
        'sourceQuestionId': questionId,
      };
    } catch (e) {
      _logger.w('Question variant generation failed: $e', e);
      return {'success': false, 'error': e.toString()};
    } finally {
      budgetReservation?.release();
    }
  }

  Future<Result<List<Question>>> _generateVariants(
    Question source,
    int count,
  ) {
    return _variantService.generateVariants(
      source,
      count: count,
      taskType: prepCategory.taskTypeKey,
    );
  }
}
