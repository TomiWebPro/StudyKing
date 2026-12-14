import 'dart:io' show Directory, File;
import 'dart:math' show min;
import 'dart:typed_data' show Uint8List;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/audio_chunker.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/logger.dart';

/// Fetches a YouTube video's audio stream to a local file and returns its
/// path, or `null` when no audio stream can be obtained. The returned file
/// is a temporary file owned by the caller: [TranscriptionPipeline] deletes
/// it after ASR transcription. No production fetcher is wired yet (there is
/// no stream-extraction dependency in the app), so caption-less YouTube
/// falls back to the distinct `youtube_captions_required` error instead of
/// silently skipping a configured ASR engine (#1101).
typedef YouTubeAudioFetcher = Future<String?> Function(String youtubeUrl);

class TranscriptionPipeline {
  final TranscriptionExtractor _extractor;
  final AsrEngine? _asrEngine;
  final LlmService? _llmService;
  final http.Client _httpClient;
  final YouTubeAudioFetcher? _youtubeAudioFetcher;
  static final Logger _logger = const Logger('TranscriptionPipeline');

  static const _chunkDurationSeconds = 30;
  static const _maxAsrFileSizeBytesDefault = 25 * 1024 * 1024;

  /// Bounded header prefix sniffed to detect an unsupported container before
  /// an oversized file is read into memory (#934).
  static const _sniffPrefixBytes = 64 * 1024;

  /// File size (bytes) above which ASR is chunk-decoded rather than sent whole.
  /// Configurable so the chunked path can be exercised in tests without
  /// allocating 25+ MB buffers.
  final int maxFileSizeBytes;

  TranscriptionPipeline({
    required TranscriptionExtractor extractor,
    AsrEngine? asrEngine,
    LlmService? llmService,
    http.Client? httpClient,
    int? maxFileSizeBytes,
    YouTubeAudioFetcher? youtubeAudioFetcher,
  })  : _extractor = extractor,
        _asrEngine = asrEngine,
        _llmService = llmService,
        _httpClient = httpClient ?? http.Client(),
        _youtubeAudioFetcher = youtubeAudioFetcher,
        maxFileSizeBytes = maxFileSizeBytes ?? _maxAsrFileSizeBytesDefault;

  Future<TranscriptionResult> transcribe({
    required String rawContent,
    String? sourceUrl,
  }) async {
    final effectiveUrl = sourceUrl ?? rawContent;

    if (effectiveUrl.contains('youtube.com') || effectiveUrl.contains('youtu.be')) {
      return _transcribeYouTube(effectiveUrl);
    }

    if (effectiveUrl.startsWith('file://')) {
      return _transcribeFile(effectiveUrl.substring(7));
    }

    if (effectiveUrl.startsWith('http://') || effectiveUrl.startsWith('https://')) {
      return _transcribeUrl(effectiveUrl);
    }

    return _extractor.transcribeAudio(rawContent: rawContent, sourceUrl: sourceUrl);
  }

  Future<TranscriptionResult> _transcribeYouTube(String url) async {
    _logger.d('Pipeline: processing YouTube URL');

    final transcriptResult = await _extractor.transcribeVideo(
      rawContent: url,
      sourceUrl: null,
    );
    if (transcriptResult.text.isNotEmpty) {
      return transcriptResult;
    }

    // An invalid URL is its own distinct failure: never try ASR on it and
    // never claim ASR is missing when it may be configured (#1101).
    if (transcriptResult.extractionMethod == 'youtube_invalid_url') {
      return transcriptResult;
    }

    final asrAvailable = _asrEngine != null && _asrEngine.isAvailable;

    // Caption-less video + configured ASR: fetch the audio stream and run
    // ASR on it exactly once (#1101). Re-calling the extractor with
    // identical arguments would only duplicate the failed caption round
    // trip, and an LLM cannot transcribe a video from a URL alone.
    if (asrAvailable && _youtubeAudioFetcher != null) {
      final youtubeAsrResult = await _transcribeYouTubeViaAsr(url);
      if (youtubeAsrResult.text.isNotEmpty) {
        return youtubeAsrResult;
      }
      final detail = youtubeAsrResult.errorMessage;
      return TranscriptionResult(
        text: '',
        extractionMethod: 'youtube_captions_required',
        errorMessage:
            'YouTube video has no available captions, and ASR transcription '
            'of its audio stream produced no transcript.'
            '${detail != null && detail.isNotEmpty ? ' ($detail)' : ''} '
            'Upload captions, a transcript, or the audio file.',
      );
    }

    if (_llmService != null) {
      _logger.d(
        'Pipeline: YouTube transcript unavailable; LLM cannot transcribe video from URL alone',
      );
    }

    // Distinct captions-required error. Only claim no ASR engine is
    // configured when that is actually true (#1101).
    return TranscriptionResult(
      text: '',
      extractionMethod: 'youtube_captions_required',
      errorMessage: asrAvailable
          ? 'YouTube video has no available captions, and its audio stream '
              'could not be obtained for ASR transcription (an ASR engine '
              'is configured). Upload captions, a transcript, or the '
              'audio file.'
          : 'YouTube video has no available captions and no ASR engine is '
              'configured. Add an ASR key in Settings, or upload '
              'captions/a transcript.',
    );
  }

  /// Fetches YouTube audio via [_youtubeAudioFetcher] and runs the
  /// configured ASR engine on the resulting local file exactly once.
  /// The fetched temporary file is deleted afterwards. Returns an empty
  /// result (with an explanatory [TranscriptionResult.errorMessage]) when
  /// no audio file is obtained or ASR yields no transcript.
  Future<TranscriptionResult> _transcribeYouTubeViaAsr(String url) async {
    String? audioPath;
    try {
      audioPath = await _youtubeAudioFetcher!(url);
      if (audioPath == null || !File(audioPath).existsSync()) {
        _logger.w(
          'Pipeline: YouTube audio fetcher returned no local file for $url',
        );
        return const TranscriptionResult(
          text: '',
          extractionMethod: 'youtube_asr_no_audio',
          errorMessage: 'no audio stream could be obtained',
        );
      }
      final audioFile = File(audioPath);
      final audioSizeBytes = await audioFile.length();
      if (audioSizeBytes > maxFileSizeBytes) {
        return await _transcribeFileChunked(audioPath, audioSizeBytes);
      }
      final asrResult =
          await _asrEngine!.transcribeFile(filePath: audioPath);
      if (asrResult.text.isNotEmpty) {
        _logger.d('Pipeline: ASR transcription successful for YouTube audio');
      } else {
        _logger.w('Pipeline: ASR returned empty for YouTube audio from $url');
      }
      return asrResult;
    } catch (e, st) {
      _logger.w('Pipeline: YouTube ASR fallback failed for $url', e, st);
      return TranscriptionResult(
        text: '',
        extractionMethod: 'youtube_asr_failed',
        errorMessage: 'YouTube ASR fallback failed: $e',
      );
    } finally {
      if (audioPath != null) {
        final fetched = File(audioPath);
        if (fetched.existsSync()) {
          try {
            await fetched.delete();
          } catch (e, st) {
            _logger.w(
              'Pipeline: failed to delete fetched YouTube audio $audioPath',
              e,
              st,
            );
          }
        }
      }
    }
  }

  Future<TranscriptionResult> _transcribeFile(String filePath) async {
    _logger.d('Pipeline: processing file $filePath');

    final file = File(filePath);
    if (!file.existsSync()) {
      _logger.w('Pipeline: file not found: $filePath');
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'file_not_found',
      );
    }
    final fileSizeBytes = await file.length();

    // Tracks whether this exact file was already sent to ASR by this
    // pipeline, so the extractor fallback does not send it a second time
    // when both objects share the same ASR engine instance (#823).
    var asrAlreadyTried = false;

    if (_asrEngine != null && _asrEngine.isAvailable) {
      if (fileSizeBytes > maxFileSizeBytes) {
        _logger.d(
          'Pipeline: file size ${_mb(fileSizeBytes)} > ${_mb(maxFileSizeBytes)}, '
          'using frame-aware chunked ASR',
        );
        final chunkResult =
            await _transcribeFileChunked(filePath, fileSizeBytes);
        if (chunkResult.text.isNotEmpty) return chunkResult;
        // Unsupported format / failed chunks are specific, actionable
        // errors — preserve them rather than masking as a generic
        // size-limit failure.
        if (chunkResult.extractionMethod == 'asr_unsupported_format' ||
            chunkResult.isError) {
          return chunkResult;
        }
        // Over-sized and chunking could not recover (all chunks empty): fail
        // loud instead of re-sending the whole file (which would only hit the
        // API size limit again) or base64-encoding the entire recording for
        // an LLM that cannot hear audio.
        return _largeFileFailure(fileSizeBytes);
      }

      final asrResult = await _asrEngine.transcribeFile(filePath: filePath);
      asrAlreadyTried = true;
      if (asrResult.text.isNotEmpty) {
        _logger.d('Pipeline: ASR transcription successful for $filePath');
        return asrResult;
      }
      _logger.w(
        'Pipeline: ASR returned empty for $filePath, falling back to LLM',
      );
      // Small file: fall through to the extractor LLM path below, skipping
      // its ASR stage so the same file is not uploaded twice (#823).
    } else if (fileSizeBytes > maxFileSizeBytes) {
      // No ASR configured and the recording is too large to safely send to an
      // LLM (base64 inflates it ~33%). Fail loud with guidance.
      return _largeFileFailure(fileSizeBytes);
    }

    return _extractor.transcribeAudio(
      rawContent: 'file://$filePath',
      sourceUrl: null,
      skipAsrEngine: asrAlreadyTried,
    );
  }

  TranscriptionResult _largeFileFailure(int fileSizeBytes) {
    final est = _estimateDurationSeconds(fileSizeBytes);
    final estStr = est > 0
        ? ' (estimated ${_formatDuration(est)})'
        : '';
    return TranscriptionResult(
      text: '',
      extractionMethod: 'asr_file_too_large',
      errorMessage: 'Audio file exceeds the ${_mb(maxFileSizeBytes)} '
          'safe chunked-transcription limit.$estStr '
          'Split the recording into shorter segments (under '
          '${_mb(maxFileSizeBytes)} each) or configure an ASR key in Settings.',
    );
  }

  double _estimateDurationSeconds(int bytes) {
    // Heuristic: assume a 128 kbps MP3 stream (a typical lecture recording).
    const bitsPerSecond = 128000;
    return (bytes * 8) / bitsPerSecond;
  }

  String _formatDuration(double seconds) {
    final s = seconds.round();
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }

  String _mb(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';

  /// Detects the audio container from a bounded prefix of [file] (plus, for
  /// an ID3v2-tagged MP3 whose tag pushes the first frame beyond the prefix,
  /// a second bounded slice at the first-frame offset derived from the
  /// header) without reading the whole file (#934).
  Future<AudioContainer> _sniffContainer(File file, int fileSizeBytes) async {
    final raf = await file.open();
    try {
      final prefixLength = min(fileSizeBytes, _sniffPrefixBytes);
      final prefix = Uint8List.fromList(await raf.read(prefixLength));

      // ID3v2: 10-byte header + synchsafe tag size, then the first frame.
      // If the tag extends beyond the sniffed prefix, seek to the frame
      // offset from the header and sniff a bounded slice there instead of
      // falsely rejecting a large-tagged MP3 as unsupported.
      if (prefix.length >= 10 &&
          prefix[0] == 0x49 && // 'I'
          prefix[1] == 0x44 && // 'D'
          prefix[2] == 0x33) {
        // '3'
        var tagSize = 0;
        for (var i = 0; i < 4; i++) {
          tagSize = (tagSize << 7) | (prefix[6 + i] & 0x7F);
        }
        final frameOffset = 10 + tagSize;
        if (frameOffset >= prefix.length && frameOffset < fileSizeBytes) {
          await raf.setPosition(frameOffset);
          final sliceLength =
              min(fileSizeBytes - frameOffset, _sniffPrefixBytes);
          final slice = Uint8List.fromList(await raf.read(sliceLength));
          return AudioChunker.detectContainer(slice);
        }
      }
      return AudioChunker.detectContainer(prefix);
    } catch (e, st) {
      _logger.w('Pipeline: failed to sniff audio header for ${file.path}', e, st);
      return AudioContainer.unknown;
    } finally {
      await raf.close();
    }
  }

  Future<TranscriptionResult> _transcribeFileChunked(
    String filePath,
    int fileSizeBytes,
  ) async {
    final file = File(filePath);
    if (!file.existsSync()) {
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'chunked_file_not_found',
      );
    }

    // Fail fast on an unsupported container from a bounded header prefix
    // (#934): an oversized file (already known to exceed
    // [maxFileSizeBytes]) must not be read fully into memory — allocating
    // the whole recording plus per-chunk copies — just to be rejected as
    // `asr_unsupported_format`, as an unsupported MP4 previously was.
    final container = await _sniffContainer(file, fileSizeBytes);
    if (container == AudioContainer.unknown) {
      _logger.w(
        'Pipeline: rejecting unsupported oversized audio from header '
        'without reading the whole ${_mb(fileSizeBytes)} file: $filePath',
      );
      return const TranscriptionResult(
        text: '',
        extractionMethod: 'asr_unsupported_format',
        errorMessage: 'Unsupported audio format for chunked transcription; '
            'convert to MP3 or WAV, or split the recording into shorter segments.',
      );
    }

    // Frame-aware splitting: each output chunk is a self-contained, decodable
    // audio file (a run of whole MP3 frames, or a complete WAV), never an
    // arbitrary byte slice that loses codec framing.
    final bytes = await file.readAsBytes();
    final chunker = AudioChunker(targetSeconds: _chunkDurationSeconds);
    final chunkResult = chunker.chunk(bytes);

    if (!chunkResult.isSuccess || chunkResult.chunks.isEmpty) {
      _logger.w(
        'Pipeline: chunker could not split audio — ${chunkResult.errorMessage}',
      );
      return TranscriptionResult(
        text: '',
        extractionMethod: 'asr_unsupported_format',
        errorMessage: chunkResult.errorMessage ??
            'Unable to chunk audio for transcription.',
      );
    }

    final tempDir = Directory.systemTemp;
    final chunkDir = Directory(
      '${tempDir.path}/transcription_chunks_${DateTime.now().millisecondsSinceEpoch}',
    );
    await chunkDir.create(recursive: true);

    final baseName = p.basenameWithoutExtension(filePath);
    final ext = p.extension(filePath);
    final chunkPaths = <String>[];

    try {
      final segments = <TranscriptionSegment>[];
      var totalOffset = 0.0;
      var index = 0;
      var failedChunks = 0;
      final failureMessages = <String>[];
      for (final chunk in chunkResult.chunks) {
        final chunkPath = '${chunkDir.path}/${baseName}_chunk_$index$ext';
        final chunkFile = File(chunkPath);
        await chunkFile.writeAsBytes(chunk.bytes);
        chunkPaths.add(chunkPath);

        final asrResult = await _asrEngine!.transcribeFile(filePath: chunkPath);
        if (asrResult.isError) {
          // An error (e.g. Whisper HTTP 429) is not silence: count it so the
          // final result is flagged instead of reported as clean success,
          // while keeping other chunks' segments.
          failedChunks++;
          failureMessages.add(asrResult.errorMessage ?? 'unknown ASR error');
          _logger.w(
            'Pipeline: ASR chunk $index failed: ${asrResult.errorMessage}',
          );
        } else if (asrResult.text.isNotEmpty) {
          if (asrResult.segments != null) {
            for (final seg in asrResult.segments!) {
              segments.add(TranscriptionSegment(
                text: seg.text,
                startSeconds: seg.startSeconds + totalOffset,
                endSeconds: seg.endSeconds + totalOffset,
                confidence: seg.confidence,
              ));
            }
          } else {
            segments.add(TranscriptionSegment(
              text: asrResult.text,
              startSeconds: totalOffset,
              endSeconds: totalOffset + chunk.durationSeconds,
              confidence: asrResult.confidence ?? 0.0,
            ));
          }
        }
        // Each chunk occupies its own slice of the timeline even when it
        // yields no text (silence, noise, a transient failure), so the offset
        // advances by the chunk's real duration — otherwise every later
        // segment shifts earlier.
        totalOffset += chunk.durationSeconds;
        index++;
      }

      if (segments.isEmpty) {
        if (failedChunks > 0) {
          return TranscriptionResult(
            text: '',
            extractionMethod: 'chunked_asr_failed',
            errorMessage:
                'ASR failed for all ${chunkResult.chunks.length} chunk(s): '
                '${failureMessages.join('; ')}',
          );
        }
        return const TranscriptionResult(
          text: '',
          extractionMethod: 'chunked_asr_empty',
        );
      }

      final fullText = segments.map((s) => s.text).join(' ');
      final avgConfidence = segments.fold<double>(
            0.0,
            (sum, s) => sum + s.confidence,
          ) /
          segments.length;

      return TranscriptionResult(
        text: fullText,
        durationSeconds: totalOffset.toInt(),
        extractionMethod:
            failedChunks > 0 ? 'chunked_asr_partial' : 'chunked_asr',
        errorMessage: failedChunks > 0
            ? '$failedChunks of ${chunkResult.chunks.length} chunk(s) '
                'failed ASR transcription: ${failureMessages.join('; ')}'
            : null,
        confidence: avgConfidence,
        segments: segments,
      );
    } catch (e, st) {
      _logger.w('Pipeline: chunked ASR failed', e, st);
      return TranscriptionResult(
        text: '',
        extractionMethod: 'chunked_asr_failed',
        errorMessage: 'Chunked ASR transcription failed: $e',
      );
    } finally {
      for (final chunkPath in chunkPaths) {
        final chunkFile = File(chunkPath);
        if (chunkFile.existsSync()) {
          await chunkFile.delete();
        }
      }
      if (chunkDir.existsSync()) {
        await chunkDir.delete();
      }
    }
  }

  Future<TranscriptionResult> _transcribeUrl(String url) async {
    _logger.d('Pipeline: processing URL $url');

    if (_asrEngine != null && _asrEngine.isAvailable) {
      final downloadedPath = await _downloadToTempFile(url);
      if (downloadedPath == null) {
        _logger.w('Pipeline: failed to download URL $url');
      } else {
        try {
          final fileSizeBytes = await File(downloadedPath).length();
          if (fileSizeBytes > maxFileSizeBytes) {
            _logger.d(
              'Pipeline: downloaded file ${_mb(fileSizeBytes)} > limit, '
              'chunking',
            );
            final chunkResult =
                await _transcribeFileChunked(downloadedPath, fileSizeBytes);
            if (chunkResult.text.isNotEmpty) return chunkResult;
            if (chunkResult.extractionMethod == 'asr_unsupported_format' ||
                chunkResult.isError) {
              return chunkResult;
            }
            return _largeFileFailure(fileSizeBytes);
          }
          final asrResult =
              await _asrEngine.transcribeFile(filePath: downloadedPath);
          if (asrResult.text.isNotEmpty) {
            _logger.d('Pipeline: ASR transcription successful for URL');
            return asrResult;
          }
          _logger.w('Pipeline: ASR returned empty for downloaded URL file');
        } finally {
          final tempFile = File(downloadedPath);
          if (tempFile.existsSync()) {
            await tempFile.delete();
          }
        }
      }
    }

    if (_llmService != null) {
      return _extractor.transcribeAudio(rawContent: url, sourceUrl: null);
    }

    return const TranscriptionResult(
      text: '',
      extractionMethod: 'pipeline_no_handler',
    );
  }

  /// Streams the audio at [url] to a temp file, aborting as soon as the
  /// accumulated bytes exceed [maxFileSizeBytes]. Returns `null` when the
  /// download fails or the ceiling is breached, so an oversized payload is
  /// rejected before/while downloading — never buffered fully in memory and
  /// only then compared. Mirrors the bounded pattern in
  /// `WebScraper.fetchPageContent`.
  Future<String?> _downloadToTempFile(String url) async {
    File? file;
    try {
      final request = http.Request('GET', Uri.parse(url));
      final response = await _httpClient.send(request);
      if (response.statusCode != 200) {
        await response.stream.listen(null).cancel();
        _logger.w('Pipeline: failed to download URL, status ${response.statusCode}');
        return null;
      }
      if ((response.contentLength ?? 0) > maxFileSizeBytes) {
        await response.stream.listen(null).cancel();
        _logger.w('Pipeline: download exceeds the ${_mb(maxFileSizeBytes)} '
            'ceiling (content-length); aborting before buffering $url');
        return null;
      }

      final contentType = response.headers['content-type'] ?? '';
      final ext = _extensionFromContentType(contentType, url);

      final tempDir = Directory.systemTemp;
      final fileName =
          'downloaded_audio_${DateTime.now().millisecondsSinceEpoch}$ext';
      final filePath = '${tempDir.path}/$fileName';
      file = File(filePath);
      final sink = file.openWrite();
      try {
        var total = 0;
        await for (final chunk in response.stream) {
          total += chunk.length;
          if (total > maxFileSizeBytes) {
            _logger.w('Pipeline: download exceeds the ${_mb(maxFileSizeBytes)} '
                'ceiling while streaming; aborting $url');
            await sink.close();
            file = null;
            await File(filePath).delete();
            return null;
          }
          sink.add(chunk);
        }
        await sink.close();
      } catch (e) {
        await sink.close();
        rethrow;
      }

      _logger.d('Pipeline: downloaded URL to $filePath');
      file = null;
      return filePath;
    } catch (e) {
      _logger.w('Pipeline: failed to download URL', e);
      if (file != null && file.existsSync()) {
        await file.delete();
      }
      return null;
    }
  }

  String _extensionFromContentType(String contentType, String url) {
    if (contentType.contains('audio/mpeg') || contentType.contains('audio/mp3')) {
      return '.mp3';
    }
    if (contentType.contains('audio/wav') || contentType.contains('audio/x-wav')) {
      return '.wav';
    }
    if (contentType.contains('audio/ogg')) {
      return '.ogg';
    }
    if (contentType.contains('audio/mp4') || contentType.contains('audio/m4a')) {
      return '.m4a';
    }
    if (contentType.contains('audio/webm')) {
      return '.webm';
    }

    final urlPath = Uri.tryParse(url)?.path ?? '';
    final urlExt = p.extension(urlPath).toLowerCase();
    if (['.mp3', '.wav', '.ogg', '.m4a', '.webm', '.mp4'].contains(urlExt)) {
      return urlExt;
    }

    return '.mp3';
  }

  void dispose() {
    _httpClient.close();
  }
}
