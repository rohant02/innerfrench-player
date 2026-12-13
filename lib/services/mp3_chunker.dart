import 'dart:io';
import 'dart:typed_data';

/// Default safe per-chunk byte ceiling (~5 MB ≈ 5 minutes at 128 kbps).
/// Keeping chunks around 5 minutes strips stale ID3/TLEN headers (e.g. from
/// dynamically stitched podcast ads) and re-anchors Whisper timestamps on exact
/// MPEG frame boundaries every few minutes to prevent long-audio drift.
const int kDefaultMaxWhisperChunkBytes = 5 * 1024 * 1024;

class Mp3ChunkException implements Exception {
  final String message;
  const Mp3ChunkException(this.message);

  @override
  String toString() => message;
}

class Mp3Chunk {
  final int index;
  final int totalChunks;
  final String filePath;
  final int byteSize;
  final int startOffsetMs;
  final int durationMs;
  final bool isTempFile;

  const Mp3Chunk({
    required this.index,
    required this.totalChunks,
    required this.filePath,
    required this.byteSize,
    required this.startOffsetMs,
    required this.durationMs,
    required this.isTempFile,
  });

  String get sizeMbLabel => '${(byteSize / (1024 * 1024)).toStringAsFixed(1)} MB';
}

class Mp3ChunkPlan {
  final List<Mp3Chunk> chunks;
  final int originalFileBytes;
  final Directory? tempDir;

  const Mp3ChunkPlan({
    required this.chunks,
    required this.originalFileBytes,
    this.tempDir,
  });

  bool get wasSplit => chunks.length > 1;

  Future<void> cleanup() async {
    if (tempDir != null && await tempDir!.exists()) {
      try {
        await tempDir!.delete(recursive: true);
      } catch (_) {}
    }
  }
}

class MpegFrameHeader {
  final int frameSize;
  final double durationMs;

  const MpegFrameHeader({
    required this.frameSize,
    required this.durationMs,
  });
}

/// Pure-Dart MP3 frame-boundary splitter.
///
/// Splits any MP3 file larger than [maxChunkBytes] on exact MPEG audio frame
/// boundaries while summing exact per-frame durations in milliseconds so
/// Whisper timestamps from chunk 2..N can be merged with zero drift.
class Mp3Chunker {
  // Bitrate tables in kbps
  static const _v1L1 = [0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448, 0];
  static const _v1L2 = [0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, 0];
  static const _v1L3 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0];
  static const _v2L1 = [0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256, 0];
  static const _v2L23 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0];

  static const _sampleRatesMpeg1 = [44100, 48000, 32000];
  static const _sampleRatesMpeg2 = [22050, 24000, 16000];
  static const _sampleRatesMpeg25 = [11025, 12000, 8000];

  /// Inspects [sourceFilePath] and either returns a single-chunk pass-through
  /// plan (if `<= maxChunkBytes`) or splits it on exact MPEG frame boundaries
  /// into temporary `.mp3` files inside [tempRootDir].
  static Future<Mp3ChunkPlan> prepareChunks({
    required String sourceFilePath,
    required String episodeId,
    required Directory tempRootDir,
    int maxChunkBytes = kDefaultMaxWhisperChunkBytes,
  }) async {
    final file = File(sourceFilePath);
    if (!await file.exists()) {
      throw const Mp3ChunkException('Local audio file does not exist.');
    }

    final fileBytes = await file.length();
    if (fileBytes <= 0) {
      throw const Mp3ChunkException('Local audio file is empty (0 bytes).');
    }

    if (fileBytes <= maxChunkBytes) {
      return Mp3ChunkPlan(
        originalFileBytes: fileBytes,
        chunks: [
          Mp3Chunk(
            index: 0,
            totalChunks: 1,
            filePath: sourceFilePath,
            byteSize: fileBytes,
            startOffsetMs: 0,
            durationMs: 0,
            isTempFile: false,
          ),
        ],
      );
    }

    final bytes = await file.readAsBytes();
    final slices = computeFrameAlignedSlices(bytes, maxChunkBytes: maxChunkBytes);
    if (slices.isEmpty) {
      throw Mp3ChunkException(
        'Audio file is ${(fileBytes / (1024 * 1024)).toStringAsFixed(1)} MB '
        '(above the 25 MB Whisper API limit) and could not be parsed as standard '
        'MP3 MPEG frames for automatic splitting.',
      );
    }

    final chunkDir = Directory(
      '${tempRootDir.path}${Platform.pathSeparator}whisper_chunks${Platform.pathSeparator}${episodeId}_${DateTime.now().millisecondsSinceEpoch}',
    );
    await chunkDir.create(recursive: true);

    final chunks = <Mp3Chunk>[];
    for (var i = 0; i < slices.length; i++) {
      final slice = slices[i];
      final outPath =
          '${chunkDir.path}${Platform.pathSeparator}${episodeId}_part${i + 1}.mp3';
      final view = Uint8List.sublistView(bytes, slice.startByte, slice.endByte);
      await File(outPath).writeAsBytes(view, flush: true);
      chunks.add(
        Mp3Chunk(
          index: i,
          totalChunks: slices.length,
          filePath: outPath,
          byteSize: slice.endByte - slice.startByte,
          startOffsetMs: slice.startOffsetMs,
          durationMs: slice.durationMs,
          isTempFile: true,
        ),
      );
    }

    return Mp3ChunkPlan(
      originalFileBytes: fileBytes,
      chunks: chunks,
      tempDir: chunkDir,
    );
  }

  /// Pure function computing exact MPEG frame-aligned byte slices and
  /// millisecond offsets for [bytes]. Exposed for direct unit testing.
  static List<Mp3ByteSlice> computeFrameAlignedSlices(
    Uint8List bytes, {
    int maxChunkBytes = kDefaultMaxWhisperChunkBytes,
  }) {
    if (bytes.length < 4 || maxChunkBytes < 4096) return const [];

    var offset = skipId3v2Header(bytes);
    final endLimit = _trimTrailingId3v1(bytes);

    // Find first confirmed valid MPEG frame (verified against following frame).
    offset = _findFirstValidFrame(bytes, offset, endLimit);
    if (offset < 0) return const [];

    // Skip an initial Xing / Info / VBRI VBR metadata frame when splitting so
    // chunk 0 does not carry a misleading full-file duration tag.
    final firstHeader = parseFrameHeader(bytes, offset);
    if (firstHeader != null &&
        _isVbrMetadataFrame(bytes, offset, firstHeader.frameSize)) {
      offset += firstHeader.frameSize;
    }

    final slices = <Mp3ByteSlice>[];
    var chunkStartByte = offset;
    var chunkStartMs = 0.0;
    var chunkDurationMs = 0.0;
    var totalElapsedMs = 0.0;
    var cursor = offset;

    while (cursor + 4 <= endLimit) {
      final header = parseFrameHeader(bytes, cursor);
      if (header == null) {
        // Resync if there is small padding/garbage between frames
        final next = _findFirstValidFrame(bytes, cursor + 1, endLimit);
        if (next < 0) break;
        // Close current chunk before skipped gap if non-empty
        cursor = next;
        continue;
      }

      if (cursor + header.frameSize > endLimit) {
        break;
      }

      final projectedBytes = (cursor + header.frameSize) - chunkStartByte;
      if (projectedBytes > maxChunkBytes && cursor > chunkStartByte) {
        slices.add(
          Mp3ByteSlice(
            startByte: chunkStartByte,
            endByte: cursor,
            startOffsetMs: chunkStartMs.round(),
            durationMs: chunkDurationMs.round(),
          ),
        );
        chunkStartByte = cursor;
        chunkStartMs = totalElapsedMs;
        chunkDurationMs = 0.0;
      }

      cursor += header.frameSize;
      chunkDurationMs += header.durationMs;
      totalElapsedMs += header.durationMs;
    }

    if (cursor > chunkStartByte) {
      slices.add(
        Mp3ByteSlice(
          startByte: chunkStartByte,
          endByte: cursor,
          startOffsetMs: chunkStartMs.round(),
          durationMs: chunkDurationMs.round(),
        ),
      );
    }

    return slices;
  }

  /// Skips an ID3v2 header at byte 0 if present and returns the byte offset
  /// immediately following the tag.
  static int skipId3v2Header(Uint8List bytes) {
    if (bytes.length < 10) return 0;
    if (bytes[0] != 0x49 || bytes[1] != 0x44 || bytes[2] != 0x33) {
      return 0; // Not "ID3"
    }
    if (bytes[3] == 0xFF || bytes[4] == 0xFF) return 0;
    final flags = bytes[5];
    final b6 = bytes[6];
    final b7 = bytes[7];
    final b8 = bytes[8];
    final b9 = bytes[9];
    if ((b6 | b7 | b8 | b9) & 0x80 != 0) return 0; // Not syncsafe

    final tagSize = (b6 << 21) | (b7 << 14) | (b8 << 7) | b9;
    final footerSize = (flags & 0x10) != 0 ? 10 : 0;
    final end = 10 + tagSize + footerSize;
    return end <= bytes.length ? end : 0;
  }

  static int _trimTrailingId3v1(Uint8List bytes) {
    if (bytes.length >= 128) {
      final tagPos = bytes.length - 128;
      if (bytes[tagPos] == 0x54 &&
          bytes[tagPos + 1] == 0x41 &&
          bytes[tagPos + 2] == 0x47) {
        return tagPos; // "TAG"
      }
    }
    return bytes.length;
  }

  static int _findFirstValidFrame(Uint8List bytes, int start, int endLimit) {
    final maxScan = (start + 256 * 1024).clamp(start, endLimit - 4);
    for (var i = start; i <= maxScan; i++) {
      final header = parseFrameHeader(bytes, i);
      if (header == null) continue;
      final nextPos = i + header.frameSize;
      if (nextPos == endLimit) return i;
      if (nextPos + 4 <= endLimit && parseFrameHeader(bytes, nextPos) != null) {
        return i;
      }
    }
    return -1;
  }

  static bool _isVbrMetadataFrame(Uint8List bytes, int offset, int frameSize) {
    final limit = (offset + frameSize).clamp(offset, bytes.length);
    final scanEnd = (offset + 64).clamp(offset, limit);
    for (var i = offset + 4; i + 4 <= scanEnd; i++) {
      final b0 = bytes[i];
      final b1 = bytes[i + 1];
      final b2 = bytes[i + 2];
      final b3 = bytes[i + 3];
      // "Xing", "Info", or "VBRI"
      if ((b0 == 0x58 && b1 == 0x69 && b2 == 0x6E && b3 == 0x67) ||
          (b0 == 0x49 && b1 == 0x6E && b2 == 0x66 && b3 == 0x6F) ||
          (b0 == 0x56 && b1 == 0x42 && b2 == 0x52 && b3 == 0x49)) {
        return true;
      }
    }
    return false;
  }

  /// Parses a 4-byte MPEG audio frame header at [offset], or returns null if invalid.
  static MpegFrameHeader? parseFrameHeader(Uint8List bytes, int offset) {
    if (offset < 0 || offset + 4 > bytes.length) return null;

    final b0 = bytes[offset];
    final b1 = bytes[offset + 1];
    final b2 = bytes[offset + 2];

    if (b0 != 0xFF || (b1 & 0xE0) != 0xE0) return null;

    final versionBits = (b1 >> 3) & 0x03;
    final layerBits = (b1 >> 1) & 0x03;
    final bitrateIdx = (b2 >> 4) & 0x0F;
    final sampleRateIdx = (b2 >> 2) & 0x03;
    final padding = (b2 >> 1) & 0x01;

    if (versionBits == 1 || layerBits == 0) return null;
    if (bitrateIdx == 0 || bitrateIdx == 15 || sampleRateIdx == 3) return null;

    final isMpeg1 = versionBits == 3;
    final int bitrateKbps;
    if (isMpeg1) {
      bitrateKbps = switch (layerBits) {
        3 => _v1L1[bitrateIdx],
        2 => _v1L2[bitrateIdx],
        1 => _v1L3[bitrateIdx],
        _ => 0,
      };
    } else {
      bitrateKbps = switch (layerBits) {
        3 => _v2L1[bitrateIdx],
        2 || 1 => _v2L23[bitrateIdx],
        _ => 0,
      };
    }
    if (bitrateKbps <= 0) return null;

    final sampleRate = switch (versionBits) {
      3 => _sampleRatesMpeg1[sampleRateIdx],
      2 => _sampleRatesMpeg2[sampleRateIdx],
      0 => _sampleRatesMpeg25[sampleRateIdx],
      _ => 0,
    };
    if (sampleRate <= 0) return null;

    final bitrateBps = bitrateKbps * 1000;
    final int samplesPerFrame;
    final int frameSize;

    if (layerBits == 3) {
      // Layer I
      samplesPerFrame = 384;
      frameSize = (((12 * bitrateBps) ~/ sampleRate) + padding) * 4;
    } else if (layerBits == 2) {
      // Layer II
      samplesPerFrame = 1152;
      frameSize = ((144 * bitrateBps) ~/ sampleRate) + padding;
    } else {
      // Layer III (MP3)
      samplesPerFrame = isMpeg1 ? 1152 : 576;
      frameSize = ((samplesPerFrame * bitrateBps) ~/ (8 * sampleRate)) + padding;
    }

    if (frameSize < 16) return null;
    final durationMs = (samplesPerFrame * 1000.0) / sampleRate;

    return MpegFrameHeader(frameSize: frameSize, durationMs: durationMs);
  }
}

class Mp3ByteSlice {
  final int startByte;
  final int endByte;
  final int startOffsetMs;
  final int durationMs;

  const Mp3ByteSlice({
    required this.startByte,
    required this.endByte,
    required this.startOffsetMs,
    required this.durationMs,
  });

  int get byteLength => endByte - startByte;
}
