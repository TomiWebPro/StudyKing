import 'dart:convert';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/jev_document_service.dart';
import 'package:studyking/core/utils/classifier_choice.dart';
import 'package:studyking/core/utils/element_wise_decode.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/untrusted_content.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class ChunkedContentProcessor {
  final LlmService _llmService;
  final JevDocumentService? _jev;
  final String _localeName;
  final String _feature;
  static final Logger _logger = const Logger('ChunkedContentProcessor');

  static const int maxCharsPerChunk = 3000;

  /// Classifier names recorded in [ClassificationResult.classifier] and
  /// persisted as `Source.topicClassifier`.
  static const String classifierJev = 'jev';
  static const String classifierLlm = 'llm';
  static const int _parallelBatchSize = 3;
  static const Duration _delayBetweenBatches = Duration(milliseconds: 500);

  /// Per-chunk question cap (K). A single dense page can yield hundreds of
  /// questions from one LLM call; we keep at most this many per chunk so token
  /// spend and the question bank are bounded. The cap is applied AFTER
  /// validation and dedupe (#1776) so invalid/duplicate items never consume
  /// it; overflow beyond the cap is dropped (not queued).
  static const int maxQuestionsPerChunk = 8;

  /// Per-source question cap (M). Total valid, unique questions kept for a
  /// single source across all chunks; once reached, remaining chunks are
  /// skipped (early break saves tokens). Overflow is dropped, not queued.
  static const int maxQuestionsPerSource = 48;

  /// Question types accepted by the default structural validator. Mirrors
  /// ContentPipeline's default allowed types; callers that need custom
  /// rules pass their own validator to [generateQuestionsFromChunks].
  static const List<String> _defaultAllowedTypes = [
    'singleChoice',
    'multiChoice',
    'typedAnswer',
    'mathExpression',
    'essay',
    'canvas',
    'graphDrawing',
    'stepByStep',
    'fileUpload',
    'audioRecording',
  ];

  /// Structural validity check mirroring ContentPipeline's default rules
  /// (non-empty text/explanation, known type, choice options + correct
  /// answer present, correct answer present for typed/essay types).
  /// Used only when no caller-supplied validator is given.
  static bool isStructurallyValidQuestion(Map<String, dynamic> qData) {
    final text = qData['text'] as String? ?? '';
    if (text.isEmpty) return false;
    final typeStr = qData['type'] as String? ?? 'singleChoice';
    if (!_defaultAllowedTypes.contains(typeStr)) return false;
    switch (typeStr) {
      case 'singleChoice':
        final options =
            (qData['options'] as List<dynamic>?)?.cast<String>() ?? [];
        if (options.length < 2) return false;
        final correctAnswer = qData['correctAnswer'] as String? ?? '';
        if (correctAnswer.isEmpty) return false;
        if (!options.any((o) => o.normalized == correctAnswer.normalized)) {
          return false;
        }
        break;
      case 'multiChoice':
        // Multi-answer keys are separator-joined; their normalization is
        // owned by the multi-answer pipeline (#1967), so keep exact
        // membership here until that lands.
        final options =
            (qData['options'] as List<dynamic>?)?.cast<String>() ?? [];
        if (options.length < 2) return false;
        final correctAnswer = qData['correctAnswer'] as String? ?? '';
        if (correctAnswer.isEmpty) return false;
        if (!options.contains(correctAnswer)) return false;
        break;
      case 'typedAnswer':
      case 'mathExpression':
      case 'essay':
        final correctAnswer = qData['correctAnswer'] as String? ?? '';
        if (correctAnswer.isEmpty) return false;
        break;
      default:
        break;
    }
    final explanation = qData['explanation'] as String? ?? '';
    if (explanation.isEmpty) return false;
    return true;
  }

  /// Maximum number of retry attempts for transient LLM failures (e.g. 429
  /// rate-limit, timeouts). Per-chunk failures that exhaust retries are
  /// counted in [failedChunkCount] so the pipeline can surface partial
  /// results instead of silently marking everything `completed`.
  final int _maxRetryAttempts;
  final Duration _retryInitialDelay;

  /// Number of chunks that failed all retry attempts during the current
  /// processing run. Reset by [reset].
  int failedChunkCount = 0;

  ChunkedContentProcessor({
    required LlmService llmService,
    JevDocumentService? jev,
    required String localeName,
    int maxRetryAttempts = 3,
    Duration retryInitialDelay = const Duration(milliseconds: 500),
    String feature = 'pdf_ingestion',
  })  : _llmService = llmService,
        _jev = jev,
        _localeName = localeName,
        _maxRetryAttempts = maxRetryAttempts,
        _retryInitialDelay = retryInitialDelay,
        _feature = feature;

  List<SourceChunk> splitIntoChunks(String text) {
    if (text.isEmpty) return [];
    if (text.length <= maxCharsPerChunk) {
      return [
        SourceChunk(chunkIndex: 0, text: text),
      ];
    }

    final chunks = <SourceChunk>[];
    final sections = _splitBySections(text);

    if (sections.length > 1) {
      var currentBuffer = StringBuffer();

      void flushBuffer() {
        if (currentBuffer.isEmpty) return;
        chunks.add(SourceChunk(
          chunkIndex: chunks.length,
          text: currentBuffer.toString().trim(),
          heading: _extractLeadingHeading(currentBuffer.toString()),
        ));
        currentBuffer = StringBuffer();
      }

      for (var i = 0; i < sections.length; i++) {
        final section = sections[i];
        // A single section longer than the ceiling would otherwise be
        // emitted whole (#2335): flush any pending buffer, then hard-split
        // the section so every produced chunk respects maxCharsPerChunk.
        // Order is preserved and every piece keeps the section heading.
        if (section.length > maxCharsPerChunk) {
          flushBuffer();
          final heading = _extractLeadingHeading(section);
          for (final piece in _hardSplitText(section)) {
            chunks.add(SourceChunk(
              chunkIndex: chunks.length,
              text: piece,
              heading: heading,
            ));
          }
          continue;
        }
        // Sections are trimmed by _splitBySections, so packing must
        // re-add the boundary between them: writing sections back to
        // back glued a heading onto the previous section's last line
        // (#2150). The separator is charged against the size ceiling.
        final separatorLength = currentBuffer.isEmpty ? 0 : 2;
        if (currentBuffer.length + separatorLength + section.length >
                maxCharsPerChunk &&
            currentBuffer.isNotEmpty) {
          flushBuffer();
        }
        if (currentBuffer.isNotEmpty) currentBuffer.write('\n\n');
        currentBuffer.write(section);
      }

      flushBuffer();
    } else {
      for (final piece in _hardSplitText(text)) {
        chunks.add(SourceChunk(
          chunkIndex: chunks.length,
          text: piece,
        ));
      }
    }

    for (var i = 0; i < chunks.length; i++) {
      if (chunks[i].chunkIndex != i) {
        chunks[i] = SourceChunk(
          chunkIndex: i,
          pageStart: chunks[i].pageStart,
          pageEnd: chunks[i].pageEnd,
          text: chunks[i].text,
          heading: chunks[i].heading,
        );
      }
    }

    assert(
      chunks.every((c) => c.text.length <= maxCharsPerChunk),
      'splitIntoChunks produced a chunk over $maxCharsPerChunk characters',
    );
    return chunks;
  }

  /// Newline-aware hard split used for text/sections longer than
  /// [maxCharsPerChunk]: each window ends at the last newline past the
  /// halfway point when one exists, otherwise at the size ceiling.
  /// Returned pieces are trimmed, non-empty, in order, and each is at
  /// most [maxCharsPerChunk] characters.
  List<String> _hardSplitText(String text) {
    final pieces = <String>[];
    var start = 0;
    while (start < text.length) {
      var end = start + maxCharsPerChunk;
      if (end < text.length) {
        final lastNewline = text.lastIndexOf('\n', end);
        if (lastNewline > start + maxCharsPerChunk ~/ 2) {
          end = lastNewline + 1;
        }
      } else {
        end = text.length;
      }

      final piece = text.substring(start, end).trim();
      if (piece.isNotEmpty) pieces.add(piece);
      start = end;
    }
    return pieces;
  }

  /// Markdown structure the document proves itself: ATX headers
  /// (#..######) and Setext headers (a text line followed by === or ---).
  /// This is the only *syntactic* section boundary (#2155).
  // Zero-width (`^` anchored, never consuming the preceding newline):
  // split() drops whatever the pattern matches, so a `(?:^|\n)` prefix ate
  // the newline before a heading and packing glued them (#2150).
  static final _markdownHeadingPattern = RegExp(
    r'^(?=#{1,6}\s|.{1,80}\n={3,}|.{1,80}\n-{3,})',
    multiLine: true,
  );

  static final _atxHeadingRegex = RegExp(r'^#{1,6}\s+(.+)$');

  /// A numbered line: ASCII digits and dots only, so the same rule applies in
  /// every locale. Group 1 is the number marker, group 2 the remainder.
  static final _numberedLineRegex =
      RegExp(r'^(\d{1,8}(?:\.\d{1,8})+)\.?[ \t]+(\S.*)$');

  /// Splits [text] into sections at boundaries the document itself proves.
  ///
  /// Only Markdown ATX/Setext structure and lines accepted by
  /// [_classifyPlainTextHeading] start a section. Ambiguous lines (for
  /// example decimal-led prose such as `3.14 is the value of pi.`) stay in
  /// the current section, so prose is never split or labeled as a numbered
  /// heading (#2155).
  List<String> _splitBySections(String text) {
    final markdownSections = text
        .split(_markdownHeadingPattern)
        .where((s) => s.trim().isNotEmpty);

    final sections = <String>[];
    for (final markdownSection in markdownSections) {
      final buffer = <String>[];

      void flush() {
        final section = buffer.join('\n').trim();
        if (section.isNotEmpty) sections.add(section);
        buffer.clear();
      }

      for (final line in markdownSection.split('\n')) {
        if (buffer.isNotEmpty && _classifyPlainTextHeading(line) != null) {
          flush();
        }
        buffer.add(line);
      }
      flush();
    }
    return sections;
  }

  String? _extractLeadingHeading(String text) {
    _HeadingCandidate? best;
    for (final line in text.split('\n').take(3)) {
      final candidate = _classifyPlainTextHeading(line);
      if (candidate != null &&
          (best == null || candidate.confidence > best.confidence)) {
        best = candidate;
      }
    }
    return best?.heading;
  }

  /// The single locale-agnostic classifier for plain-text heading candidates
  /// (#2155).
  ///
  /// Accepts only structure the line itself proves:
  /// - Markdown ATX (`#..######`) - the document's own markup;
  /// - multi-level section numbering (`2.3.4 Deep Dive`) - digits and dots are
  ///   script/locale independent, and prose does not start a line with two
  ///   dotted sub-levels;
  /// - a short ALL-CAPS line in a cased script, as a typographic style.
  ///
  /// A single dotted number (`3.14`, `1.1`) is ambiguous between a decimal and
  /// a section number, so it returns null: the line stays in the chunk body
  /// and never becomes a guessed heading. No language keyword table or
  /// per-format shape regex is consulted.
  _HeadingCandidate? _classifyPlainTextHeading(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return null;

    final atx = _atxHeadingRegex.firstMatch(trimmed);
    if (atx != null) {
      final title = atx.group(1)!.trim();
      if (title.isEmpty) return null;
      return _HeadingCandidate(title, 1);
    }

    final numbered = _numberedLineRegex.firstMatch(trimmed);
    if (numbered != null) {
      final marker = numbered.group(1)!;
      final title = numbered.group(2)!.trim();
      final depth = '.'.allMatches(marker).length;
      // depth 1 ("3.14", "1.1") is a decimal as easily as a section number;
      // only two or more sub-levels are structure prose does not produce.
      if (depth < 2 || title.isEmpty) return null;
      return _HeadingCandidate(title, depth >= 3 ? 0.9 : 0.8);
    }

    if (trimmed.length < 100 && _isAllCapsStyle(trimmed)) {
      return _HeadingCandidate(trimmed, 0.5);
    }
    return null;
  }

  /// True only when [text] contains cased letters and all of them are
  /// uppercase. Uncased scripts (CJK, Arabic, ...) compare equal under both
  /// cases and must not be treated as all-caps headings (#2592).
  static bool _isAllCapsStyle(String text) =>
      text == text.toUpperCase() && text != text.toLowerCase();

  Future<ClassificationResult> classifyChunks({
    required List<SourceChunk> chunks,
    required List<String> possibleTopics,
    required String modelId,
    required String subjectId,
  }) async {
    if (chunks.isEmpty) return ClassificationResult(topicId: '', confidence: 0);
    if (possibleTopics.isEmpty && _jev == null) {
      return ClassificationResult(topicId: '', confidence: 0);
    }
    final boilerplate = <SourceChunk>{};
    final jevTally = _ClassifierTally();
    final llmTally = _ClassifierTally();
    // Keep every chunk's own answer (#2232): the majority winner is only the
    // source-level topic, not what each chunk was actually classified as.
    final chunkTopics = List<String>.filled(chunks.length, '');
    final l10n = lookupAppLocalizations(Locale(_localeName));

    for (var i = 0; i < chunks.length; i += _parallelBatchSize) {
      if (_cancelled) break;
      final batchEnd = (i + _parallelBatchSize).clamp(0, chunks.length);
      final batch = chunks.sublist(i, batchEnd);

      final results = await Future.wait(
        batch.map(
          (chunk) => _classifyChunk(
            chunk: chunk,
            possibleTopics: possibleTopics,
            modelId: modelId,
            boilerplate: boilerplate,
            l10n: l10n,
          ),
        ),
      );

      // Every answer is a validated structured choice over the candidate
      // keys (never scraped prose), resolved to the canonical title by key
      // equality and counted under the classifier that produced it. Jev and
      // the LLM answer through the same contract, so their votes are
      // comparable and "Biology" and "biology." cannot become two rival
      // votes for the same topic (#3304).
      for (var j = 0; j < results.length; j++) {
        final result = results[j];
        if (result == null) continue;
        chunkTopics[i + j] = result.answer ?? '';
        // A chunk Jev marked as boilerplate is excluded from the study
        // content below, so it must neither vote for a topic nor dilute the
        // confidence denominator (#3799).
        if (boilerplate.contains(result.chunk)) continue;
        final tally = result.fromJev ? jevTally : llmTally;
        tally.attempted++;
        final answer = result.answer;
        if (answer == null) continue;
        tally.votes[answer] = (tally.votes[answer] ?? 0) + 1;
      }

      if (batchEnd < chunks.length) {
        await Future.delayed(_delayBetweenBatches);
      }
    }

    // Never filter away an entire document. The original source and its
    // chunk indices are retained for citations and reprocessing.
    final studyChunks =
        boilerplate.isEmpty || boilerplate.length == chunks.length
        ? chunks
        : chunks.where((c) => !boilerplate.contains(c)).toList();
    // Boilerplate chunks are not study content, so they are not part of the
    // confidence denominator either (#3799). When every chunk is boilerplate
    // the fallback above keeps them for citations; no chunk then votes, so the
    // early return below reports no topic instead of dividing by zero.
    final votingChunkCount = chunks.length - boilerplate.length;

    final votes = <String, int>{};
    for (final tally in [jevTally, llmTally]) {
      for (final entry in tally.votes.entries) {
        votes[entry.key] = (votes[entry.key] ?? 0) + entry.value;
      }
    }
    // Keep the per-chunk answers positional over the chunks that are actually
    // used downstream ([studyChunks]) so boilerplate filtering cannot shift
    // one chunk's answer onto its neighbour (#2232).
    final studyChunkTopics = identical(studyChunks, chunks)
        ? chunkTopics
        : <String>[
            for (var i = 0; i < chunks.length; i++)
              if (!boilerplate.contains(chunks[i])) chunkTopics[i],
          ];
    if (votes.isEmpty || votingChunkCount == 0) {
      return ClassificationResult(
        topicId: '',
        confidence: 0,
        chunkTopics: studyChunkTopics,
        studyChunks: studyChunks,
      );
    }

    // Deterministic winner: most votes first, ties break on the topic
    // name (Dart's sort is not stable, so insertion order must not win).
    final sortedVotes = votes.entries.toList()
      ..sort((a, b) {
        final byValue = b.value.compareTo(a.value);
        if (byValue != 0) return byValue;
        return a.key.compareTo(b.key);
      });

    final winningTopic = sortedVotes.first.key;
    final winningVotes = sortedVotes.first.value;
    // Denominator is every voting chunk attempted, not only successful
    // votes: failed/empty classifications count against confidence, so a run
    // where most chunks failed cannot be persisted as high-confidence (#2337).
    // Boilerplate chunks are not study content and never vote, so they are
    // excluded here as well (#3799).
    // This is the ONE meaning persisted as topicConfidence: the share of
    // attempted chunks that agreed on the persisted topic - never a
    // classifier's self-reported probability (#3304).
    final confidence = winningVotes / votingChunkCount;
    final provenance = [
      if (jevTally.votesFor(winningTopic) > 0) classifierJev,
      if (llmTally.votesFor(winningTopic) > 0) classifierLlm,
    ].join('+');
    _logger.d(
      'Chunk classification: "$winningTopic" $winningVotes/$votingChunkCount '
      'chunks (jev ${jevTally.votesFor(winningTopic)}/${jevTally.attempted}, '
      'llm ${llmTally.votesFor(winningTopic)}/${llmTally.attempted})',
    );

    return ClassificationResult(
      topicId: winningTopic,
      studyChunks: studyChunks,
      confidence: confidence,
      chunkTopics: studyChunkTopics,
      classifier: provenance,
      classifierTallies: {
        if (jevTally.attempted > 0)
          classifierJev: (
            votes: jevTally.votesFor(winningTopic),
            attempted: jevTally.attempted,
          ),
        if (llmTally.attempted > 0)
          classifierLlm: (
            votes: llmTally.votesFor(winningTopic),
            attempted: llmTally.attempted,
          ),
      },
    );
  }

  /// Multi-topic variant of [classifyChunks]: aggregates per-chunk votes and
  /// returns ALL matched topics sorted by vote share (descending), capped at
  /// [maxTopics]. Each chunk votes at most once per classifier answer, and
  /// answers are already canonical candidate titles resolved by exact key
  /// equality in [_classifyChunk] - no substring matching ever runs here.
  Future<MultiClassificationResult> classifyChunksMulti({
    required List<SourceChunk> chunks,
    required List<String> possibleTopics,
    required String modelId,
    required String subjectId,
    int maxTopics = 3,
  }) async {
    if (chunks.isEmpty || (possibleTopics.isEmpty && _jev == null)) {
      return MultiClassificationResult(
        topicNames: const [],
        confidences: const {},
      );
    }
    final boilerplate = <SourceChunk>{};
    final jevTally = _ClassifierTally();
    final llmTally = _ClassifierTally();
    final chunkTopics = List<String>.filled(chunks.length, '');
    final l10n = lookupAppLocalizations(Locale(_localeName));

    for (var i = 0; i < chunks.length; i += _parallelBatchSize) {
      if (_cancelled) break;
      final batchEnd = (i + _parallelBatchSize).clamp(0, chunks.length);
      final batch = chunks.sublist(i, batchEnd);

      final results = await Future.wait(
        batch.map(
          (chunk) => _classifyChunk(
            chunk: chunk,
            possibleTopics: possibleTopics,
            modelId: modelId,
            boilerplate: boilerplate,
            l10n: l10n,
          ),
        ),
      );

      for (var j = 0; j < results.length; j++) {
        final result = results[j];
        if (result == null) continue;
        chunkTopics[i + j] = result.answer ?? '';
        final tally = result.fromJev ? jevTally : llmTally;
        tally.attempted++;
        final answer = result.answer;
        if (answer == null) continue;
        tally.votes[answer] = (tally.votes[answer] ?? 0) + 1;
      }

      if (batchEnd < chunks.length) {
        await Future.delayed(_delayBetweenBatches);
      }
    }

    final studyChunks =
        boilerplate.isEmpty || boilerplate.length == chunks.length
        ? chunks
        : chunks.where((c) => !boilerplate.contains(c)).toList();

    final votes = <String, int>{};
    for (final tally in [jevTally, llmTally]) {
      for (final entry in tally.votes.entries) {
        votes[entry.key] = (votes[entry.key] ?? 0) + entry.value;
      }
    }
    final studyChunkTopics = boilerplate.isEmpty || boilerplate.length == chunks.length
        ? chunkTopics
        : [
            for (var idx = 0; idx < chunks.length; idx++)
              if (!boilerplate.contains(chunks[idx])) chunkTopics[idx],
          ];
    if (votes.isEmpty) {
      return MultiClassificationResult(
        topicNames: const [],
        confidences: const {},
        studyChunks: studyChunks,
        chunkTopics: studyChunkTopics,
      );
    }

    final total = votes.values.reduce((a, b) => a + b);
    final sorted = votes.entries.toList()
      ..sort((a, b) {
        final byValue = b.value.compareTo(a.value);
        if (byValue != 0) return byValue;
        return a.key.compareTo(b.key);
      });
    final capped = sorted.take(maxTopics).toList();
    final confidences = <String, double>{
      for (final e in capped) e.key: e.value / total,
    };
    final provenance = [
      if (capped.any((e) => jevTally.votesFor(e.key) > 0)) classifierJev,
      if (capped.any((e) => llmTally.votesFor(e.key) > 0)) classifierLlm,
    ].join('+');
    return MultiClassificationResult(
      topicNames: [for (final e in capped) e.key],
      confidences: confidences,
      studyChunks: studyChunks,
      classifier: provenance,
      chunkTopics: studyChunkTopics,
    );
  }

  /// One chunk's classifier answer plus which classifier produced it, or
  /// null when cancellation stopped the chunk before any classifier ran.
  /// Carries the [chunk] back so the caller can tell whether it was flagged
  /// as boilerplate and must be left out of the vote tally (#3799).
  Future<({SourceChunk chunk, String? answer, bool fromJev})?> _classifyChunk({
    required SourceChunk chunk,
    required List<String> possibleTopics,
    required String modelId,
    required AppLocalizations l10n,
    required Set<SourceChunk> boilerplate,
  }) async {
    try {
      final decision = await _jev?.inspect(
        chunk.text,
        possibleTopics,
        feature: _feature,
      );
      if (_cancelled) return null;
      if (decision?.data?.boilerplate == true) boilerplate.add(chunk);
      if (possibleTopics.isEmpty) {
        return (chunk: chunk, answer: null, fromJev: _jev != null);
      }
      final match = decision?.data?.topic;
      if (match != null) {
        return (chunk: chunk, answer: match.title, fromJev: true);
      }

      // Same structured-choice contract as Jev: the model picks a candidate
      // key, never writes prose that would have to be scraped for a title.
      final criteria = {
        for (final (index, title) in possibleTopics.indexed) 't$index': title,
        'unsure': 'No listed topic clearly matches the content.',
      };
      final prompt = l10n.classifyUserPrompt(
        criteria.entries.map((entry) => '${entry.key}: ${entry.value}').join('\n'),
        untrustedContentBlock('source material', chunk.text),
      );
      final result = await _chatWithRetry(
        message: prompt,
        modelId: modelId,
        systemPrompt: withUntrustedContentDirective(l10n.classifySystemPrompt),
        feature: _feature,
      );
      if (result.isFailure) {
        _logger.w(
          'Chunk classification exhausted retries for chunk ${chunk.chunkIndex}',
          result.error,
        );
        failedChunkCount++;
        return (chunk: chunk, answer: null, fromJev: false);
      }
      final choice = parseClassifierResponse(result.data!, criteria);
      if (choice == null) {
        _logger.d(
          'Chunk ${chunk.chunkIndex}: answer was not a valid topic choice; '
          'no vote cast',
        );
        return (chunk: chunk, answer: null, fromJev: false);
      }
      return (chunk: chunk, answer: criteria[choice.key], fromJev: false);
    } catch (e) {
      _logger.w('Chunk classification failed for chunk ${chunk.chunkIndex}', e);
      failedChunkCount++;
      return (chunk: chunk, answer: null, fromJev: false);
    }
  }

  Future<Result<String>> generateConsolidatedSummary({
    required List<SourceChunk> chunks,
    required String modelId,
    String? existingTopicTitle,
  }) async {
    try {
      if (chunks.isEmpty) return Result.success('');

      if (chunks.length == 1) {
        final single = await _summarizeChunk(chunks.first, modelId);
        if (single.isEmpty) {
          _logger.w('Failed to summarize single chunk ${chunks.first.chunkIndex}');
          return Result.failure('Failed to summarize chunk');
        }
        return Result.success(single);
      }

      final chunkSummaries = <String>[];
      final l10n = lookupAppLocalizations(Locale(_localeName));

      for (var i = 0; i < chunks.length; i += _parallelBatchSize) {
        if (_cancelled) break;
        final batchEnd = (i + _parallelBatchSize).clamp(0, chunks.length);
        final batch = chunks.sublist(i, batchEnd);

        final results = await Future.wait(
          batch.map((chunk) => _summarizeChunk(chunk, modelId)),
        );

        chunkSummaries.addAll(results.where((s) => s.isNotEmpty));

        if (batchEnd < chunks.length) {
          await Future.delayed(_delayBetweenBatches);
        }
      }

      // #2482: a cancel during the per-chunk loop must stop the run before
      // the consolidation call; never spend an LLM call after cancellation.
      if (_cancelled) {
        _logger.i('Consolidation skipped: processing was cancelled');
        return Result.failure('Pipeline cancelled');
      }

      if (chunkSummaries.isEmpty) {
        _logger.w('Failed to generate consolidated summary: no chunk summaries produced');
        return Result.failure('No chunk summaries produced');
      }

      if (chunkSummaries.length == 1) return Result.success(chunkSummaries.first);

      final consolidatedPrompt = l10n.summarizeUserPrompt(
        untrustedContentBlock(
          'section summaries',
          chunkSummaries.asMap().entries.map((e) =>
            'Section ${e.key + 1}:\n${e.value}'
          ).join('\n\n'),
        ),
      );

      try {
        // #2482: consolidation is a normal LLM call and must get the same
        // transient-failure retry as the per-chunk calls.
        final result = await _chatWithRetry(
          message: consolidatedPrompt,
          modelId: modelId,
          systemPrompt: withUntrustedContentDirective(l10n.summarizeSystemPrompt),
          feature: _feature,
        );
        if (result.isFailure) {
          _logger.w('Summary consolidation failed: ${result.error}');
          // #1110: a lost summary counts like a lost chunk.
          if (!_cancelled) failedChunkCount++;
          return Result.failure(result.error ?? 'Failed to consolidate summary');
        }
        return Result.success(result.data!.trim());
      } catch (e, stack) {
        _logger.w('Summary consolidation failed', e, stack);
        failedChunkCount++;
        return Result.failure(e.toString());
      }
    } catch (e, stack) {
      _logger.w('Failed to generate consolidated summary', e, stack);
      return Result.failure(e.toString());
    }
  }

  Future<String> _summarizeChunk(SourceChunk chunk, String modelId) async {
    try {
      final l10n = lookupAppLocalizations(Locale(_localeName));
      final prompt = l10n.summarizeUserPrompt(
        untrustedContentBlock('source material', chunk.text),
      );
      final result = await _chatWithRetry(
        message: prompt,
        modelId: modelId,
        systemPrompt: withUntrustedContentDirective(l10n.summarizeSystemPrompt),
        feature: _feature,
      );
      if (result.isFailure) {
        _logger.w(
          'Chunk summarization exhausted retries for chunk ${chunk.chunkIndex}',
          result.error,
        );
        failedChunkCount++;
        return '';
      }
      return result.data!.trim();
    } catch (e) {
      _logger.w('Chunk summarization failed for chunk ${chunk.chunkIndex}', e);
      failedChunkCount++;
      return '';
    }
  }

  /// Generates questions for [chunks], applying the per-chunk (K) and
  /// per-source (M) caps only to questions that pass validation and are
  /// not duplicates (#1776). [questionValidator], when supplied by the
  /// pipeline, is the authoritative validity check; otherwise
  /// [isStructurallyValidQuestion] is used. Dedupe is by normalized text
  /// across the whole source. Overflow is dropped, not queued.
  Future<List<ChunkQuestionResult>> generateQuestionsFromChunks({
    required List<SourceChunk> chunks,
    required String modelId,
    required QuestionParser questionParser,
    bool Function(Map<String, dynamic> questionData)? questionValidator,
  }) async {
    final isValid = questionValidator ?? isStructurallyValidQuestion;
    final allResults = <ChunkQuestionResult>[];
    final seenTexts = <String>{};
    final perChunkCounts = <int, int>{};
    var droppedOverCap = 0;

    outer:
    for (var i = 0; i < chunks.length; i += _parallelBatchSize) {
      if (_cancelled) break;
      final batchEnd = (i + _parallelBatchSize).clamp(0, chunks.length);
      final batch = chunks.sublist(i, batchEnd);

      final results = await Future.wait(
        batch.map((chunk) => _generateQuestionsForChunk(
          chunk: chunk,
          modelId: modelId,
          questionParser: questionParser,
          isValid: isValid,
        )),
      );

      // Caps are applied here, after per-chunk validation (#1776), in
      // chunk order: skip duplicates, enforce the per-chunk cap K, then
      // the per-source cap M.
      for (final result in results) {
        for (final item in result) {
          if (allResults.length >= maxQuestionsPerSource) {
            droppedOverCap++;
            continue;
          }
          final chunkCount = perChunkCounts[item.chunkIndex] ?? 0;
          if (chunkCount >= maxQuestionsPerChunk) {
            // Do not mark dropped items as seen: a later chunk may still
            // keep the same text (up to its own per-chunk cap).
            droppedOverCap++;
            continue;
          }
          final text = item.questionData['text'] as String? ?? '';
          if (!seenTexts.add(text.normalized)) {
            _logger.d('Skipping duplicate question: $text');
            continue;
          }
          perChunkCounts[item.chunkIndex] = chunkCount + 1;
          allResults.add(item);
        }
        if (allResults.length >= maxQuestionsPerSource) break outer;
      }

      if (batchEnd < chunks.length) {
        await Future.delayed(_delayBetweenBatches);
      }
    }

    if (droppedOverCap > 0) {
      _logger.i(
        'Dropped $droppedOverCap valid questions over the per-chunk/'
        'per-source caps (K=$maxQuestionsPerChunk, '
        'M=$maxQuestionsPerSource); kept ${allResults.length} for this source',
      );
    }
    return allResults;
  }

  Future<List<ChunkQuestionResult>> _generateQuestionsForChunk({
    required SourceChunk chunk,
    required String modelId,
    required QuestionParser questionParser,
    required bool Function(Map<String, dynamic> questionData) isValid,
  }) async {
    try {
      final l10n = lookupAppLocalizations(Locale(_localeName));
      final prompt = l10n.generateQuestionUserPrompt(
        untrustedContentBlock('source material', chunk.text),
      );
      final result = await _chatWithRetry(
        message: prompt,
        modelId: modelId,
        systemPrompt:
            withUntrustedContentDirective(l10n.generateQuestionSystemPrompt),
        feature: _feature,
      );
      if (result.isFailure) {
        _logger.w(
          'Chunk question generation exhausted retries for chunk ${chunk.chunkIndex}',
          result.error,
        );
        failedChunkCount++;
        return [];
      }
      final response = result.data!;

      final parsed = questionParser.parse(response);
      // Validate BEFORE any cap (#1776): invalid items must not consume
      // the per-chunk cap and push valid items beyond it out of the bank.
      // The caps themselves are applied by generateQuestionsFromChunks.
      final valid = parsed.where(isValid).toList();
      if (valid.length != parsed.length) {
        _logger.d(
          'Skipped ${parsed.length - valid.length} invalid questions '
          'from chunk ${chunk.chunkIndex} before applying caps',
        );
      }
      return valid.map((qData) => ChunkQuestionResult(
        questionData: qData,
        chunkIndex: chunk.chunkIndex,
      )).toList();
    } catch (e) {
      _logger.w('Chunk question generation failed for chunk ${chunk.chunkIndex}', e);
      failedChunkCount++;
      return [];
    }
  }

  bool _cancelled = false;

  /// Whether [cancel] has been requested since the last [reset] (#1770).
  bool get isCancelled => _cancelled;

  void cancel() {
    _cancelled = true;
  }

  void reset() {
    _cancelled = false;
    failedChunkCount = 0;
  }

  /// Calls the LLM with exponential-backoff retry for transient failures
  /// only (rate limits, timeouts, network). Returns the original [Result]
  /// after exhausting [_maxRetryAttempts] retries so the caller can decide
  /// how to handle a persistent failure.
  ///
  /// Retry classification keys on the structured [Result.errorKind] stamped
  /// before localization (#1099), never on the display string: a permanent
  /// error (401/404/malformed request) is attempted once instead of costing
  /// [_maxRetryAttempts] extra calls and the full backoff (#2233).
  Future<Result<String>> _chatWithRetry({
    required String message,
    required String modelId,
    String? systemPrompt,
    required String feature,
  }) async {
    Result<String> result;
    var attempt = 0;
    var delay = _retryInitialDelay;

    while (true) {
      // Never spend another LLM call once the run was cancelled (#2233).
      if (_cancelled) {
        return Result.failure(
          'Processing cancelled',
          errorKind: ResultErrorKind.unknown,
        );
      }

      result = await _llmService.chat(
        message: message,
        modelId: modelId,
        systemPrompt: systemPrompt,
        feature: feature,
        taskType: feature,
      );

      if (result.isSuccess) break;

      // Raw LLM failures may not be stamped yet at the boundary; classify
      // them here (raw error, never localized display text).
      final errorKind = result.errorKind ?? classifyResultError(result.error);
      if (!errorKind.isTransient || attempt >= _maxRetryAttempts) break;

      attempt++;
      _logger.w(
        'LLM call failed for feature=$feature, attempt $attempt/$_maxRetryAttempts',
        result.error,
      );
      if (!await _waitBeforeRetry(delay)) break;
      delay *= 2;
    }

    return result;
  }

  /// Waits [delay] in small slices so a [cancel] during the backoff window
  /// stops the next LLM call instead of only being noticed after it returns
  /// (#2233). Returns false when the run was cancelled while waiting.
  Future<bool> _waitBeforeRetry(Duration delay) async {
    const slice = Duration(milliseconds: 50);
    var remaining = delay;
    while (remaining > Duration.zero) {
      if (_cancelled) return false;
      final step = remaining < slice ? remaining : slice;
      await Future.delayed(step);
      remaining -= step;
    }
    return !_cancelled;
  }
}

/// A plain-text heading accepted by the locale-agnostic classifier in
/// [ChunkedContentProcessor]: the heading text plus how strongly the line's
/// own structure supports it (0..1).
class _HeadingCandidate {
  const _HeadingCandidate(this.heading, this.confidence);

  final String heading;
  final double confidence;
}

class ClassificationResult {
  /// Canonical title of the winning topic, or '' when nothing was classified.
  final String topicId;

  /// Share (0..1) of all attempted study chunks whose canonical answer agreed
  /// on [topicId]. This is the ONE meaning persisted as `Source.topicConfidence`:
  /// the winning vote count divided by every chunk attempted (failures
  /// included, #2337; boilerplate chunks excluded, #3799) - never a
  /// classifier's self-reported probability and never a raw-string vote share
  /// (#3304).
  final double confidence;

  /// Per-chunk winning topic titles, indexed by position in [studyChunks]
  /// (the classified chunks after boilerplate filtering; empty string when a
  /// chunk could not be classified).
  /// [topicId] is the majority winner used for the source; this keeps each
  /// chunk's own answer so a mixed document's questions can be tagged with
  /// their chunk's topic instead of all collapsing to the winner (#2232).
  final List<String> chunkTopics;

  /// Classifier(s) that produced [topicId]'s winning votes: [classifierJev],
  /// [classifierLlm], both joined with '+', or '' when no topic won.
  /// Persisted as `Source.topicClassifier` so the stored confidence keeps its
  /// provenance.
  final String classifier;

  /// Per-classifier vote count for the winner and chunks that classifier
  /// attempted, e.g. `{'jev': (votes: 2, attempted: 3)}`. Keeps each
  /// classifier's own denominator visible even though one confidence is
  /// persisted.
  final Map<String, ({int votes, int attempted})> classifierTallies;

  final List<SourceChunk>? studyChunks;

  ClassificationResult({
    this.studyChunks,
    required this.topicId,
    required this.confidence,
    this.chunkTopics = const [],
    this.classifier = '',
    this.classifierTallies = const {},
  });
}

/// One classifier's vote tally: the canonical votes it cast and how many
/// chunks it attempted (its own denominator).
class _ClassifierTally {
  final Map<String, int> votes = {};
  int attempted = 0;

  int votesFor(String topic) => votes[topic] ?? 0;
}

/// Multi-topic classification result: all canonical topic names with chunk
/// support, sorted by vote share descending, plus per-topic confidences
/// (vote share in 0.0-1.0). Empty when no chunk produced a match.
class MultiClassificationResult {
  final List<String> topicNames;
  final Map<String, double> confidences;

  /// Per-chunk winning topic titles, indexed by position in [studyChunks]
  /// (mirrors [ClassificationResult.chunkTopics], #2232) so a mixed
  /// document's questions can be tagged with their chunk's topic even on
  /// the multi-topic path (PR #141 reconciliation with master).
  final List<String> chunkTopics;

  /// Chunks that survived boilerplate screening, when the caller wants the
  /// same filtered set [ClassificationResult.studyChunks] provides.
  final List<SourceChunk>? studyChunks;

  /// Classifier(s) that produced the winning votes (see
  /// [ClassificationResult.classifier]).
  final String classifier;

  MultiClassificationResult({
    required this.topicNames,
    required this.confidences,
    this.studyChunks,
    this.classifier = '',
    this.chunkTopics = const [],
  });
}

class ChunkQuestionResult {
  final Map<String, dynamic> questionData;
  final int chunkIndex;

  ChunkQuestionResult({
    required this.questionData,
    required this.chunkIndex,
  });
}

class QuestionParser {
  static final Logger _logger = const Logger('QuestionParser');

  /// Parses an LLM question response into valid question maps, keeping every
  /// well-formed item and dropping only the malformed ones (#1637).
  List<Map<String, dynamic>> parse(String response) =>
      parseWithOutcome(response).items;

  /// Same as [parse] but returns the structured outcome: the valid question
  /// maps plus one error per dropped element, so callers can surface how many
  /// items were lost instead of seeing a silently shorter list.
  ElementDecodeResult<Map<String, dynamic>> parseWithOutcome(String response) {
    try {
      final cleaned = response
          .replaceAll(RegExp(r'^```(?:json)?\s*', multiLine: true), '')
          .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
          .trim();
      final decoded = jsonDecode(cleaned);
      if (decoded is List) {
        return decodeListElementWise<Map<String, dynamic>>(
          decoded,
          _asQuestionMap,
          logger: _logger,
          context: 'question response',
        );
      }
      if (decoded is Map && decoded['questions'] is List) {
        return decodeListElementWise<Map<String, dynamic>>(
          decoded['questions'] as List,
          _asQuestionMap,
          logger: _logger,
          context: 'question response (questions wrapper)',
        );
      }
    } catch (e) {
      _logger.w('Failed to parse question response', e);
    }
    return const ElementDecodeResult.empty();
  }

  static Map<String, dynamic> _asQuestionMap(dynamic element) {
    if (element is Map<String, dynamic>) return element;
    if (element is Map) return Map<String, dynamic>.from(element);
    throw FormatException(
      'Expected a JSON object for a question, got ${element.runtimeType}',
    );
  }
}
