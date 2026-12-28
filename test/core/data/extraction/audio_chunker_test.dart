import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/extraction/audio_chunker.dart';

/// MPEG-1 Layer III, 128 kbps, 44100 Hz frame header.
/// Frame size = 144 * 128000 / 44100 = 417 bytes; 1152 samples/frame.
const _kMp3FrameSize = 417;
const _kMp3SamplesPerFrame = 1152;
const _kMp3SampleRate = 44100;
const _kMp3Header = [0xFF, 0xFB, 0x90, 0x00];

Uint8List _buildSyntheticMp3(int numFrames) {
  final bytes = Uint8List(numFrames * _kMp3FrameSize);
  for (var f = 0; f < numFrames; f++) {
    final off = f * _kMp3FrameSize;
    bytes[off] = _kMp3Header[0];
    bytes[off + 1] = _kMp3Header[1];
    bytes[off + 2] = _kMp3Header[2];
    bytes[off + 3] = _kMp3Header[3];
  }
  return bytes;
}

Uint8List _packLe(int value, int width) {
  return Uint8List.fromList(
    List<int>.generate(width, (i) => (value >> (8 * i)) & 0xFF),
  );
}

/// Builds a canonical PCM WAV (RIFF/WAVE/fmt/data) with [dataBytes] of audio.
Uint8List _buildSyntheticWav({
  required int dataBytes,
  int sampleRate = 44100,
  int channels = 1,
  int bitsPerSample = 16,
  int? byteRateOverride,
  int? blockAlignOverride,
}) {
  final byteRate =
      byteRateOverride ?? sampleRate * channels * (bitsPerSample ~/ 8);
  final blockAlign =
      blockAlignOverride ?? channels * (bitsPerSample ~/ 8);
  final fmt = Uint8List(16)
    ..setRange(0, 2, _packLe(1, 2)) // audioFormat = 1 (PCM)
    ..setRange(2, 4, _packLe(channels, 2))
    ..setRange(4, 8, _packLe(sampleRate, 4))
    ..setRange(8, 12, _packLe(byteRate, 4))
    ..setRange(12, 14, _packLe(blockAlign, 2))
    ..setRange(14, 16, _packLe(bitsPerSample, 2));

  final bb = BytesBuilder();
  bb.add(Uint8List.fromList([0x52, 0x49, 0x46, 0x46])); // RIFF
  bb.add(_packLe(4 + fmt.length + 8 + dataBytes, 4)); // file size
  bb.add(Uint8List.fromList('WAVE'.codeUnits));
  bb.add(Uint8List.fromList([0x66, 0x6D, 0x74, 0x20])); // fmt
  bb.add(_packLe(fmt.length, 4));
  bb.add(fmt);
  bb.add(Uint8List.fromList([0x64, 0x61, 0x74, 0x61])); // data
  bb.add(_packLe(dataBytes, 4));
  bb.add(Uint8List(dataBytes)); // silence
  return Uint8List.fromList(bb.toBytes());
}

int _indexOf(Uint8List bytes, List<int> needle, [int start = 0]) {
  outer:
  for (var i = start; i + needle.length <= bytes.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (bytes[i + j] != needle[j]) continue outer;
    }
    return i;
  }
  return -1;
}

/// Reads a little-endian unsigned int of [width] bytes at [offset].
int _le(Uint8List b, int offset, int width) {
  var v = 0;
  for (var i = 0; i < width; i++) {
    v |= (b[offset + i] & 0xFF) << (8 * i);
  }
  return v;
}

double _mp3Duration(int frames) => frames * _kMp3SamplesPerFrame / _kMp3SampleRate;

// ---------------------------------------------------------------------------
// Canonical ISO 11172-3 / 13818-3 bitrate tables (kbps) for bitrate index
// 1..14. MPEG-2 and MPEG-2.5 share one set of tables (issue #815).
// ---------------------------------------------------------------------------
const _kMpeg1L1 = [
  32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448
];
const _kMpeg1L2 = [
  32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384
];
const _kMpeg1L3 = [
  32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320
];
const _kMpeg2L1 = [
  32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256
];
const _kMpeg2L2 = [8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];
const _kMpeg2L3 = [8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];

/// Builds a synthetic CBR MP3 stream for one (versionBits, layerBits,
/// bitrateIndex) combination: [frames] zero-payload frames with a valid
/// header each, sized with the ISO frame-size formula for [kbps] at
/// [sampleRate] (sample-rate index 0, no padding).
Uint8List _buildMp3Stream({
  required int versionBits,
  required int layerBits,
  required int bitrateIndex,
  required int kbps,
  required int sampleRate,
  required int frames,
}) {
  final int frameSize;
  if (layerBits == 3) {
    // Layer I: 384 samples/frame in 4-byte slots.
    frameSize = ((12 * kbps * 1000) ~/ sampleRate) * 4;
  } else if (layerBits == 2) {
    // Layer II always carries 1152 samples: factor 144 for every version.
    frameSize = (144 * kbps * 1000) ~/ sampleRate;
  } else {
    // Layer III: 72 applies only to MPEG-2/2.5.
    final factor = versionBits == 3 ? 144 : 72;
    frameSize = (factor * kbps * 1000) ~/ sampleRate;
  }
  final header = [
    0xFF,
    0xE0 | (versionBits << 3) | (layerBits << 1) | 1,
    bitrateIndex << 4,
    0x00,
  ];
  final bytes = Uint8List(frames * frameSize);
  for (var f = 0; f < frames; f++) {
    bytes.setRange(f * frameSize, f * frameSize + 4, header);
  }
  return bytes;
}

// ---------------------------------------------------------------------------
// Real container builders: Ogg (Opus), MP4/M4A and WebM.
// ---------------------------------------------------------------------------

/// Builds one Ogg page carrying a single packet [payload].
Uint8List _buildOggPage({
  required int headerType,
  required int granulePosition,
  required int serial,
  required int sequence,
  required List<int> payload,
}) {
  final segments = <int>[];
  var remaining = payload.length;
  while (remaining >= 255) {
    segments.add(255);
    remaining -= 255;
  }
  segments.add(remaining);

  final bb = BytesBuilder()
    ..add('OggS'.codeUnits)
    ..addByte(0) // version
    ..addByte(headerType)
    ..add(_packLe(granulePosition, 8))
    ..add(_packLe(serial, 4))
    ..add(_packLe(sequence, 4))
    ..add([0, 0, 0, 0]) // CRC (not validated by the chunker)
    ..addByte(segments.length)
    ..add(segments)
    ..add(payload);
  return Uint8List.fromList(bb.toBytes());
}

/// Builds a real Ogg Opus stream: `OpusHead` (BOS), `OpusTags`, then
/// [audioPages] audio pages of [samplesPerPage] samples each (granule
/// positions are in 48 kHz samples, as the Opus mapping requires).
Uint8List _buildOggOpus({
  required int audioPages,
  int samplesPerPage = 24000,
}) {
  const serial = 42;
  final pages = <Uint8List>[
    _buildOggPage(
      headerType: 0x02, // BOS
      granulePosition: 0,
      serial: serial,
      sequence: 0,
      payload: [...'OpusHead'.codeUnits, 1, 1, 0, 0, 0x80, 0xBB, 0, 0, 0, 0, 0],
    ),
    _buildOggPage(
      headerType: 0x00,
      granulePosition: 0,
      serial: serial,
      sequence: 1,
      payload: [...'OpusTags'.codeUnits, 0, 0, 0, 0, 0, 0, 0, 0],
    ),
  ];
  var granule = 0;
  for (var i = 0; i < audioPages; i++) {
    granule += samplesPerPage;
    pages.add(_buildOggPage(
      headerType: i == audioPages - 1 ? 0x04 : 0x00, // EOS on the last page
      granulePosition: granule,
      serial: serial,
      sequence: 2 + i,
      // First payload byte is the page index so tests can prove no audio
      // page is dropped or duplicated when chunking.
      payload: [i & 0xFF, ...List.filled(399, 0x11)],
    ));
  }
  return Uint8List.fromList([for (final page in pages) ...page]);
}

/// Lengths of the whole Ogg pages in [bytes], in order.
List<int> _oggPageLengths(Uint8List bytes) {
  final lengths = <int>[];
  var o = 0;
  while (o + 27 <= bytes.length &&
      String.fromCharCodes(bytes.sublist(o, o + 4)) == 'OggS') {
    final nseg = bytes[o + 26];
    var payload = 0;
    for (var i = 0; i < nseg; i++) {
      payload += bytes[o + 27 + i];
    }
    final length = 27 + nseg + payload;
    lengths.add(length);
    o += length;
  }
  return lengths;
}

/// Walks the Ogg page chain and returns the offset just past the last whole
/// page. Equality with `bytes.length` proves a buffer ends on a page boundary.
int _oggValidEnd(Uint8List bytes) {
  var o = 0;
  while (o + 27 <= bytes.length &&
      String.fromCharCodes(bytes.sublist(o, o + 4)) == 'OggS') {
    final nseg = bytes[o + 26];
    var payload = 0;
    for (var i = 0; i < nseg; i++) {
      payload += bytes[o + 27 + i];
    }
    o += 27 + nseg + payload;
  }
  return o;
}

/// A minimal but structurally real MP4/M4A file: an `ftyp` box declaring the
/// `M4A ` brand, followed by [padding] bytes.
Uint8List _buildMp4({int padding = 0}) {
  final bb = BytesBuilder()
    ..add([0x00, 0x00, 0x00, 0x18]) // ftyp box size
    ..add('ftyp'.codeUnits)
    ..add('M4A '.codeUnits) // major brand
    ..add([0x00, 0x00, 0x00, 0x00]) // minor version
    ..add('M4A isom'.codeUnits) // compatible brands
    ..add(Uint8List(padding));
  return Uint8List.fromList(bb.toBytes());
}

/// A WebM/Matroska header start: EBML magic + an empty element.
Uint8List _buildWebm({int padding = 0}) {
  final bb = BytesBuilder()
    ..add([0x1A, 0x45, 0xDF, 0xA3, 0x80])
    ..add(Uint8List(padding));
  return Uint8List.fromList(bb.toBytes());
}

void main() {
  group('AudioChunker detection', () {
    test('detects MP3 by leading frame sync', () {
      final chunker = AudioChunker();
      final result = chunker.chunk(_buildSyntheticMp3(5));
      expect(result.isSuccess, isTrue);
    });

    test('detects WAV by RIFF header', () {
      final chunker = AudioChunker();
      final result = chunker.chunk(_buildSyntheticWav(dataBytes: 1024));
      expect(result.isSuccess, isTrue);
    });

    test('fails loud on unsupported data', () {
      final chunker = AudioChunker();
      final result = chunker.chunk(Uint8List.fromList(List.filled(256, 0xAB)));
      expect(result.isSuccess, isFalse);
      expect(result.failure?.code, AudioChunkErrorCode.unsupportedFormat);
    });

    test('fails loud on empty input', () {
      final chunker = AudioChunker();
      final result = chunker.chunk(Uint8List(0));
      expect(result.isSuccess, isFalse);
      expect(result.failure?.code, AudioChunkErrorCode.emptyAudio);
    });
  });

  group('AudioChunker MP3 chunking', () {
    test('splits into frame-boundary chunks, preserving every frame', () {
      // 300 frames (~7.84s) at 2s target → 4 chunks.
      final bytes = _buildSyntheticMp3(300);
      final chunker = AudioChunker(targetSeconds: 2);
      final result = chunker.chunk(bytes);

      expect(result.isSuccess, isTrue);
      final chunks = result.chunks;
      expect(chunks.length, 4);

      var totalFrames = 0;
      var totalDuration = 0.0;
      for (final chunk in chunks) {
        // Every chunk starts on a frame boundary → valid MP3 sync.
        expect(chunk.bytes[0], 0xFF);
        expect(chunk.bytes[1] & 0xE0, 0xE0);
        expect(chunk.bytes.length % _kMp3FrameSize, 0);
        totalFrames += chunk.bytes.length ~/ _kMp3FrameSize;
        totalDuration += chunk.durationSeconds;
      }
      expect(totalFrames, 300);
      expect(totalDuration, closeTo(_mp3Duration(300), 0.01));
      expect(result.estimatedDurationSeconds, closeTo(_mp3Duration(300), 0.01));
    });

    test('each chunk is a valid MP3 (starts with sync, ends on frame boundary)',
        () {
      final bytes = _buildSyntheticMp3(200);
      final chunker = AudioChunker(targetSeconds: 2);
      final result = chunker.chunk(bytes);

      expect(result.chunks.length, greaterThan(1));
      for (final chunk in result.chunks) {
        expect(
          chunk.bytes[0] == 0xFF && (chunk.bytes[1] & 0xE0) == 0xE0,
          isTrue,
        );
        expect(chunk.bytes.last & 0xE0, isNot(0xE0));
      }
    });

    test('a single short file yields one chunk', () {
      final bytes = _buildSyntheticMp3(10);
      final chunker = AudioChunker(targetSeconds: 30);
      final result = chunker.chunk(bytes);

      expect(result.chunks, hasLength(1));
      expect(result.chunks.single.bytes.length, 10 * _kMp3FrameSize);
    });

    test('MPEG-2/2.5 Layer II frames use the 144 factor (#1782)', () {
      // MPEG-2 Layer II, 128 kbps, 22050 Hz: floor(144 * 128000 / 22050) = 835.
      // The old Layer III factor (72) produced 417-byte frames, so the
      // scanner advanced half a frame per step and truncated the last chunk.
      final mpeg2 = _buildMp3Stream(
        versionBits: 2,
        layerBits: 2,
        bitrateIndex: 12,
        kbps: 128,
        sampleRate: 22050,
        frames: 8,
      );
      expect(mpeg2.length, 8 * 835);
      final r2 = AudioChunker(targetSeconds: 30).chunk(mpeg2);
      expect(r2.isSuccess, isTrue, reason: r2.failure?.debugDescription ?? 'expected success');
      expect(r2.chunks.single.bytes.length, mpeg2.length);
      expect(r2.estimatedDurationSeconds, closeTo(8 * 1152 / 22050, 0.001));

      // MPEG-2.5 Layer II, 128 kbps, 11025 Hz: floor(144*128000/11025)=1671.
      final mpeg25 = _buildMp3Stream(
        versionBits: 0,
        layerBits: 2,
        bitrateIndex: 12,
        kbps: 128,
        sampleRate: 11025,
        frames: 8,
      );
      expect(mpeg25.length, 8 * 1671);
      final r25 = AudioChunker(targetSeconds: 30).chunk(mpeg25);
      expect(r25.isSuccess, isTrue, reason: r25.failure?.debugDescription ?? 'expected success');
      expect(r25.chunks.single.bytes.length, mpeg25.length);
      expect(r25.estimatedDurationSeconds, closeTo(8 * 1152 / 11025, 0.001));
    });

    test('chunks an MP3 whose ID3v2.4 tag has a footer (#2152)', () {
      // ID3v2.4 header (flag 0x10 = footer) + 20-byte body + 10-byte footer,
      // then 30 real frames. Ignoring the footer pointed the detector at the
      // footer's "3DI" magic and reported the MP3 as unsupported.
      const tagSize = 20;
      final header = Uint8List(10)
        ..[0] = 0x49 // I
        ..[1] = 0x44 // D
        ..[2] = 0x33 // 3
        ..[3] = 4
        ..[4] = 0
        ..[5] = 0x10;
      header[6] = (tagSize >> 21) & 0x7F;
      header[7] = (tagSize >> 14) & 0x7F;
      header[8] = (tagSize >> 7) & 0x7F;
      header[9] = tagSize & 0x7F;
      final footer = Uint8List(10)
        ..[0] = 0x33 // 3
        ..[1] = 0x44 // D
        ..[2] = 0x49 // I
        ..[3] = 4
        ..[5] = 0x10;
      final frames = _buildSyntheticMp3(30);
      final combined = Uint8List.fromList(
        header + Uint8List(tagSize) + footer + frames,
      );

      final result = AudioChunker(targetSeconds: 30).chunk(combined);

      expect(result.isSuccess, isTrue, reason: result.failure?.debugDescription ?? '');
      final totalFrames = result.chunks
          .fold(0, (s, c) => s + c.bytes.length ~/ _kMp3FrameSize);
      expect(totalFrames, 30);
      expect(result.estimatedDurationSeconds, closeTo(_mp3Duration(30), 0.01));
    });

    test('detects MP3 after a few leading junk bytes (#2152)', () {
      final frames = _buildSyntheticMp3(30);
      final combined = Uint8List.fromList([0x00, 0x13, 0x37, 0x42, ...frames]);

      final result = AudioChunker(targetSeconds: 30).chunk(combined);

      expect(result.isSuccess, isTrue, reason: result.failure?.debugDescription ?? '');
      final totalFrames = result.chunks
          .fold(0, (s, c) => s + c.bytes.length ~/ _kMp3FrameSize);
      expect(totalFrames, 30);
    });

    test('skips a leading ID3v2 tag before chunking frames', () {
      // 10-byte ID3v2 header + 42-byte tag body, then 30 real frames.
      final id3 = Uint8List(10)
        ..[0] = 0x49
        ..[1] = 0x44
        ..[2] = 0x33
        ..[3] = 3;
      const tagSize = 42;
      id3[6] = (tagSize >> 21) & 0x7F;
      id3[7] = (tagSize >> 14) & 0x7F;
      id3[8] = (tagSize >> 7) & 0x7F;
      id3[9] = tagSize & 0x7F;
      final header = id3;
      final body = Uint8List(tagSize);
      final frames = _buildSyntheticMp3(30);
      final combined = Uint8List.fromList(
        header + body + frames,
      );

      final chunker = AudioChunker(targetSeconds: 30);
      final result = chunker.chunk(combined);

      expect(result.isSuccess, isTrue);
      for (final chunk in result.chunks) {
        expect(chunk.bytes[0], 0xFF);
      }
      final totalFrames = result.chunks
          .fold(0, (s, c) => s + c.bytes.length ~/ _kMp3FrameSize);
      expect(totalFrames, 30);
    });
  });

  group('AudioChunker WAV chunking', () {
    test('splits into sample-boundary WAV chunks', () {
      // 3s of mono 16-bit 44100Hz PCM = 3 * 88200 bytes.
      const sampleRate = 44100;
      const channels = 1;
      const byteRate = 88200;
      const dataBytes = byteRate * 3;
      final bytes = _buildSyntheticWav(
        dataBytes: dataBytes,
        sampleRate: sampleRate,
        channels: channels,
      );

      final chunker = AudioChunker(targetSeconds: 1);
      final result = chunker.chunk(bytes);

      expect(result.isSuccess, isTrue);
      expect(result.chunks.length, 3);
      var totalData = 0;
      for (final chunk in result.chunks) {
        expect(chunk.bytes.sublist(0, 4), [0x52, 0x49, 0x46, 0x46]); // RIFF
        // RIFF size field must cover everything after the first 8 bytes.
        expect(_le(chunk.bytes, 4, 4), chunk.bytes.length - 8);
        expect(chunk.bytes.sublist(8, 12), [0x57, 0x41, 0x56, 0x45]); // WAVE
        final dataTagIdx = _indexOf(chunk.bytes, [0x64, 0x61, 0x74, 0x61]);
        expect(dataTagIdx, greaterThan(0));
        totalData += _le(chunk.bytes, dataTagIdx + 4, 4);
        expect(chunk.durationSeconds, closeTo(1.0, 0.01));
      }
      expect(totalData, dataBytes);
      expect(result.estimatedDurationSeconds, closeTo(3.0, 0.01));
    });

    test('produces one WAV chunk for short input', () {
      final bytes = _buildSyntheticWav(dataBytes: 1024);
      final chunker = AudioChunker(targetSeconds: 30);
      final result = chunker.chunk(bytes);

      expect(result.chunks, hasLength(1));
      expect(result.chunks.single.bytes.sublist(0, 4), [0x52, 0x49, 0x46, 0x46]);
      expect(
        _le(result.chunks.single.bytes, 4, 4),
        result.chunks.single.bytes.length - 8,
      );
    });

    test('emitted WAV RIFF size equals chunk length minus 8', () {
      final bytes = _buildSyntheticWav(dataBytes: 88200 * 3);
      final result = AudioChunker(targetSeconds: 1).chunk(bytes);

      expect(result.isSuccess, isTrue);
      expect(result.chunks.length, 3);
      for (final chunk in result.chunks) {
        expect(_le(chunk.bytes, 4, 4), chunk.bytes.length - 8);
      }
    });

    test('WAV with byteRate=1 and blockAlign=65535 errors instead of hanging',
        () {
      // chunkSize = 30 * 1 = 30; 30 % 65535 == 30, so alignedChunk would be 0.
      final bytes = _buildSyntheticWav(
        dataBytes: 1024,
        byteRateOverride: 1,
        blockAlignOverride: 65535,
      );
      final result = AudioChunker(targetSeconds: 30).chunk(bytes);

      expect(result.isSuccess, isFalse);
      expect(result.chunks, isEmpty);
      expect(result.failure?.code, AudioChunkErrorCode.wavChunkSizeAlignsToZero);
    });

    test('truncated WAV data chunk returns an error instead of throwing', () {
      // 48-byte file whose header declares 16 data bytes but holds only 4
      // (the reproduced RangeError from #1299).
      final bytes = _buildSyntheticWav(dataBytes: 4);
      final dataTag = _indexOf(bytes, 'data'.codeUnits);
      expect(dataTag, greaterThan(0));
      bytes.setRange(dataTag + 4, dataTag + 8, _packLe(16, 4));

      final result = AudioChunker(targetSeconds: 30).chunk(bytes);

      expect(result.isSuccess, isFalse);
      expect(result.chunks, isEmpty);
      expect(result.failure?.code, AudioChunkErrorCode.wavTruncatedDataChunk);
      expect(result.failure?.params['declaredBytes'], 16);
      expect(result.failure?.params['availableBytes'], 4);
    });

    test('streaming WAV data size 0xFFFFFFFF errors instead of throwing', () {
      // Streaming writers leave a placeholder size in the data chunk.
      final bytes = _buildSyntheticWav(dataBytes: 4);
      final dataTag = _indexOf(bytes, 'data'.codeUnits);
      bytes.setRange(dataTag + 4, dataTag + 8, _packLe(0xFFFFFFFF, 4));

      final result = AudioChunker(targetSeconds: 30).chunk(bytes);

      expect(result.isSuccess, isFalse);
      expect(result.chunks, isEmpty);
      expect(result.failure?.code, AudioChunkErrorCode.wavTruncatedDataChunk);
    });

    test('WAV fmt chunk shorter than 16 bytes errors instead of throwing', () {
      // A genuinely short fmt chunk (12 payload bytes) followed by data.
      final bb = BytesBuilder()
        ..add(Uint8List.fromList('RIFF'.codeUnits))
        ..add(_packLe(0, 4))
        ..add(Uint8List.fromList('WAVE'.codeUnits))
        ..add(Uint8List.fromList('fmt '.codeUnits))
        ..add(_packLe(12, 4))
        ..add(Uint8List(12))
        ..add(Uint8List.fromList('data'.codeUnits))
        ..add(_packLe(4, 4))
        ..add(Uint8List(4));
      final bytes = Uint8List.fromList(bb.toBytes());

      final result = AudioChunker(targetSeconds: 30).chunk(bytes);

      expect(result.isSuccess, isFalse);
      expect(result.failure?.code, AudioChunkErrorCode.wavTruncatedFmtChunk);
    });
  });

  group('AudioChunker ISO bitrate tables (#815)', () {
    test('320 kbps MPEG-1 Layer III stream is detected and chunked', () {
      // Regression: index 14 (320 kbps) used to fall off the truncated
      // Layer III table, so every frame was rejected as unsupported.
      // Frame size = floor(144 * 320000 / 44100) = 1044 bytes.
      final bytes = _buildMp3Stream(
        versionBits: 3,
        layerBits: 1,
        bitrateIndex: 14,
        kbps: 320,
        sampleRate: 44100,
        frames: 12,
      );
      expect(bytes.length, 12 * 1044);

      final result = AudioChunker(targetSeconds: 30).chunk(bytes);
      expect(result.isSuccess, isTrue,
          reason: result.failure?.debugDescription ?? 'expected success');
      expect(result.chunks.single.bytes.length, bytes.length);
      expect(result.estimatedDurationSeconds,
          closeTo(12 * 1152 / 44100, 0.001));
    });

    test('192 kbps MPEG-1 Layer III frames are 626 bytes at 44.1 kHz', () {
      // Regression: index 11 (192 kbps) used to read as 224 kbps, giving a
      // 731-byte frame size — the scanner skipped frames and reported
      // roughly half the real duration. Correct size: 626 bytes.
      final bytes = _buildMp3Stream(
        versionBits: 3,
        layerBits: 1,
        bitrateIndex: 11,
        kbps: 192,
        sampleRate: 44100,
        frames: 12,
      );
      expect(bytes.length, 12 * 626);

      final result = AudioChunker(targetSeconds: 30).chunk(bytes);
      expect(result.isSuccess, isTrue,
          reason: result.failure?.debugDescription ?? 'expected success');
      expect(result.chunks.single.bytes.length, bytes.length);
      expect(result.estimatedDurationSeconds,
          closeTo(12 * 1152 / 44100, 0.001));
    });

    test('reserved MPEG version bits (01) are rejected', () {
      // Version bits 01 are reserved in ISO 11172-3/13818-3; MPEG-2 is 10.
      final bytes = _buildMp3Stream(
        versionBits: 1,
        layerBits: 1,
        bitrateIndex: 9,
        kbps: 128,
        sampleRate: 22050,
        frames: 12,
      );
      final result = AudioChunker(targetSeconds: 30).chunk(bytes);
      expect(result.isSuccess, isFalse);
    });

    // Every non-zero bitrate index (1..14) for MPEG-1/2/2.5 x Layer I/II/III.
    // A wrong table entry desyncs the frame scanner: either no frames are
    // found (success fails) or frames are skipped (duration/length mismatch).
    final cases =
        <({String label, int versionBits, int layerBits, List<int> table, int sampleRate, int samples})>[
      (
        label: 'MPEG-1 Layer I',
        versionBits: 3,
        layerBits: 3,
        table: _kMpeg1L1,
        sampleRate: 44100,
        samples: 384,
      ),
      (
        label: 'MPEG-1 Layer II',
        versionBits: 3,
        layerBits: 2,
        table: _kMpeg1L2,
        sampleRate: 44100,
        samples: 1152,
      ),
      (
        label: 'MPEG-1 Layer III',
        versionBits: 3,
        layerBits: 1,
        table: _kMpeg1L3,
        sampleRate: 44100,
        samples: 1152,
      ),
      (
        label: 'MPEG-2 Layer I',
        versionBits: 2,
        layerBits: 3,
        table: _kMpeg2L1,
        sampleRate: 22050,
        samples: 384,
      ),
      (
        label: 'MPEG-2 Layer II',
        versionBits: 2,
        layerBits: 2,
        table: _kMpeg2L2,
        sampleRate: 22050,
        samples: 1152,
      ),
      (
        label: 'MPEG-2 Layer III',
        versionBits: 2,
        layerBits: 1,
        table: _kMpeg2L3,
        sampleRate: 22050,
        samples: 576,
      ),
      (
        label: 'MPEG-2.5 Layer I',
        versionBits: 0,
        layerBits: 3,
        table: _kMpeg2L1,
        sampleRate: 11025,
        samples: 384,
      ),
      (
        label: 'MPEG-2.5 Layer II',
        versionBits: 0,
        layerBits: 2,
        table: _kMpeg2L2,
        sampleRate: 11025,
        samples: 1152,
      ),
      (
        label: 'MPEG-2.5 Layer III',
        versionBits: 0,
        layerBits: 1,
        table: _kMpeg2L3,
        sampleRate: 11025,
        samples: 576,
      ),
    ];
    for (final c in cases) {
      for (var idx = 1; idx <= 14; idx++) {
        final kbps = c.table[idx - 1];
        test('${c.label} bitrate index $idx ($kbps kbps) chunks at ISO '
            'frame size', () {
          const frames = 8;
          final bytes = _buildMp3Stream(
            versionBits: c.versionBits,
            layerBits: c.layerBits,
            bitrateIndex: idx,
            kbps: kbps,
            sampleRate: c.sampleRate,
            frames: frames,
          );

          final result = AudioChunker(targetSeconds: 30).chunk(bytes);
          expect(result.isSuccess, isTrue,
              reason: result.failure?.debugDescription ?? 'expected success');
          expect(result.chunks, hasLength(1));
          expect(result.chunks.single.bytes.length, bytes.length);
          expect(
            result.estimatedDurationSeconds,
            closeTo(frames * c.samples / c.sampleRate, 0.001),
          );
        });
      }
    }
  });

  group('AudioChunker fail-loud paths', () {
    test('random bytes with no audio header fails loud with estimate', () {
      final chunker = AudioChunker();
      final result = chunker.chunk(Uint8List.fromList(List.filled(256, 0x5A)));
      expect(result.isSuccess, isFalse);
      expect(result.failure?.code, AudioChunkErrorCode.unsupportedFormat);
      expect(result.estimatedDurationSeconds, greaterThan(0));
    });
  });

  group('AudioChunker Ogg chunking', () {
    test('splits a real Ogg Opus stream at page boundaries', () {
      // 4s of 48 kHz Opus audio in 0.5s pages.
      final bytes = _buildOggOpus(audioPages: 8);
      final result = AudioChunker(targetSeconds: 1).chunk(bytes);

      expect(result.isSuccess, isTrue, reason: result.failure?.debugDescription ?? '');
      expect(result.chunks.length, 4);

      var totalDuration = 0.0;
      for (final chunk in result.chunks) {
        // Each chunk must be decodable alone: it starts with the OpusHead
        // header page repeated from the start of the stream ...
        expect(
          String.fromCharCodes(chunk.bytes.sublist(28, 36)),
          'OpusHead',
        );
        // ... and ends exactly on a page boundary, never mid-page.
        expect(_oggValidEnd(chunk.bytes), chunk.bytes.length);
        expect(chunk.durationSeconds, greaterThan(0));
        totalDuration += chunk.durationSeconds;
      }
      expect(totalDuration, closeTo(4.0, 0.01));
      expect(result.estimatedDurationSeconds, closeTo(4.0, 0.01));
    });

    test('keeps every audio page exactly once across chunks', () {
      final bytes = _buildOggOpus(audioPages: 6);
      final result = AudioChunker(targetSeconds: 1).chunk(bytes);

      expect(result.isSuccess, isTrue, reason: result.failure?.debugDescription ?? '');
      final audioPageMarkers = <int>[];
      for (final chunk in result.chunks) {
        final pageLengths = _oggPageLengths(chunk.bytes);
        // The first two pages are the repeated codec header pages.
        var offset = pageLengths[0] + pageLengths[1];
        for (var i = 2; i < pageLengths.length; i++) {
          final nseg = chunk.bytes[offset + 26];
          audioPageMarkers.add(chunk.bytes[offset + 27 + nseg]);
          offset += pageLengths[i];
        }
      }
      // Every source audio page appears exactly once, in order.
      expect(audioPageMarkers, [0, 1, 2, 3, 4, 5]);
    });

    test('header-only Ogg fails with a specific no-audio error', () {
      final full = _buildOggOpus(audioPages: 0);
      final result = AudioChunker().chunk(full);
      expect(result.isSuccess, isFalse);
      expect(result.failure?.code, AudioChunkErrorCode.oggNoAudioPages);
    });

    test('truncated Ogg fails with a parse error, not a generic format error',
        () {
      final full = _buildOggOpus(audioPages: 4);
      final truncated = Uint8List.fromList(full.sublist(0, full.length ~/ 2));
      final result = AudioChunker().chunk(truncated);
      expect(result.isSuccess, isFalse);
      expect(result.failure?.code, AudioChunkErrorCode.oggInvalidPageStructure);
    });
  });

  group('AudioChunker unsplittable containers', () {
    test('detects MP4/M4A and names it in the error', () {
      final bytes = _buildMp4(padding: 512);
      expect(
        AudioChunker.detectContainer(bytes),
        AudioContainer.mp4,
      );
      final result = AudioChunker().chunk(bytes);
      expect(result.isSuccess, isFalse);
      expect(result.failure?.code, AudioChunkErrorCode.unsupportedFormat);
      expect(result.failure?.params['container'], 'mp4');
    });

    test('detects WebM and names it in the error', () {
      final bytes = _buildWebm(padding: 512);
      expect(
        AudioChunker.detectContainer(bytes),
        AudioContainer.webm,
      );
      final result = AudioChunker().chunk(bytes);
      expect(result.isSuccess, isFalse);
      expect(result.failure?.code, AudioChunkErrorCode.unsupportedFormat);
      expect(result.failure?.params['container'], 'webm');
    });

    test('detects Ogg', () {
      expect(
        AudioChunker.detectContainer(_buildOggOpus(audioPages: 1)),
        AudioContainer.ogg,
      );
    });
  });
  group('AudioChunker streaming forEachChunk (#1388)', () {
    Stream<List<int>> sliceStream(
      Uint8List bytes,
      int sliceSize,
      void Function(int emittedSoFar) onSlice,
    ) async* {
      var offset = 0;
      while (offset < bytes.length) {
        final start = offset;
        final end = offset + sliceSize < bytes.length
            ? offset + sliceSize
            : bytes.length;
        offset = end;
        onSlice(offset);
        yield bytes.sublist(start, end);
      }
    }

    test(
      'consumes input lazily: first chunk emitted before input is drained',
      () async {
        final bytes = _buildSyntheticMp3(3444); // ~90s -> 3 chunks at 30s
        const sliceSize = 16 * 1024;
        var sourceEmitted = 0;
        int? emittedAtFirstChunk;
        var firstChunkBytes = 0;
        final chunks = <AudioChunk>[];

        final summary = await AudioChunker(targetSeconds: 30).forEachChunk(
          sliceStream(bytes, sliceSize, (n) => sourceEmitted = n),
          (chunk) async {
            emittedAtFirstChunk ??= sourceEmitted;
            if (chunks.isEmpty) firstChunkBytes = chunk.bytes.length;
            chunks.add(chunk);
          },
        );

        expect(summary.isSuccess, isTrue, reason: summary.failure?.debugDescription ?? '');
        expect(summary.chunkCount, 3);
        expect(chunks, hasLength(3));
        // Laziness: when the first chunk was handed over, only about one
        // chunk (+ one input window) of the source had been pulled — the
        // whole recording was not consumed (and so not held) up front.
        expect(emittedAtFirstChunk, isNotNull);
        expect(emittedAtFirstChunk, lessThan(bytes.length));
        expect(
          emittedAtFirstChunk!,
          lessThanOrEqualTo(firstChunkBytes + 64 * 1024),
        );
        expect(sourceEmitted, bytes.length);
        // Every frame survives streaming, in order.
        final joined = BytesBuilder();
        for (final c in chunks) {
          joined.add(c.bytes);
        }
        expect(joined.toBytes(), bytes);
      },
    );

    test(
      'streaming MP3 matches sync chunking on chunk count and durations',
      () async {
        final bytes = _buildSyntheticMp3(1200); // ~31s -> 2 chunks at 30s
        final streamed = <AudioChunk>[];
        final summary = await AudioChunker(targetSeconds: 30).forEachChunk(
          Stream.value(bytes),
          (chunk) async => streamed.add(chunk),
        );
        final sync = AudioChunker(targetSeconds: 30).chunk(bytes);

        expect(summary.isSuccess, isTrue, reason: summary.failure?.debugDescription ?? '');
        expect(streamed, hasLength(sync.chunks.length));
        for (var i = 0; i < streamed.length; i++) {
          expect(streamed[i].bytes, sync.chunks[i].bytes);
          expect(
            streamed[i].durationSeconds,
            closeTo(sync.chunks[i].durationSeconds, 0.001),
          );
        }
        expect(
          summary.totalDurationSeconds,
          closeTo(sync.estimatedDurationSeconds!, 0.001),
        );
      },
    );

    test(
      'streaming WAV splits at sample boundaries with RIFF headers',
      () async {
        // 44.1kHz mono 16-bit: byteRate 88200; 1s chunks -> 88200 data bytes.
        final bytes = _buildSyntheticWav(dataBytes: 200000);
        final streamed = <AudioChunk>[];
        final summary = await AudioChunker(targetSeconds: 1).forEachChunk(
          Stream.value(bytes),
          (chunk) async => streamed.add(chunk),
        );

        expect(summary.isSuccess, isTrue, reason: summary.failure?.debugDescription ?? '');
        expect(summary.chunkCount, 3);
        expect(streamed, hasLength(3));
        for (final chunk in streamed) {
          expect(chunk.bytes.sublist(0, 4), [0x52, 0x49, 0x46, 0x46]); // RIFF
          expect(AudioChunker().chunk(chunk.bytes).isSuccess, isTrue);
        }
        expect(streamed[0].durationSeconds, closeTo(1.0, 0.001));
        expect(streamed[2].durationSeconds, closeTo(23600 / 88200, 0.001));
      },
    );

    test(
      'streaming unsupported input errors without emitting chunks',
      () async {
        var calls = 0;
        final summary = await AudioChunker().forEachChunk(
          Stream.value(Uint8List.fromList(List.filled(256, 0xAB))),
          (chunk) async => calls++,
        );

        expect(summary.isSuccess, isFalse);
        expect(summary.failure?.code, AudioChunkErrorCode.unsupportedFormat);
        expect(calls, 0);
      },
    );

    test('streaming empty input errors without emitting chunks', () async {
      var calls = 0;
      final summary = await AudioChunker().forEachChunk(
        Stream<List<int>>.empty(),
        (chunk) async => calls++,
      );

      expect(summary.isSuccess, isFalse);
      expect(summary.failure?.code, AudioChunkErrorCode.emptyAudio);
      expect(calls, 0);
    });

    test('streaming parses an ID3v2 tag split across tiny input slices',
        () async {
      // 10-byte ID3v2 header (synchsafe body size 20) + 20-byte body, then
      // real frames. 9-byte slices force the "not enough bytes yet" refills
      // for both the <10-byte header and the post-header frame probe.
      final tag = Uint8List(30);
      tag.setRange(0, 3, 'ID3'.codeUnits);
      tag[3] = 4; // version 2.4
      tag[9] = 20; // synchsafe body size
      final frames = _buildSyntheticMp3(60);
      final bytes = Uint8List.fromList([...tag, ...frames]);

      final chunks = <AudioChunk>[];
      final summary = await AudioChunker(targetSeconds: 30).forEachChunk(
        sliceStream(bytes, 9, (_) {}),
        (chunk) async => chunks.add(chunk),
      );

      expect(summary.isSuccess, isTrue, reason: summary.failure?.debugDescription ?? '');
      final joined = BytesBuilder();
      for (final c in chunks) {
        joined.add(c.bytes);
      }
      expect(joined.toBytes(), frames);
    });

    test('streaming skips junk bytes between MP3 frames', () async {
      final before = _buildSyntheticMp3(5);
      final after = _buildSyntheticMp3(5);
      final bytes = Uint8List.fromList([...before, 0, 0, 0, 0, ...after]);

      final chunks = <AudioChunk>[];
      final summary = await AudioChunker().forEachChunk(
        Stream.value(bytes),
        (chunk) async => chunks.add(chunk),
      );

      expect(summary.isSuccess, isTrue, reason: summary.failure?.debugDescription ?? '');
      final joined = BytesBuilder();
      for (final c in chunks) {
        joined.add(c.bytes);
      }
      // Junk is dropped; every real frame survives in order.
      expect(joined.toBytes(), Uint8List.fromList([...before, ...after]));
    });

    test('streaming a truncated sole MP3 frame fails loud with estimate',
        () async {
      // A valid frame header with a body shorter than the declared 417-byte
      // frame: detection says MP3, but no whole frame is ever assembled.
      final bytes =
          Uint8List.fromList([0xFF, 0xFB, 0x90, 0x00, 1, 2, 3, 4, 5, 6]);
      var calls = 0;
      final summary = await AudioChunker().forEachChunk(
        Stream.value(bytes),
        (chunk) async => calls++,
      );

      expect(calls, 0);
      expect(summary.isSuccess, isFalse);
      expect(summary.failure?.code, AudioChunkErrorCode.noValidMp3Frames);
      expect(summary.estimatedDurationSeconds, greaterThan(0));
    });

    test('streaming WAV without fmt/data chunk fails loud', () async {
      // Bare RIFF/WAVE header: the header scan runs out of input first.
      final bytes = Uint8List.fromList([
        0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x41, 0x56, 0x45,
      ]);
      var calls = 0;
      final summary = await AudioChunker().forEachChunk(
        Stream.value(bytes),
        (chunk) async => calls++,
      );

      expect(calls, 0);
      expect(summary.isSuccess, isFalse);
      expect(summary.failure?.code, AudioChunkErrorCode.wavMissingChunks);
      expect(summary.estimatedDurationSeconds, greaterThan(0));
    });

    test('streaming WAV with an empty data chunk fails loud', () async {
      var calls = 0;
      final summary = await AudioChunker().forEachChunk(
        Stream.value(_buildSyntheticWav(dataBytes: 0)),
        (chunk) async => calls++,
      );

      expect(calls, 0);
      expect(summary.isSuccess, isFalse);
      expect(summary.failure?.code, AudioChunkErrorCode.wavEmptyDataChunk);
    });

    test('streaming WAV with zero byte rate fails loud', () async {
      var calls = 0;
      final summary = await AudioChunker().forEachChunk(
        Stream.value(_buildSyntheticWav(dataBytes: 100, byteRateOverride: 0)),
        (chunk) async => calls++,
      );

      expect(calls, 0);
      expect(summary.isSuccess, isFalse);
      expect(
        summary.failure?.code,
        AudioChunkErrorCode.wavInvalidByteRateOrBlockAlign,
      );
      expect(summary.estimatedDurationSeconds, greaterThan(0));
    });

    test('streaming WAV whose chunk size aligns to zero fails loud', () async {
      // byteRate 1 * 30s target = 30-byte chunk, aligned down to 0 by a
      // 65535-byte block.
      var calls = 0;
      final summary = await AudioChunker().forEachChunk(
        Stream.value(_buildSyntheticWav(
          dataBytes: 100,
          byteRateOverride: 1,
          blockAlignOverride: 65535,
        )),
        (chunk) async => calls++,
      );

      expect(calls, 0);
      expect(summary.isSuccess, isFalse);
      expect(summary.failure?.code, AudioChunkErrorCode.wavChunkSizeAlignsToZero);
      expect(summary.estimatedDurationSeconds, greaterThan(0));
    });

    test('streaming WAV truncated mid-data flushes the partial chunk',
        () async {
      // Header declares 1000 data bytes but only 100 are delivered: the data
      // loop runs dry, then the partial chunk is emitted instead of lost.
      final full = _buildSyntheticWav(dataBytes: 1000);
      final truncated = full.sublist(0, 44 + 100);

      final chunks = <AudioChunk>[];
      final summary = await AudioChunker().forEachChunk(
        Stream.value(truncated),
        (chunk) async => chunks.add(chunk),
      );

      expect(summary.isSuccess, isTrue, reason: summary.failure?.debugDescription ?? '');
      expect(chunks, hasLength(1));
      expect(chunks.single.bytes.length, greaterThan(44));
      expect(chunks.single.durationSeconds, closeTo(100 / 88200, 0.001));
    });

    test('streaming WAV with declared data but no payload fails loud',
        () async {
      // data header declares 1000 bytes but the stream ends right after it.
      final full = _buildSyntheticWav(dataBytes: 1000);
      final headerOnly = full.sublist(0, 44);

      var calls = 0;
      final summary = await AudioChunker().forEachChunk(
        Stream.value(headerOnly),
        (chunk) async => calls++,
      );

      expect(calls, 0);
      expect(summary.isSuccess, isFalse);
      expect(summary.failure?.code, AudioChunkErrorCode.wavNoProgress);
      expect(summary.estimatedDurationSeconds, greaterThan(0));
    });
  });

  group('AudioChunkFailure identity', () {
    test('equals another failure with the same code and params', () {
      const failure = AudioChunkFailure(
        AudioChunkErrorCode.wavTruncatedDataChunk,
        params: {'declaredBytes': 16, 'availableBytes': 4},
      );
      const same = AudioChunkFailure(
        AudioChunkErrorCode.wavTruncatedDataChunk,
        params: {'declaredBytes': 16, 'availableBytes': 4},
      );

      expect(failure, same);
      expect(failure.hashCode, same.hashCode);
      expect(failure.debugDescription, contains('wavTruncatedDataChunk'));
      expect(failure.toString(), contains('AudioChunkFailure'));
      expect(
        const AudioChunkFailure(AudioChunkErrorCode.wavNoProgress)
            .debugDescription,
        'wavNoProgress',
      );
    });

    test('differs when the code or a param differs', () {
      const failure = AudioChunkFailure(
        AudioChunkErrorCode.wavTruncatedDataChunk,
        params: {'declaredBytes': 16, 'availableBytes': 4},
      );

      expect(
        failure,
        isNot(const AudioChunkFailure(AudioChunkErrorCode.wavNoProgress)),
      );
      expect(
        failure,
        isNot(const AudioChunkFailure(
          AudioChunkErrorCode.wavTruncatedDataChunk,
          params: {'declaredBytes': 16, 'availableBytes': 8},
        )),
      );
      expect(
        failure,
        isNot(const AudioChunkFailure(
          AudioChunkErrorCode.wavTruncatedDataChunk,
          params: {'declaredBytes': 16},
        )),
      );
    });
  });

  group('AudioChunker.estimateDuration (#2153)', () {
    test('uses the WAV byte rate instead of the MP3 heuristic', () {
      // 3s of mono 16-bit 44.1 kHz PCM: the MP3 heuristic would report ~16s.
      final wav = _buildSyntheticWav(dataBytes: 88200 * 3);
      final est = AudioChunker.estimateDuration(wav, wav.length);
      expect(est, closeTo(3.0, 3.0 * 0.2));
    });

    test('estimates from a partial header probe', () {
      final wav = _buildSyntheticWav(dataBytes: 88200 * 3);
      final header = Uint8List.sublistView(wav, 0, 64);
      final est = AudioChunker.estimateDuration(header, wav.length);
      expect(est, closeTo(3.0, 3.0 * 0.2));
    });

    test('keeps the 128 kbps heuristic for MP3', () {
      final mp3 = _buildSyntheticMp3(300);
      final est = AudioChunker.estimateDuration(mp3, mp3.length);
      expect(est, closeTo(_mp3Duration(300), 0.1));
    });

    test('falls back to the 128 kbps heuristic for unknown data', () {
      expect(
        AudioChunker.estimateDuration(Uint8List(0), 16000),
        closeTo(1.0, 0.001),
      );
    });
  });
}
