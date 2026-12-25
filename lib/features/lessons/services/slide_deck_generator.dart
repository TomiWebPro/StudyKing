import 'dart:convert';
import 'package:uuid/uuid.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';

enum SlideDeckStyle {
  detailed,
  concise,
  examFocused,
}

class SlideDeckGenerator {
  static final Logger _logger = const Logger('SlideDeckGenerator');

  final LlmService _llmService;
  final String _modelId;
  final LessonRepository _lessonRepository;

  SlideDeckGenerator({
    required LlmService llmService,
    required String modelId,
    required LessonRepository lessonRepository,
  })  : _llmService = llmService,
        _modelId = modelId,
        _lessonRepository = lessonRepository;

  /// Generates a progressive slide deck from source content.
  ///
  /// Returns a [Result] containing a list of [Lesson] objects, one per chapter,
  /// each containing structured slide blocks with chapter/section metadata.
  Future<Result<List<Lesson>>> generateSlideDeck({
    required String subjectId,
    required String topicId,
    required String topicTitle,
    required String sourceContent,
    required String localeName,
    SlideDeckStyle style = SlideDeckStyle.detailed,
  }) async {
    try {
      final structure = await _analyzeStructure(
        sourceContent: sourceContent,
        topicTitle: topicTitle,
        localeName: localeName,
      );

      if (structure.isEmpty) {
        _logger.w('Could not analyze document structure, generating single chapter');
        final singleChapter = _ChapterInfo(
          title: topicTitle,
          sections: [],
          startIndex: 0,
          endIndex: sourceContent.length,
        );
        final singleLessons = await _generateChapters(
          chapters: [singleChapter],
          sourceContent: sourceContent,
          subjectId: subjectId,
          topicId: topicId,
          topicTitle: topicTitle,
          localeName: localeName,
          style: style,
        );
        if (singleLessons.isEmpty) {
          _logger.w('Chapter generation failed for single chapter fallback');
          return Result.failure('SlideDeckGenerator.generateSlideDeck: chapter generation failed');
        }
        final tocLesson = _buildTableOfContents(
          chapters: singleLessons,
          subjectId: subjectId,
          topicId: topicId,
          topicTitle: topicTitle,
        );
        return await _saveDeck(singleLessons, tocLesson);
      }

      final chapters = await _generateChapters(
        chapters: structure,
        sourceContent: sourceContent,
        subjectId: subjectId,
        topicId: topicId,
        topicTitle: topicTitle,
        localeName: localeName,
        style: style,
      );

      if (chapters.isEmpty) {
        _logger.w('Chapter generation failed');
        return Result.failure('SlideDeckGenerator.generateSlideDeck: chapter generation failed');
      }

      final tocLesson = _buildTableOfContents(
        chapters: chapters,
        subjectId: subjectId,
        topicId: topicId,
        topicTitle: topicTitle,
      );

      return await _saveDeck(chapters, tocLesson);
    } catch (e) {
      _logger.w('Slide deck generation failed', e);
      return Result.failure('SlideDeckGenerator.generateSlideDeck: $e');
    }
  }

  // Every lesson in this deck has a fresh UUID. On failure roll back only
  // this attempt, including the fallback path, never a previous deck (#501).
  Future<Result<List<Lesson>>> _saveDeck(List<Lesson> chapters, Lesson toc) async {
    final saved = <String>[];
    for (final lesson in [...chapters, toc]) {
      String error;
      try {
        final write = await _lessonRepository.create(lesson);
        if (write.isSuccess) {
          saved.add(lesson.id);
          continue;
        }
        error = write.error ?? 'Lesson write failed';
      } catch (e, stack) {
        _logger.w('Slide deck write threw', e, stack);
        error = e.toString();
      }
      _logger.w('Rolling back incomplete slide deck', error);
      final remaining = <String>[];
      for (final id in saved.reversed) {
        try {
          final removed = await _lessonRepository.delete(id);
          if (removed.isSuccess) continue;
          _logger.w('Slide deck rollback failed for $id', removed.error);
        } catch (e, stack) {
          _logger.w('Slide deck rollback threw for $id', e, stack);
        }
        remaining.add(id);
      }
      return Result.failure(remaining.isEmpty
          ? error
          : '$error. Could not roll back lessons: ${remaining.join(", ")}');
    }
    return Result.success([toc, ...chapters]);
  }

  /// Analyzes the source content to identify chapter/section boundaries.
  Future<List<_ChapterInfo>> _analyzeStructure({
    required String sourceContent,
    required String topicTitle,
    required String localeName,
  }) async {
    // Analyze the actual source behind each set of offsets (#502). A model
    // seeing only the first window cannot specify boundaries for the rest.
    const limit = 8000;
    if (sourceContent.length <= limit) {
      return _analyzeWindow(sourceContent, topicTitle);
    }
    final chapters = <_ChapterInfo>[];
    var offset = 0;
    while (offset < sourceContent.length) {
      final end = _safeBoundary(sourceContent, offset + limit);
      final window = sourceContent.substring(offset, end);
      if (window.trim().isNotEmpty) {
        final parts = await _analyzeWindow(window, topicTitle);
        if (parts.isEmpty) {
          chapters.add(_ChapterInfo(
            title: topicTitle, sections: [], startIndex: offset, endIndex: end,
          ));
        }
        // Contiguous ranges avoid dropping a tail or duplicating overlapping
        // text when approximate offsets disagree. Keep fallback slices local.
        var start = 0;
        for (var i = 0; i < parts.length && start < window.length; i++) {
          final part = parts[i];
          var stop = window.length;
          if (i + 1 < parts.length) {
            final next = parts[i + 1].startIndex ?? part.endIndex;
            final boundary = next != null && next > start && next < window.length
                ? next
                : start + (window.length - start) ~/ (parts.length - i);
            stop = _safeBoundary(window, boundary);
            if (stop <= start) continue;
          }
          chapters.add(_ChapterInfo(
            title: part.title,
            sections: part.sections,
            startIndex: offset + start,
            endIndex: offset + stop,
          ));
          start = stop;
        }
      }
      offset = end;
    }
    return chapters;
  }

  Future<List<_ChapterInfo>> _analyzeWindow(String sourceContent, String topicTitle) async {
    final prompt = _buildStructureAnalysisPrompt(sourceContent, topicTitle);

    final result = await _llmService.chat(
      message: prompt,
      modelId: _modelId,
      systemPrompt: _structureAnalysisSystemPrompt(),
      feature: 'slide_deck_structure',
    );

    if (result.isFailure || result.data == null) {
      _logger.w('Structure analysis LLM call failed: ${result.error}');
      return [];
    }

    return _parseStructureResponse(result.data!);
  }

  /// Generates slides for each chapter and returns lesson objects.
  Future<List<Lesson>> _generateChapters({
    required List<_ChapterInfo> chapters,
    required String sourceContent,
    required String subjectId,
    required String topicId,
    required String topicTitle,
    required String localeName,
    required SlideDeckStyle style,
  }) async {
    final lessons = <Lesson>[];

    for (var i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      final chapterContent = _resolveChapterContent(
        chapter,
        index: i,
        total: chapters.length,
        sourceContent: sourceContent,
      );

      // Never send empty chapter content to the LLM (#839): a chapter whose
      // range cannot be resolved to any source text is skipped, not
      // persisted as an empty lesson.
      if (chapterContent.trim().isEmpty) {
        _logger.w(
          'Skipping chapter "${chapter.title}": no source content could be '
          'resolved for its range',
        );
        continue;
      }

      final blocks = await _generateChapterSlides(
        chapterIndex: i,
        chapter: chapter,
        chapterContent: chapterContent,
        topicTitle: topicTitle,
        localeName: localeName,
        style: style,
      );

      if (blocks.isEmpty) {
        _logger.w('No slides generated for chapter: ${chapter.title}');
        continue;
      }

      // Blocks are built with placeholder owner ids; backfill the real
      // lesson/subject ids now that the owning Lesson exists (#842).
      final lessonId = const Uuid().v4();
      final lesson = Lesson(
        id: lessonId,
        subjectId: subjectId,
        title: chapter.title,
        topicId: topicId,
        blocks: blocks
            .map((b) => b.copyWith(lessonId: lessonId, subjectId: subjectId))
            .toList(),
        difficulty: 3,
        generatedBy: GeneratedBy.ai,
        createdAt: DateTime.now(),
        validationStatus: ValidationStatus.pending,
      );

      lessons.add(lesson);
    }

    return lessons;
  }

  /// Resolves the source slice for [chapter] (#839).
  ///
  /// LLM-provided offsets are approximate: they may be missing, inverted
  /// (`end <= start`), negative, or beyond the end of [sourceContent].
  /// A valid range is clamped to `0 <= start < end <= sourceContent.length`
  /// and sliced directly. Anything else falls back to the chapter's
  /// proportional share of the source (by chapter order) so one bad range
  /// never throws a `RangeError` that fails the whole deck, and a chapter
  /// without offsets still gets a non-empty slice. Returns '' only when
  /// the source itself is empty.
  String _resolveChapterContent(
    _ChapterInfo chapter, {
    required int index,
    required int total,
    required String sourceContent,
  }) {
    final length = sourceContent.length;
    if (length == 0) return '';

    final startRaw = chapter.startIndex;
    final endRaw = chapter.endIndex;
    if (startRaw != null && endRaw != null) {
      final start = startRaw.clamp(0, length);
      final end = endRaw.clamp(0, length);
      if (end > start) {
        return sourceContent.substring(start, end);
      }
      _logger.w(
        'Invalid chapter range [$startRaw, $endRaw) for "${chapter.title}" '
        '(source length $length); using proportional slice',
      );
    } else {
      _logger.w(
        'Missing chapter offsets for "${chapter.title}"; using proportional slice',
      );
    }

    var sliceStart = (length * index) ~/ total;
    var sliceEnd = (length * (index + 1)) ~/ total;
    if (sliceEnd <= sliceStart) {
      if (sliceStart < length) {
        sliceEnd = sliceStart + 1;
      } else {
        sliceStart = length - 1;
        sliceEnd = length;
      }
    }
    return sourceContent.substring(sliceStart, sliceEnd);
  }

  /// Generates slide blocks for a single chapter.
  ///
  /// Long chapters are split into [_chapterChunkMaxChars] windows with one
  /// LLM call per window and the resulting blocks merged (#1094), so
  /// content past the first window is not silently dropped. A failed or
  /// unparsable window is skipped with a logged failure; if every window
  /// fails the chapter yields no blocks and is not persisted at all —
  /// never as placeholder slides presented as generated content (#949).
  Future<List<LessonBlock>> _generateChapterSlides({
    required int chapterIndex,
    required _ChapterInfo chapter,
    required String chapterContent,
    required String topicTitle,
    required String localeName,
    required SlideDeckStyle style,
  }) async {
    final styleLabel = switch (style) {
      SlideDeckStyle.detailed => 'detailed',
      SlideDeckStyle.concise => 'concise',
      SlideDeckStyle.examFocused => 'exam-focused',
    };

    final chunks = _chunkChapterContent(chapterContent);
    if (chunks.isEmpty) {
      _logger.w('No content to generate slides for chapter ${chapter.title}');
      return [];
    }

    final blocks = <LessonBlock>[];
    for (var part = 0; part < chunks.length; part++) {
      final prompt = _buildChapterSlidePrompt(
        chapterTitle: chapter.title,
        chapterContent: chunks[part],
        sectionTitles: chapter.sections,
        style: styleLabel,
        topicTitle: topicTitle,
        partIndex: part + 1,
        partCount: chunks.length,
      );

      Result<String> result;
      try {
        result = await _llmService.chat(
          message: prompt,
          modelId: _modelId,
          systemPrompt: _chapterSlideSystemPrompt(localeName),
          feature: 'slide_deck_chapter',
        );
      } catch (e) {
        _logger.w(
          'LLM slide generation threw for chapter ${chapter.title} '
          '(part ${part + 1}/${chunks.length})',
          e,
        );
        continue;
      }

      if (result.isFailure || result.data == null) {
        _logger.w(
          'LLM slide generation failed for chapter ${chapter.title} '
          '(part ${part + 1}/${chunks.length}): ${result.error}',
        );
        continue;
      }

      final slides = _parseSlideResponse(
        result.data!,
        chapterIndex: chapterIndex,
        chapterTitle: chapter.title,
      );

      if (slides.isEmpty) {
        _logger.w(
          'No slides parsed for chapter ${chapter.title} '
          '(part ${part + 1}/${chunks.length})',
        );
        continue;
      }

      for (final slide in slides) {
        blocks.add(slide.copyWith(order: blocks.length));
      }
    }

    return blocks;
  }

  /// Maximum characters sent to the slide LLM per call (#1094). Chapter
  /// content longer than this is chunked (see [_chunkChapterContent]) and
  /// each chunk gets its own call instead of the tail being truncated.
  static const int _chapterChunkMaxChars = 6000;

  /// Splits [content] into windows of at most [maxChars] characters,
  /// preferring to break at the last newline (or space) inside the window
  /// so words are not cut mid-token. Whitespace-only windows are dropped.
  List<String> _chunkChapterContent(
    String content, {
    int maxChars = _chapterChunkMaxChars,
  }) {
    final chunks = <String>[];
    var start = 0;
    while (start < content.length) {
      var end = _safeBoundary(content, start + maxChars);
      if (end >= content.length) {
        final chunk = content.substring(start);
        if (chunk.trim().isNotEmpty) chunks.add(chunk);
        break;
      }
      final window = content.substring(start, end);
      var breakAt = window.lastIndexOf('\n');
      if (breakAt <= 0) breakAt = window.lastIndexOf(' ');
      if (breakAt > 0) {
        end = start + breakAt + 1;
      }
      final chunk = content.substring(start, end);
      if (chunk.trim().isNotEmpty) chunks.add(chunk);
      start = end;
    }
    return chunks;
  }

  List<LessonBlock> _parseSlideResponse(
    String llmResponse, {
    required int chapterIndex,
    required String chapterTitle,
  }) {
    try {
      final cleaned = llmResponse
          .replaceAll(RegExp(r'^```(?:json)?\s*', multiLine: true), '')
          .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
          .trim();
      final data = jsonDecode(cleaned);

      List<dynamic> slidesList;
      if (data is List) {
        slidesList = data;
      } else if (data is Map && data.containsKey('slides')) {
        slidesList = data['slides'] as List;
      } else {
        return [];
      }

      final blocks = <LessonBlock>[];
      var order = 0;

      for (final item in slidesList) {
        try {
          final map = item as Map<String, dynamic>;
          final typeStr = map['slideType']?.toString() ?? 'concept';
          final slideType = SlideType.values.firstWhere(
            (s) => s.name == typeStr,
            orElse: () => SlideType.concept,
          );

          final blockType = switch (slideType) {
            SlideType.quiz => LessonBlockType.quiz,
            SlideType.summary => LessonBlockType.summary,
            _ => LessonBlockType.slide,
          };

          final block = LessonBlock(
            id: const Uuid().v4(),
            subjectId: '',
            lessonId: '',
            type: blockType,
            content: map['content']?.toString() ?? '',
            order: order++,
            answerKey: _coerceAnswerKey(map['answerKey']),
            options: _coerceOptions(map['options']),
            chapterTitle: chapterTitle,
            sectionTitle: map['sectionTitle']?.toString(),
            chapterOrder: chapterIndex,
            sectionOrder: _coerceSectionOrder(map['sectionOrder']),
            slideType: slideType,
          );
          blocks.add(block);
        } catch (e) {
          _logger.w('Skipping malformed slide item: $item', e);
        }
      }

      return blocks;
    } catch (e) {
      _logger.w('Failed to parse slide deck response', e);
      return _parseSlidesFromText(llmResponse, chapterIndex, chapterTitle);
    }
  }

  // LLM JSON field types vary (1.0 vs 1, ["A","B"] vs "A||B"); coerce so
  // one badly typed field does not drop the whole slide (#709).
  static String _coerceAnswerKey(dynamic value) {
    if (value == null) return '';
    if (value is List) {
      return value.map((e) => e?.toString() ?? '').join('||');
    }
    return value.toString();
  }

  /// Coerces the LLM `options` field into a list of choice labels.
  ///
  /// A JSON array is the contract; a bare string is tolerated as a single
  /// option so a badly typed field does not discard the choices. Anything
  /// else means "no options", which the UI treats as authoritative.
  static List<String> _coerceOptions(dynamic value) {
    if (value is List) {
      return value
          .map((option) => option?.toString().trim() ?? '')
          .where((option) => option.isNotEmpty)
          .toList();
    }
    if (value is String && value.trim().isNotEmpty) {
      return [value.trim()];
    }
    return const [];
  }

  static int? _coerceSectionOrder(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) {
      return int.tryParse(value) ?? double.tryParse(value)?.toInt();
    }
    return null;
  }

  List<LessonBlock> _parseSlidesFromText(
    String text,
    int chapterIndex,
    String chapterTitle,
  ) {
    final blocks = <LessonBlock>[];
    final lines = text.split('\n');
    var order = 0;
    final buffer = StringBuffer();

    String currentSection = '';

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.startsWith('# ') || trimmed.startsWith('## ')) {
        if (buffer.isNotEmpty) {
          blocks.add(_createBlock(
            content: buffer.toString().trim(),
            order: order++,
            chapterIndex: chapterIndex,
            chapterTitle: chapterTitle,
            sectionTitle: currentSection,
            slideType: SlideType.concept,
          ));
          buffer.clear();
        }
        currentSection = trimmed.replaceFirst(RegExp(r'^#{1,2}\s*'), '');
        buffer.writeln(line);
      } else if (trimmed.startsWith('- ') || trimmed.startsWith('* ')) {
        buffer.writeln(line);
      } else if (trimmed.isNotEmpty) {
        buffer.writeln(line);
      }
    }

    if (buffer.isNotEmpty) {
      blocks.add(_createBlock(
        content: buffer.toString().trim(),
        order: order,
        chapterIndex: chapterIndex,
        chapterTitle: chapterTitle,
        sectionTitle: currentSection,
        slideType: SlideType.concept,
      ));
    }

    return blocks;
  }

  LessonBlock _createBlock({
    required String content,
    required int order,
    required int chapterIndex,
    required String chapterTitle,
    required String sectionTitle,
    required SlideType slideType,
    String answerKey = '',
  }) {
    final blockType = switch (slideType) {
      SlideType.quiz => LessonBlockType.quiz,
      SlideType.summary => LessonBlockType.summary,
      _ => LessonBlockType.slide,
    };

    return LessonBlock(
      id: const Uuid().v4(),
      subjectId: '',
      lessonId: '',
      type: blockType,
      content: content,
      order: order,
      answerKey: answerKey,
      chapterTitle: chapterTitle,
      sectionTitle: sectionTitle,
      chapterOrder: chapterIndex,
      sectionOrder: null,
      slideType: slideType,
    );
  }

  Lesson _buildTableOfContents({
    required List<Lesson> chapters,
    required String subjectId,
    required String topicId,
    required String topicTitle,
  }) {
    final tocContent = StringBuffer();
    tocContent.writeln('Table of Contents: $topicTitle\n');

    for (var i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      tocContent.writeln('Chapter ${i + 1}: ${chapter.title}');
      final seenSectionLabels = <String>{};
      for (final block in chapter.blocks) {
        if (block.slideType == SlideType.title ||
            block.slideType == SlideType.concept ||
            block.slideType == SlideType.definition) {
          final sectionLabel = block.sectionTitle ?? '';
          if (sectionLabel.isNotEmpty &&
              seenSectionLabels.add(sectionLabel)) {
            tocContent.writeln('  - $sectionLabel');
          }
        }
      }
      tocContent.writeln();
    }

    final tocLessonId = const Uuid().v4();
    final tocBlock = LessonBlock(
      id: const Uuid().v4(),
      subjectId: subjectId,
      lessonId: tocLessonId,
      type: LessonBlockType.slide,
      content: tocContent.toString(),
      order: 0,
      chapterTitle: 'Table of Contents',
      chapterOrder: -1,
      slideType: SlideType.tableOfContents,
    );

    return Lesson(
      id: tocLessonId,
      subjectId: subjectId,
      title: 'Table of Contents: $topicTitle',
      topicId: topicId,
      blocks: [tocBlock],
      difficulty: 1,
      generatedBy: GeneratedBy.ai,
      createdAt: DateTime.now(),
      validationStatus: ValidationStatus.pending,
    );
  }

  List<_ChapterInfo> _parseStructureResponse(String response) {
    try {
      final cleaned = response
          .replaceAll(RegExp(r'^```(?:json)?\s*', multiLine: true), '')
          .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
          .trim();
      final data = jsonDecode(cleaned);

      List<dynamic>? chaptersList;
      if (data is Map && data.containsKey('chapters')) {
        final raw = data['chapters'];
        if (raw is List) {
          chaptersList = raw;
        } else {
          _logger.w(
            'Structure response "chapters" is not a list (${raw.runtimeType})',
          );
          return [];
        }
      } else if (data is List) {
        chaptersList = data;
      }

      if (chaptersList == null) return [];
      return _parseChapterEntries(chaptersList);
    } catch (e) {
      _logger.w('Failed to parse structure response', e);
    }
    return [];
  }

  /// Parses chapter entries one at a time (#1093): a malformed entry (not a
  /// map, badly typed fields) is skipped with a log instead of discarding
  /// every chapter parsed so far. Field values are coerced where safe
  /// (numeric titles become their string form, numeric-string offsets are
  /// parsed) so only truly unusable entries are dropped. Missing offsets
  /// stay null — [_resolveChapterContent] assigns a proportional slice —
  /// and the surviving chapters are sorted by startIndex (missing offsets
  /// last, original order preserved) before returning.
  List<_ChapterInfo> _parseChapterEntries(List<dynamic> entries) {
    final chapters = <_ChapterInfo>[];

    for (var i = 0; i < entries.length; i++) {
      final item = entries[i];
      try {
        if (item is! Map) {
          _logger.w(
            'Skipping malformed chapter entry at index $i: '
            '${item.runtimeType}',
          );
          continue;
        }
        final rawTitle = item['title']?.toString().trim() ?? '';
        final rawSections = item['sections'];
        chapters.add(
          _ChapterInfo(
            title: rawTitle.isEmpty ? 'Untitled Chapter' : rawTitle,
            sections: rawSections is List
                ? rawSections
                    .map((e) => e?.toString().trim() ?? '')
                    .where((e) => e.isNotEmpty)
                    .toList()
                : [],
            startIndex: _coerceOffset(item['startIndex']),
            endIndex: _coerceOffset(item['endIndex']),
          ),
        );
      } catch (e) {
        _logger.w('Skipping malformed chapter entry at index $i: $item', e);
        continue;
      }
    }

    final indexed = <(int, _ChapterInfo)>[
      for (var i = 0; i < chapters.length; i++) (i, chapters[i]),
    ];
    indexed.sort((a, b) {
      final startA = a.$2.startIndex;
      final startB = b.$2.startIndex;
      if (startA == null && startB == null) return a.$1.compareTo(b.$1);
      if (startA == null) return 1;
      if (startB == null) return -1;
      final byStart = startA.compareTo(startB);
      return byStart != 0 ? byStart : a.$1.compareTo(b.$1);
    });
    return indexed.map((e) => e.$2).toList();
  }

  static int? _coerceOffset(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) {
      final trimmed = value.trim();
      return int.tryParse(trimmed) ?? double.tryParse(trimmed)?.toInt();
    }
    return null;
  }

  String _buildStructureAnalysisPrompt(String sourceContent, String topicTitle) {
    return 'Analyze the following source material and identify its chapter/section structure.\n\n'
        'Topic: $topicTitle\n\n'
        'Source content:\n$sourceContent\n\n'
        'Return a JSON object with a "chapters" array. Each chapter should have:\n'
        '- "title": the chapter/section title\n'
        '- "sections": an array of subsection titles within the chapter\n'
        '- "startIndex": approximate character offset where this chapter starts in the source\n'
        '- "endIndex": approximate character offset where this chapter ends\n\n'
        'If the document has no clear chapter structure, create logical sections based on '
        'topic shifts, headings, or content blocks. Aim for 3-10 chapters.\n\n'
        'Return ONLY the JSON, no explanation.';
  }

  String _structureAnalysisSystemPrompt() {
    return 'You are a document structure analyzer. Identify chapter and section boundaries '
        'in educational content. Return valid JSON only.';
  }

  String _buildChapterSlidePrompt({
    required String chapterTitle,
    required String chapterContent,
    required List<String> sectionTitles,
    required String style,
    required String topicTitle,
    required int partIndex,
    required int partCount,
  }) {
    final sectionInfo = sectionTitles.isNotEmpty
        ? '\nSections in this chapter: ${sectionTitles.join(', ')}'
        : '';
    // Long chapters arrive one chunk at a time (#1094); tell the model
    // which part this is so chunks do not each restart the chapter.
    // chapterContent is already bounded by _chunkChapterContent, so it is
    // sent in full here instead of being silently truncated.
    final partInfo = partCount > 1
        ? '\nPart $partIndex of $partCount of this chapter: generate slides '
            'only for the content below'
        : '';

    return 'Generate a progressive slide deck for this chapter of a textbook.\n\n'
        'Topic: $topicTitle\n'
        'Chapter: $chapterTitle$sectionInfo$partInfo\n'
        'Style: $style\n\n'
        'Chapter content:\n$chapterContent\n\n'
        'Create slides that progressively build understanding:\n'
        '1. Start with a title slide for the chapter\n'
        '2. Concept slides explaining key ideas\n'
        '3. Definition slides for important terms\n'
        '4. Formula slides for equations/formulas (if applicable)\n'
        '5. Example slides with worked problems\n'
        '6. A summary slide reviewing key points\n'
        '7. Quiz slides with 1-2 review questions\n\n'
        'Return a JSON array of slides, each with:\n'
        '- "slideType": one of [title, concept, definition, formula, example, summary, quiz, reference]\n'
        '- "content": the slide content (markdown-style text)\n'
        '- "sectionTitle": which section this slide belongs to (from the section list)\n'
        '- "sectionOrder": numeric order within the chapter\n'
        '- "answerKey": (for quiz slides only) the correct answer\n'
        '- "options": (for quiz slides only) a JSON array of answer choices; '
        'an empty array for open-ended questions\n\n'
        'Return ONLY the JSON array, no explanation.';
  }

  String _chapterSlideSystemPrompt(String localeName) {
    return 'You are an educational content designer. Generate structured slide decks '
        'for textbook chapters in $localeName. Return valid JSON only.';
  }

  // Never split a UTF-16 surrogate pair between requests.
  static int _safeBoundary(String text, int index) {
    if (index >= text.length) return text.length;
    final unit = text.codeUnitAt(index);
    return index > 0 && unit >= 0xdc00 && unit <= 0xdfff ? index - 1 : index;
  }
}

class _ChapterInfo {
  final String title;
  final List<String> sections;
  // Null when the LLM omitted the offset (#839); the generator assigns a
  // proportional slice instead of treating missing as 0.
  final int? startIndex;
  final int? endIndex;

  _ChapterInfo({
    required this.title,
    required this.sections,
    required this.startIndex,
    required this.endIndex,
  });
}
