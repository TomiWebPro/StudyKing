import 'dart:async' show StreamIterator;
import 'dart:typed_data';

/// Audio containers the chunker knows how to split safely.
///
/// [mp4] covers MP4/M4A (both are the ISO base media file format) and [webm]
/// covers WebM/Matroska; those are detected so the caller can give a
/// container-specific answer, even when they cannot be split here.
enum AudioContainer { mp3, wav, ogg, mp4, webm, unknown }

/// One frame-aware chunk.
///
/// [bytes] is a self-contained, decodable audio fragment — a run of whole
/// MP3 frames, or a complete WAV file with its own RIFF header — so that no
/// codec-framing is broken at chunk boundaries. [durationSeconds] is the real
/// audio length of the chunk.
class AudioChunk {
  final Uint8List bytes;
  final double durationSeconds;

  const AudioChunk(this.bytes, this.durationSeconds);
}

/// Stable, machine-readable reasons frame-aware chunking can fail.
///
/// The chunker never builds user-facing prose: a failure is returned as an
/// [AudioChunkFailure] (code + parameters) and resolved to a localized
/// message at the presentation boundary.
enum AudioChunkErrorCode {
  emptyAudio,
  unsupportedFormat,
  noValidMp3Frames,
  wavMissingChunks,
  wavTruncatedFmtChunk,
  wavEmptyDataChunk,
  wavTruncatedDataChunk,
  wavInvalidByteRateOrBlockAlign,
  wavChunkSizeAlignsToZero,
  wavNoProgress,
  oggInvalidPageStructure,
  oggNoAudioPages,
}

/// A structured chunker failure: a stable [code] plus the values a caller
/// needs to render an actionable message (never English prose).
class AudioChunkFailure {
  final AudioChunkErrorCode code;

  /// Values referenced by a localized message, e.g. `declaredBytes` and
  /// `availableBytes` for [AudioChunkErrorCode.wavTruncatedDataChunk].
  final Map<String, Object?> params;

  const AudioChunkFailure(this.code, {this.params = const {}});

  /// Compact, non-localized description for log lines.
  String get debugDescription =>
      params.isEmpty ? code.name : '${code.name} $params';

  @override
  bool operator ==(Object other) {
    if (other is! AudioChunkFailure || other.code != code) return false;
    if (other.params.length != params.length) return false;
    for (final entry in params.entries) {
      if (!other.params.containsKey(entry.key) ||
          other.params[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        code,
        Object.hashAllUnordered(
          params.entries.map((e) => Object.hash(e.key, e.value)),
        ),
      );

  @override
  String toString() => 'AudioChunkFailure($debugDescription)';
}

/// Outcome of streaming chunking via [AudioChunker.forEachChunk]: chunks are
/// handed to the callback one at a time and never all materialized, so this
/// summary carries only counts/durations — not the chunks themselves.
class AudioChunkStreamSummary {
  final int chunkCount;
  final double totalDurationSeconds;
  final double? estimatedDurationSeconds;
  final AudioChunkFailure? failure;

  const AudioChunkStreamSummary({
    this.chunkCount = 0,
    this.totalDurationSeconds = 0.0,
    this.estimatedDurationSeconds,
    this.failure,
  });

  /// True when chunking completed without an error and produced >= 1 chunk.
  bool get isSuccess => failure == null && chunkCount > 0;
}

/// Outcome of frame-aware chunking.
class AudioChunkResult {
  final List<AudioChunk> chunks;
  final AudioChunkFailure? failure;
  final double? estimatedDurationSeconds;

  const AudioChunkResult({
    this.chunks = const [],
    this.failure,
    this.estimatedDurationSeconds,
  });

  /// True when at least one valid chunk was produced.
  bool get isSuccess => failure == null && chunks.isNotEmpty;
}

/// Splits an audio byte buffer into frame-aware chunks so each chunk is a valid,
/// self-contained audio file.
///
/// This fixes the byte-split bug in chunked transcription, where cutting a
/// compressed stream (MP3) at an arbitrary byte offset produces chunks whose
/// non-first members lack codec framing — they are rejected or mis-transcribed
/// by the ASR backend, yielding partial/empty transcripts for long lectures.
///
/// Supported containers:
///  - MP3: scans for valid MPEG frame syncs and cuts only on frame boundaries.
///  - WAV: parses the `fmt`/`data` chunks and splits at sample-boundary
///    offsets, re-emitting a complete RIFF header per chunk.
///  - OGG: cuts on whole-page boundaries and repeats the codec header pages
///    (identification/comment/setup) in every chunk so each chunk decodes on
///    its own.
///
/// MP4/M4A and WebM are detected but not split: doing that safely needs a
/// demuxer/remuxer. They return a fail-loud [AudioChunkResult] naming the
/// container, and the caller may still send the file whole to an ASR backend
/// that can decode it.
///
/// Any other container (or an MP3 with no decodable frames) returns a
/// fail-loud [AudioChunkResult] with a typed [AudioChunkFailure] and a
/// best-effort duration estimate, instead of producing broken chunks.
class AudioChunker {
  /// Target duration of each chunk in seconds.
  final int targetSeconds;

  const AudioChunker({this.targetSeconds = 30});

  AudioChunkResult chunk(Uint8List bytes) {
    if (bytes.isEmpty) {
      return const AudioChunkResult(
        failure: AudioChunkFailure(AudioChunkErrorCode.emptyAudio),
      );
    }
    final container = detectContainer(bytes);
    switch (container) {
      case AudioContainer.mp3:
        return _chunkMp3(bytes);
      case AudioContainer.wav:
        return _chunkWav(bytes);
      case AudioContainer.ogg:
        return _chunkOgg(bytes);
      case AudioContainer.mp4:
        return AudioChunkResult(
          failure: const AudioChunkFailure(
            AudioChunkErrorCode.unsupportedFormat,
            params: {'container': 'mp4'},
          ),
          estimatedDurationSeconds: _estimateDurationFromSize(bytes),
        );
      case AudioContainer.webm:
        return AudioChunkResult(
          failure: const AudioChunkFailure(
            AudioChunkErrorCode.unsupportedFormat,
            params: {'container': 'webm'},
          ),
          estimatedDurationSeconds: _estimateDurationFromSize(bytes),
        );
      case AudioContainer.unknown:
        return AudioChunkResult(
          failure: const AudioChunkFailure(AudioChunkErrorCode.unsupportedFormat),
          estimatedDurationSeconds: _estimateDurationFromSize(bytes),
        );
    }
  }

  /// Streaming counterpart of [chunk]: pulls [input] incrementally and
  /// invokes [onChunk] with each frame-aware chunk as soon as it is complete,
  /// awaiting the callback before producing the next chunk. Live memory is
  /// bounded to one input window plus the single chunk being built — the
  /// whole recording and all chunks are never held at once, so an oversized
  /// file (the only case chunking runs on) cannot blow up memory. Errors
  /// that [chunk] reports via [AudioChunkResult.failure] are returned as a
  /// typed [AudioChunkFailure] in the [AudioChunkStreamSummary] instead;
  /// errors thrown by [input] or [onChunk] propagate to the caller.
  Future<AudioChunkStreamSummary> forEachChunk(
    Stream<List<int>> input,
    Future<void> Function(AudioChunk chunk) onChunk,
  ) async {
    final buffer = _StreamingBuffer();
    final iterator = StreamIterator<List<int>>(input);
    var exhausted = false;
    var totalReceived = 0;

    Future<bool> fill() async {
      if (exhausted) return false;
      if (await iterator.moveNext()) {
        totalReceived += iterator.current.length;
        buffer.append(iterator.current);
        return true;
      }
      exhausted = true;
      return false;
    }

    var chunkCount = 0;
    var totalDuration = 0.0;
    Future<void> emit(Uint8List bytes, double durationSeconds) async {
      chunkCount++;
      totalDuration += durationSeconds;
      await onChunk(AudioChunk(bytes, durationSeconds));
    }

    AudioChunkStreamSummary summary({
      AudioChunkFailure? failure,
      double? estimatedDurationSeconds,
    }) => AudioChunkStreamSummary(
      chunkCount: chunkCount,
      totalDurationSeconds: totalDuration,
      estimatedDurationSeconds: estimatedDurationSeconds,
      failure: failure,
    );

    try {
      // --- Container detection (mirrors [detectContainer]) ------------------
      AudioContainer? container;
      var mp3Skip = 0;
      while (container == null) {
        final len = buffer.length;
        final backing = buffer.backing;
        final off = buffer.backingOffset;
        if (len >= 12 &&
            _startsWith(backing, off, 'RIFF') &&
            _startsWith(backing, off + 8, 'WAVE')) {
          container = AudioContainer.wav;
          break;
        }
        if (len >= 3 && _startsWith(backing, off, 'ID3')) {
          if (len < 10) {
            if (await fill()) continue;
            container = AudioContainer.unknown;
            break;
          }
          // Length includes the optional ID3v2 footer (flag 0x10) (#2152).
          final start = _id3v2TagLength(backing, off);
          if (len >= start + 4) {
            if (_parseMp3FrameHeader(backing, off + start) != null) {
              container = AudioContainer.mp3;
              mp3Skip = start;
              break;
            }
            // No frame exactly at the tag end: fall through to the forward
            // scan below, mirroring [detectContainer] (#2152).
          } else {
            if (await fill()) continue;
            container = AudioContainer.unknown;
            break;
          }
        } else if (len >= 4 && _parseMp3FrameHeader(backing, off) != null) {
          container = AudioContainer.mp3;
          break;
        }
        // Forward scan (mirrors [_findFirstMp3Frame]): past leading junk or
        // a mis-sized tag, two consecutive valid frame headers are required
        // so random payload bytes cannot be mistaken for an MP3 stream.
        {
          var foundSkip = -1;
          var needMore = false;
          final scanFrom = (len >= 3 && _startsWith(backing, off, 'ID3'))
              ? _id3v2TagLength(backing, off)
              : 0;
          for (var i = scanFrom + 1; i + 4 <= len; i++) {
            if (!_isFrameSync(backing[off + i], backing[off + i + 1])) {
              continue;
            }
            final frame = _parseMp3FrameHeader(backing, off + i);
            if (frame == null) continue;
            final next = off + i + frame.size;
            if (next + 4 <= off + len) {
              if (_parseMp3FrameHeader(backing, next) != null) {
                foundSkip = i;
              }
              break;
            }
            if (!exhausted) needMore = true;
            break;
          }
          if (foundSkip >= 0) {
            container = AudioContainer.mp3;
            mp3Skip = foundSkip;
            break;
          }
          if (needMore && await fill()) continue;
        }
        // Not enough bytes yet to rule WAV in or out.
        if (len >= 12 || exhausted) {
          container = AudioContainer.unknown;
          break;
        }
        if (!await fill()) {
          container = AudioContainer.unknown;
          break;
        }
      }

      if (totalReceived == 0) {
        return summary(
          failure: const AudioChunkFailure(AudioChunkErrorCode.emptyAudio),
        );
      }
      if (container == AudioContainer.unknown) {
        return summary(
          failure: const AudioChunkFailure(AudioChunkErrorCode.unsupportedFormat),
          estimatedDurationSeconds: _estimateDurationFromByteCount(
            totalReceived,
          ),
        );
      }

      if (container == AudioContainer.mp3) {
        return await _streamMp3(
          buffer,
          fill,
          mp3Skip,
          emit,
          summary,
          () => totalReceived,
        );
      }
      return await _streamWav(buffer, fill, emit, summary, () => totalReceived);
    } finally {
      await iterator.cancel();
    }
  }

  Future<AudioChunkStreamSummary> _streamMp3(
    _StreamingBuffer buffer,
    Future<bool> Function() fill,
    int skip,
    Future<void> Function(Uint8List bytes, double durationSeconds) emit,
    AudioChunkStreamSummary Function({
      AudioChunkFailure? failure,
      double? estimatedDurationSeconds,
    })
    summary,
    int Function() totalReceived,
  ) async {
    if (skip > 0) buffer.consume(skip < buffer.length ? skip : buffer.length);
    final current = BytesBuilder();
    var accum = 0.0; // duration of frames since the current chunk started
    var framesInCurrent = 0;
    var totalFrames = 0;

    // Mirrors [_buildFrames]: a frame that pushes the running duration to
    // the target starts the next chunk; the previous run is flushed first.
    while (true) {
      if (buffer.length >= 4 && _isFrameSync(buffer[0], buffer[1])) {
        final header = _parseMp3FrameHeader(
          buffer.backing,
          buffer.backingOffset,
        );
        if (header != null) {
          if (buffer.length < header.size) {
            if (await fill()) continue;
            break; // truncated final frame: discard it, keep prior frames
          }
          final fdur = header.samples / header.sampleRate;
          accum += fdur;
          totalFrames++;
          if (accum >= targetSeconds && framesInCurrent > 0) {
            await emit(Uint8List.fromList(current.takeBytes()), accum - fdur);
            current.add(buffer.peek(0, header.size));
            framesInCurrent = 1;
            accum = fdur;
          } else {
            current.add(buffer.peek(0, header.size));
            framesInCurrent++;
          }
          buffer.consume(header.size);
          continue;
        }
      }
      if (buffer.length < 4) {
        if (await fill()) continue;
        break;
      }
      buffer.consume(1); // junk byte; scan forward to the next sync
    }

    if (totalFrames == 0) {
      return summary(
        failure: const AudioChunkFailure(AudioChunkErrorCode.noValidMp3Frames),
        estimatedDurationSeconds: _estimateDurationFromByteCount(
          totalReceived(),
        ),
      );
    }
    if (framesInCurrent > 0) {
      await emit(Uint8List.fromList(current.takeBytes()), accum);
    }
    return summary();
  }

  Future<AudioChunkStreamSummary> _streamWav(
    _StreamingBuffer buffer,
    Future<bool> Function() fill,
    Future<void> Function(Uint8List bytes, double durationSeconds) emit,
    AudioChunkStreamSummary Function({
      AudioChunkFailure? failure,
      double? estimatedDurationSeconds,
    })
    summary,
    int Function() totalReceived,
  ) async {
    // Header scan: buffer only until the fmt/data headers are located.
    // Buffer start is still the file start here (nothing consumed yet).
    (int, int)? fmt;
    (int, int)? data;
    while (fmt == null || data == null) {
      final view = buffer.materialize();
      fmt = _findWavChunk(view, 'fmt ');
      data = _findWavChunk(view, 'data');
      if (fmt != null && data != null) break;
      if (!await fill()) {
        return summary(
          failure: const AudioChunkFailure(AudioChunkErrorCode.wavMissingChunks),
          estimatedDurationSeconds: _estimateDurationFromByteCount(
            totalReceived(),
          ),
        );
      }
    }
    final (dataOffset, dataSize) = data;
    final (fmtOff, fmtSize) = fmt;
    if (dataSize == 0) {
      return summary(
        failure: const AudioChunkFailure(AudioChunkErrorCode.wavEmptyDataChunk),
      );
    }
    final view = buffer.materialize();
    final byteRate = _le(view, fmtOff + 8, 4);
    final blockAlign = _le(view, fmtOff + 12, 2);
    if (byteRate <= 0 || blockAlign <= 0) {
      return summary(
        failure: const AudioChunkFailure(
          AudioChunkErrorCode.wavInvalidByteRateOrBlockAlign,
        ),
        estimatedDurationSeconds: _estimateDurationFromByteCount(
          totalReceived(),
        ),
      );
    }
    final fmtBytes = _slice(view, fmtOff, fmtOff + fmtSize);
    final chunkSize = targetSeconds * byteRate;
    final alignedChunk = chunkSize - (chunkSize % blockAlign);
    if (alignedChunk <= 0) {
      return summary(
        failure: const AudioChunkFailure(
          AudioChunkErrorCode.wavChunkSizeAlignsToZero,
        ),
        estimatedDurationSeconds: _estimateDurationFromByteCount(
          totalReceived(),
        ),
      );
    }

    buffer.consume(dataOffset < buffer.length ? dataOffset : buffer.length);
    final current = BytesBuilder();
    var remaining = dataSize;
    var emitted = 0;
    while (remaining > 0) {
      if (buffer.isEmpty) {
        if (!await fill()) break;
        continue;
      }
      final want = alignedChunk - current.length;
      final take = buffer.length < want
          ? (buffer.length < remaining ? buffer.length : remaining)
          : (want < remaining ? want : remaining);
      current.add(buffer.peek(0, take));
      buffer.consume(take);
      remaining -= take;
      if (current.length >= alignedChunk) {
        final slice = Uint8List.fromList(current.takeBytes());
        emitted++;
        await emit(_buildWav(fmtBytes, slice), slice.length / byteRate);
      }
    }
    if (current.length > 0) {
      final slice = Uint8List.fromList(current.takeBytes());
      emitted++;
      await emit(_buildWav(fmtBytes, slice), slice.length / byteRate);
    }
    if (emitted == 0) {
      return summary(
        failure: const AudioChunkFailure(AudioChunkErrorCode.wavNoProgress),
        estimatedDurationSeconds: _estimateDurationFromByteCount(
          totalReceived(),
        ),
      );
    }
    return summary(estimatedDurationSeconds: dataSize / byteRate);
  }

  // ---------------------------------------------------------------------------
  // Container detection
  // ---------------------------------------------------------------------------

  /// Detects the container from (a prefix of) an audio buffer.
  ///
  /// Exposed so callers can sniff a bounded header prefix and reject
  /// unsupported containers before reading a whole oversized file into
  /// memory. A buffer truncated before the first MP3 frame may report
  /// [AudioContainer.unknown]; callers sniffing a prefix of an ID3-tagged
  /// file should re-sniff at the first-frame offset (see
  /// `TranscriptionPipeline`).
  static AudioContainer detectContainer(Uint8List b) {
    // A RIFF/WAVE header is definitive and must win over the forward MP3
    // frame scan below: PCM payload bytes can accidentally look like MPEG
    // frame headers (#2152).
    if (b.length >= 12 && _startsWith(b, 0, 'RIFF') && _startsWith(b, 8, 'WAVE')) {
      return AudioContainer.wav;
    }

    // Skip a leading ID3v2 tag (common on real MP3 files, footer included)
    // and scan forward to the first run of valid frames instead of
    // requiring one exactly after the tag (#2152).
    final start = _id3v2End(b);
    if (_findFirstMp3Frame(b, start) != null) {
      return AudioContainer.mp3;
    }
    if (b.length >= 4 && _startsWith(b, 0, 'OggS')) {
      return AudioContainer.ogg;
    }
    // ISO base media (MP4/M4A/MOV): a `ftyp` box right after its 4-byte size.
    if (b.length >= 12 && _startsWith(b, 4, 'ftyp')) {
      return AudioContainer.mp4;
    }
    // EBML magic, shared by WebM and Matroska.
    if (b.length >= 4 &&
        b[0] == 0x1A &&
        b[1] == 0x45 &&
        b[2] == 0xDF &&
        b[3] == 0xA3) {
      return AudioContainer.webm;
    }
    return AudioContainer.unknown;
  }

  /// End offset of a leading ID3v2 tag (10-byte header + synchsafe body size
  /// + optional 10-byte footer, flag 0x10), or 0 when there is no tag.
  static int _id3v2End(Uint8List b) => _id3v2TagLength(b, 0);

  /// Total length of the ID3v2 tag at [offset] (header + body + optional
  /// footer), or 0 when there is no tag there.
  static int _id3v2TagLength(Uint8List b, int offset) {
    if (b.length < offset + 10 || !_startsWith(b, offset, 'ID3')) return 0;
    // Synchsafe size in header bytes [6..9] is the body length after the
    // 10-byte header and excludes an optional footer.
    var size = 0;
    for (var i = 0; i < 4; i++) {
      size = (size << 7) | (b[offset + 6 + i] & 0x7F);
    }
    final hasFooter = (b[offset + 5] & 0x10) != 0;
    return 10 + size + (hasFooter ? 10 : 0);
  }

  /// First offset at or after [start] holding a decodable MPEG frame.
  ///
  /// A frame exactly at [start] is accepted directly; when scanning past
  /// junk (ID3 padding, a footer we mis-sized, arbitrary leading bytes) two
  /// consecutive frames are required so random payload bytes cannot be
  /// mistaken for an MP3 stream.
  static int? _findFirstMp3Frame(Uint8List b, int start) {
    if (_parseMp3Frame(b, start) != null) return start;
    var i = start + 1;
    while (i + 4 <= b.length) {
      if (_isFrameSync(b[i], b[i + 1])) {
        final f = _parseMp3Frame(b, i);
        if (f != null && _parseMp3Frame(b, i + f.size) != null) return i;
      }
      i += 1;
    }
    return null;
  }

  static bool _startsWith(Uint8List b, int offset, String ascii) {
    for (var i = 0; i < ascii.length; i++) {
      if (offset + i >= b.length || b[offset + i] != ascii.codeUnitAt(i)) {
        return false;
      }
    }
    return true;
  }

  // ---------------------------------------------------------------------------
  // MP3 frame-aware chunking
  // ---------------------------------------------------------------------------

  /// Bitrate (kbps) for a given MPEG version (3=MPEG-1, 2=MPEG-2, 0=MPEG-2.5),
  /// layer (3=Layer I, 2=Layer II, 1=Layer III) and bitrate index (1..14).
  /// Tables are the canonical ISO 11172-3 / 13818-3 bitrate tables (index
  /// 0 = free, 15 = illegal; both return 0 so such headers are rejected as
  /// undecodable). MPEG-2 and MPEG-2.5 share one set of tables.
  static int _bitrateKbps(int version, int layer, int idx) {
    if (idx == 0 || idx == 0xF) return 0;
    const mpeg1L1 = [
      32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448
    ];
    const mpeg1L2 = [
      32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384
    ];
    const mpeg1L3 = [
      32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320
    ];
    const mpeg2L1 = [
      32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256
    ];
    const mpeg2L2 = [8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];
    const mpeg2L3 = [8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];
    final List<int> table;
    if (version == 3) {
      table = layer == 3
          ? mpeg1L1
          : layer == 2
              ? mpeg1L2
              : mpeg1L3;
    } else {
      table = layer == 3
          ? mpeg2L1
          : layer == 2
              ? mpeg2L2
              : mpeg2L3;
    }
    final i = idx - 1;
    return (i >= 0 && i < table.length) ? table[i] : 0;
  }

  /// Parses a single MPEG audio frame header at [offset] without requiring
  /// the whole frame to be present in [b] yet (the streaming chunker needs
  /// this to tell an incomplete frame from an invalid header). Returns null
  /// if the 4 header bytes are not a decodable frame header.
  static _Mp3Frame? _parseMp3FrameHeader(Uint8List b, int offset) {
    if (offset + 4 > b.length) return null;
    final b0 = b[offset];
    final b1 = b[offset + 1];
    // 11-bit sync: 0xFF followed by 111 in the top 3 bits of the second byte.
    if (b0 != 0xFF || (b1 & 0xE0) != 0xE0) return null;

    final version = (b1 >> 3) & 0x3; // 3 = MPEG-1, 2 = MPEG-2, 1 = reserved, 0 = MPEG-2.5
    final layer = (b1 >> 1) & 0x3; // 3 = Layer I, 2 = Layer II, 1 = Layer III
    if (version == 1 || layer == 0) return null; // reserved

    final b2 = b[offset + 2];
    final bitrateIdx = (b2 >> 4) & 0xF;
    final sampleIdx = (b2 >> 2) & 0x3;
    final padding = (b2 >> 1) & 0x1;
    if (bitrateIdx == 0 || bitrateIdx == 0xF) return null; // free / illegal
    if (sampleIdx == 0x3) return null; // reserved sample rate

    final isMpeg1 = version == 3;
    final isMpeg25 = version == 0; // MPEG-2.5 halves the MPEG-2 sample rate again
    final bitrateKbps = _bitrateKbps(version, layer, bitrateIdx);
    if (bitrateKbps == 0) return null;

    final sampleRate = switch (sampleIdx) {
      0 => isMpeg1
          ? 44100
          : isMpeg25
              ? 11025
              : 22050,
      1 => isMpeg1
          ? 48000
          : isMpeg25
              ? 12000
              : 24000,
      2 => isMpeg1
          ? 32000
          : isMpeg25
              ? 8000
              : 16000,
      _ => 0,
    };

    final int frameSize;
    final int samples;
    if (layer == 3) {
      // Layer I
      frameSize = ((12 * bitrateKbps * 1000 / sampleRate).floor() + padding) * 4;
      samples = 384;
    } else if (layer == 2) {
      // Layer II always carries 1152 samples, so its ISO frame length uses
      // the 144 factor for every MPEG version (the 72 factor is MPEG-2/2.5
      // Layer III only).
      frameSize = (144 * bitrateKbps * 1000 / sampleRate).floor() + padding;
      samples = 1152;
    } else {
      // Layer III (layer == 1)
      final factor = isMpeg1 ? 144 : 72;
      frameSize = (factor * bitrateKbps * 1000 / sampleRate).floor() + padding;
      samples = isMpeg1 ? 1152 : 576;
    }

    if (frameSize <= 0) return null;

    return _Mp3Frame(
      offset: offset,
      size: frameSize,
      samples: samples,
      sampleRate: sampleRate,
    );
  }

  /// Parses a complete MPEG frame at [offset]: a valid header whose frame
  /// bytes are fully present in [b].
  static _Mp3Frame? _parseMp3Frame(Uint8List b, int offset) {
    final frame = _parseMp3FrameHeader(b, offset);
    if (frame == null || offset + frame.size > b.length) return null;
    return frame;
  }

  static bool _isFrameSync(int b0, int b1) =>
      b0 == 0xFF && (b1 & 0xE0) == 0xE0;

  AudioChunkResult _chunkMp3(Uint8List b) {
    final start = _id3v2End(b);

    final frames = <_Mp3Frame>[];
    int i = start;
    while (i + 4 <= b.length) {
      if (_isFrameSync(b[i], b[i + 1])) {
        final f = _parseMp3Frame(b, i);
        if (f != null) {
          frames.add(f);
          i += f.size;
          continue;
        }
      }
      // Not a valid frame header here; scan forward to the next sync. This
      // also recovers from any ID3v2 extended-header bytes we skipped above.
      i += 1;
    }

    if (frames.isEmpty) {
      return AudioChunkResult(
        failure: const AudioChunkFailure(AudioChunkErrorCode.noValidMp3Frames),
        estimatedDurationSeconds: _estimateDurationFromSize(b),
      );
    }

    final chunks = _buildFrames(frames, b);
    final totalDur = frames.fold(
      0.0,
      (s, f) => s + f.samples / f.sampleRate,
    );
    return AudioChunkResult(chunks: chunks, estimatedDurationSeconds: totalDur);
  }

  /// Groups whole-frame runs into ~[targetSeconds] chunks. Each chunk is a
  /// contiguous byte slice spanning whole frames, so it is valid audio.
  List<AudioChunk> _buildFrames(List<_Mp3Frame> frames, Uint8List b) {
    final chunks = <AudioChunk>[];
    var ci = 0; // first frame index of the current chunk
    var accum = 0.0;
    for (var fi = 0; fi < frames.length; fi++) {
      final f = frames[fi];
      final fdur = f.samples / f.sampleRate;
      accum += fdur;
      if (accum >= targetSeconds && ci < fi) {
        // Flush [ci .. fi-1]; the next chunk starts at frames[fi].
        chunks.add(AudioChunk(
          _slice(b, frames[ci].offset, frames[fi].offset),
          accum - fdur,
        ));
        ci = fi;
        accum = fdur;
      }
    }
    if (ci < frames.length) {
      chunks.add(AudioChunk(
        _slice(b, frames[ci].offset, frames.last.offset + frames.last.size),
        accum,
      ));
    }
    return chunks;
  }

  /// Zero-copy view of `b[start..end)` (#2154), clamped to the buffer
  /// (#1911) so a helper must never throw a RangeError out of `chunk()` on
  /// malformed input. Chunk boundaries are whole frames, so a view is a
  /// valid, self-contained audio fragment; avoiding the double copy
  /// (`sublist` then `setRange`) keeps whole-file chunking cheap.
  Uint8List _slice(Uint8List b, int start, int end) {
    final safeStart = start.clamp(0, b.length);
    final safeEnd = end.clamp(safeStart, b.length);
    return Uint8List.sublistView(b, safeStart, safeEnd);
  }

  // ---------------------------------------------------------------------------
  // WAV sample-boundary chunking
  // ---------------------------------------------------------------------------

  AudioChunkResult _chunkWav(Uint8List b) {
    final fmt = _findWavChunk(b, 'fmt ');
    final data = _findWavChunk(b, 'data');
    if (fmt == null || data == null) {
      return AudioChunkResult(
        failure: const AudioChunkFailure(AudioChunkErrorCode.wavMissingChunks),
        estimatedDurationSeconds: _estimateDurationFromSize(b),
      );
    }
    final (dataOffset, dataSize) = data;
    final (fmtOff, fmtSize) = fmt;

    // The fmt fields read below live in the first 16 bytes of the chunk; a
    // short or truncated fmt chunk cannot be read safely.
    if (fmtSize < 16 || fmtOff + fmtSize > b.length) {
      return AudioChunkResult(
        failure: const AudioChunkFailure(AudioChunkErrorCode.wavTruncatedFmtChunk),
        estimatedDurationSeconds: _estimateDurationFromSize(b),
      );
    }
    if (dataSize == 0) {
      return const AudioChunkResult(
        failure: AudioChunkFailure(AudioChunkErrorCode.wavEmptyDataChunk),
      );
    }
    // Streaming writers leave a placeholder (0xFFFFFFFF) in the data size
    // field and truncated files simply end early: in both cases the declared
    // data runs past the buffer. Reject the header here instead of letting
    // the slicing below throw a raw RangeError.
    if (dataOffset + dataSize > b.length) {
      final available = b.length - dataOffset;
      return AudioChunkResult(
        failure: AudioChunkFailure(
          AudioChunkErrorCode.wavTruncatedDataChunk,
          params: {'declaredBytes': dataSize, 'availableBytes': available},
        ),
        estimatedDurationSeconds: _estimateDurationFromSize(b),
      );
    }

    // fmt data layout: audioFormat(2) channels(2) sampleRate(4) byteRate(4)
    // blockAlign(2) bitsPerSample(2).
    final byteRate = _le(b, fmtOff + 8, 4); // bytesPerSec
    final blockAlign = _le(b, fmtOff + 12, 2);
    if (byteRate <= 0 || blockAlign <= 0) {
      return AudioChunkResult(
        failure: const AudioChunkFailure(
          AudioChunkErrorCode.wavInvalidByteRateOrBlockAlign,
        ),
        estimatedDurationSeconds: _estimateDurationFromSize(b),
      );
    }

    final fmtBytes = _slice(b, fmtOff, fmtOff + fmtSize);

    final chunkSize = (targetSeconds * byteRate);
    final alignedChunk = chunkSize - (chunkSize % blockAlign);
    // A corrupt header (e.g. byteRate=1, blockAlign=65535) can align down to
    // a zero-size chunk; looping on it would never advance `offset`.
    if (alignedChunk <= 0) {
      return AudioChunkResult(
        failure: const AudioChunkFailure(
          AudioChunkErrorCode.wavChunkSizeAlignsToZero,
        ),
        estimatedDurationSeconds: _estimateDurationFromSize(b),
      );
    }

    final chunks = <AudioChunk>[];
    var offset = dataOffset;
    while (offset < dataOffset + dataSize) {
      var end = offset + alignedChunk;
      if (end > dataOffset + dataSize) end = dataOffset + dataSize;
      if (end <= offset) {
        return AudioChunkResult(
          failure: const AudioChunkFailure(AudioChunkErrorCode.wavNoProgress),
          estimatedDurationSeconds: _estimateDurationFromSize(b),
        );
      }
      final slice = _slice(b, offset, end);
      final dur = slice.length / byteRate;
      chunks.add(AudioChunk(_buildWav(fmtBytes, slice), dur));
      offset = end;
    }

    return AudioChunkResult(
      chunks: chunks,
      estimatedDurationSeconds: dataSize / byteRate,
    );
  }

  /// Reassembles a WAV file from its original `fmt ` chunk bytes and a slice
  /// of the `data` chunk.
  static Uint8List _buildWav(Uint8List fmtBytes, Uint8List dataSlice) {
    // RIFF header: 'RIFF' + size + 'WAVE' + 'fmt ' + size + fmt + 'data' + size + data
    final dataLen = dataSlice.length;
    // RIFF size = total file length - 8: WAVE(4) + fmt header(8) + fmt +
    // data header(8) + data, i.e. 20 + fmt + data.
    final riffSize = 20 + fmtBytes.length + dataLen;
    final out = BytesBuilder()
      ..add(_ascii('RIFF'))
      ..add(_packLe(riffSize, 4))
      ..add(_ascii('WAVE'))
      ..add(_ascii('fmt '))
      ..add(_packLe(fmtBytes.length, 4))
      ..add(fmtBytes)
      ..add(_ascii('data'))
      ..add(_packLe(dataLen, 4))
      ..add(dataSlice);
    return Uint8List.fromList(out.toBytes());
  }

  static (int, int)? _findWavChunk(Uint8List b, String id) {
    // 12-byte RIFF header, then chunks: id(4) + size(4) + data.
    var o = 12;
    while (o + 8 <= b.length) {
      if (_startsWith(b, o, id)) {
        final size = _le(b, o + 4, 4);
        return (o + 8, size);
      }
      final size = _le(b, o + 4, 4);
      o += 8 + size;
      if (size.isOdd) o += 1; // WAV chunks are word aligned.
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Ogg page-boundary chunking
  // ---------------------------------------------------------------------------

  /// Splits an Ogg stream on whole-page boundaries.
  ///
  /// A page is the Ogg multiplexing unit, so a run of whole pages is always a
  /// structurally valid Ogg stream. Each emitted chunk additionally repeats
  /// the stream's codec header pages (OpusHead/OpusTags, Vorbis id/comment/
  /// setup, ...), which only occur once at the start of the original file but
  /// are required for a decoder to make sense of any later page.
  AudioChunkResult _chunkOgg(Uint8List b) {
    final pages = _parseOggPages(b);
    if (pages == null || pages.isEmpty) {
      return AudioChunkResult(
        failure: const AudioChunkFailure(
          AudioChunkErrorCode.oggInvalidPageStructure,
        ),
        estimatedDurationSeconds: _estimateDurationFromSize(b),
      );
    }

    // Follow the first logical stream; chained/multiplexed streams keep their
    // own pages and would interleave header pages confusingly.
    final serial = pages.first.serial;
    final streamPages = pages.where((p) => p.serial == serial).toList();

    // The first audio page is the first page that completes packets, i.e.
    // carries a positive granule position. Everything before it is codec
    // header data.
    final firstAudio = streamPages.indexWhere((p) => p.granulePosition > 0);
    if (firstAudio <= 0) {
      return AudioChunkResult(
        failure: const AudioChunkFailure(AudioChunkErrorCode.oggNoAudioPages),
        estimatedDurationSeconds: _estimateDurationFromSize(b),
      );
    }

    final headerBytes = <int>[
      for (final page in streamPages.sublist(0, firstAudio))
        ...b.sublist(page.offset, page.offset + page.length),
    ];
    final sampleRate = _oggSampleRate(b, streamPages.first) ?? 48000;

    final chunks = <AudioChunk>[];
    var startIdx = firstAudio;
    var startGranule = streamPages[firstAudio - 1].granulePosition;
    if (startGranule < 0) startGranule = 0;
    var chunkDuration = 0.0;

    for (var i = firstAudio; i < streamPages.length; i++) {
      final page = streamPages[i];
      if (page.granulePosition >= 0) {
        chunkDuration = (page.granulePosition - startGranule) / sampleRate;
      }
      final isLast = i == streamPages.length - 1;
      // Only cut before a page that starts a fresh packet: a page whose
      // "continued" flag is set begins mid-packet, so cutting there would
      // truncate it.
      final nextIsCuttable =
          isLast || (streamPages[i + 1].headerType & 0x01) == 0;
      final reachedTarget = chunkDuration >= targetSeconds;
      if (isLast || (reachedTarget && nextIsCuttable)) {
        final audioBytes = <int>[
          for (var j = startIdx; j <= i; j++)
            ...b.sublist(
              streamPages[j].offset,
              streamPages[j].offset + streamPages[j].length,
            ),
        ];
        chunks.add(AudioChunk(
          Uint8List.fromList([...headerBytes, ...audioBytes]),
          chunkDuration,
        ));
        startIdx = i + 1;
        if (page.granulePosition >= 0) startGranule = page.granulePosition;
        chunkDuration = 0;
      }
    }

    final lastGranule = streamPages.last.granulePosition;
    return AudioChunkResult(
      chunks: chunks,
      estimatedDurationSeconds: lastGranule > 0
          ? lastGranule / sampleRate
          : _estimateDurationFromSize(b),
    );
  }

  /// Parses the Ogg page chain, or returns null when the stream is truncated
  /// or not a valid chain of pages.
  static List<_OggPage>? _parseOggPages(Uint8List b) {
    final pages = <_OggPage>[];
    var o = 0;
    while (o < b.length) {
      if (o + 27 > b.length || !_startsWith(b, o, 'OggS')) return null;
      final nseg = b[o + 26];
      if (o + 27 + nseg > b.length) return null;
      var payload = 0;
      for (var i = 0; i < nseg; i++) {
        payload += b[o + 27 + i];
      }
      final length = 27 + nseg + payload;
      if (o + length > b.length) return null;
      pages.add(_OggPage(
        offset: o,
        length: length,
        granulePosition: _le64(b, o + 6),
        headerType: b[o + 5],
        serial: _le(b, o + 14, 4),
      ));
      o += length;
    }
    return pages;
  }

  /// Sample rate (Hz) the Ogg granule position is expressed in, read from the
  /// codec identification header, or null for an unknown codec.
  ///
  /// Opus always uses a 48 kHz granule clock regardless of the input rate;
  /// Vorbis and Speex carry their rate in the identification header.
  static int? _oggSampleRate(Uint8List b, _OggPage firstHeaderPage) {
    final nseg = b[firstHeaderPage.offset + 26];
    final payload = firstHeaderPage.offset + 27 + nseg;

    if (_startsWith(b, payload, 'OpusHead')) return 48000;
    // Vorbis id header: type(1) 'vorbis' version(4) channels(1) rate(4).
    if (payload + 16 <= b.length &&
        b[payload] == 1 &&
        _startsWith(b, payload + 1, 'vorbis')) {
      return _le(b, payload + 12, 4);
    }
    // Speex header: 'Speex   ' version(20) version_id(4) header_size(4) rate(4).
    if (_startsWith(b, payload, 'Speex   ') && payload + 40 <= b.length) {
      return _le(b, payload + 36, 4);
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Shared helpers
  // ---------------------------------------------------------------------------

  static int _le(Uint8List b, int offset, int bytes) {
    var v = 0;
    for (var i = 0; i < bytes; i++) {
      v |= (b[offset + i] & 0xFF) << (8 * i);
    }
    return v;
  }

  /// 64-bit little-endian read. Ogg granule positions are unsigned 64-bit but
  /// use all-ones to mean "no packet completed"; Dart's signed 64-bit int
  /// yields -1 for exactly that case, which callers check for.
  static int _le64(Uint8List b, int offset) {
    var v = 0;
    for (var i = 0; i < 8; i++) {
      v |= (b[offset + i] & 0xFF) << (8 * i);
    }
    return v;
  }

  static List<int> _packLe(int value, int width) =>
      List<int>.generate(width, (i) => (value >> (8 * i)) & 0xFF);

  static List<int> _ascii(String s) => s.codeUnits;

  static double _estimateDurationFromSize(Uint8List b) =>
      estimateDuration(b, b.length);

  /// Best-effort duration estimate (seconds) for a file of [totalBytes] whose
  /// leading [header] bytes are available (#2153).
  ///
  /// A WAV header carries the exact byte rate, so its estimate matches the
  /// real duration; MP3 and unknown containers fall back to the 128 kbps MP3
  /// heuristic used for lecture recordings.
  static double estimateDuration(Uint8List header, int totalBytes) {
    if (totalBytes <= 0) return 0;
    if (header.length >= 12 &&
        _startsWith(header, 0, 'RIFF') &&
        _startsWith(header, 8, 'WAVE')) {
      final fmt = _findWavChunk(header, 'fmt ');
      if (fmt != null) {
        final byteRate = _le(header, fmt.$1 + 8, 4);
        if (byteRate > 0) return totalBytes / byteRate;
      }
    }
    return (totalBytes * 8) / 128000;
  }

  static double _estimateDurationFromByteCount(int byteCount) {
    // Heuristic: assume a 128 kbps MP3 stream (a typical lecture recording).
    // Used by the streaming chunker, which only knows the byte total.
    const bitsPerSecond = 128000;
    return (byteCount * 8) / bitsPerSecond;
  }
}

/// Sliding byte window for streaming chunking: appends compact the consumed
/// prefix, so the live window is one input chunk plus any incomplete
/// frame/header bytes — never the whole recording.
class _StreamingBuffer {
  Uint8List _data = Uint8List(0);
  int _start = 0;

  Uint8List get backing => _data;
  int get backingOffset => _start;
  int get length => _data.length - _start;
  bool get isEmpty => length == 0;

  int operator [](int i) => _data[_start + i];

  Uint8List peek(int offset, int count) =>
      _data.sublist(_start + offset, _start + offset + count);

  Uint8List materialize() => _data.sublist(_start);

  void append(List<int> chunk) {
    if (chunk.isEmpty) return;
    final alive = materialize();
    final next = Uint8List(alive.length + chunk.length)
      ..setRange(0, alive.length, alive)
      ..setRange(alive.length, alive.length + chunk.length, chunk);
    _data = next;
    _start = 0;
  }

  void consume(int count) {
    _start += count;
    if (_start >= _data.length && _start > 0) {
      _data = Uint8List(0);
      _start = 0;
    }
  }
}


class _Mp3Frame {
  final int offset;
  final int size;
  final int samples;
  final int sampleRate;

  const _Mp3Frame({
    required this.offset,
    required this.size,
    required this.samples,
    required this.sampleRate,
  });
}

class _OggPage {
  final int offset;
  final int length;
  final int granulePosition;
  final int headerType;
  final int serial;

  const _OggPage({
    required this.offset,
    required this.length,
    required this.granulePosition,
    required this.headerType,
    required this.serial,
  });
}
