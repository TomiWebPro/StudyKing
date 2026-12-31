import 'dart:typed_data';

/// Reads just enough of an OLE compound file (MS-CFB) to recognize a
/// password-protected Office document (#4206).
///
/// Word, Excel and PowerPoint store an encrypted DOCX/XLSX/PPTX as a compound
/// file whose root storage holds an `EncryptionInfo` and an
/// `EncryptedPackage` stream. Only the directory is read, and only through
/// the file's own allocation table: a matching header or the same words
/// elsewhere in the file prove nothing.
class CompoundFileProbe {
  static const _signature = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1];
  static const _headerDifatEntries = 109;
  static const _maxRegularSector = 0xFFFFFFFA;
  static const _noStream = 0xFFFFFFFF;
  static const _entrySize = 128;
  static const _streamType = 2;
  static const _rootType = 5;

  /// An encrypted package has about ten directory entries; far larger
  /// directories belong to other documents and are not followed to the end.
  static const _maxDirectorySectors = 256;

  final ByteData _data;
  final int _sectorSize;

  CompoundFileProbe._(this._data, this._sectorSize);

  /// True when [bytes] are a compound file holding an encrypted Office
  /// package. Truncated, damaged and ordinary compound files return false.
  static bool isEncryptedOfficePackage(Uint8List bytes) {
    if (bytes.length < 512) return false;
    for (var i = 0; i < _signature.length; i++) {
      if (bytes[i] != _signature[i]) return false;
    }
    final data = ByteData.sublistView(bytes);
    final sectorShift = data.getUint16(30, Endian.little);
    if (sectorShift != 9 && sectorShift != 12) return false;
    final names = CompoundFileProbe._(
      data,
      1 << sectorShift,
    )._rootStreamNames();
    return names.contains('EncryptionInfo') &&
        names.contains('EncryptedPackage');
  }

  /// Names of the streams directly under the root storage.
  Set<String> _rootStreamNames() {
    final entries = _directoryEntryOffsets();
    if (entries.isEmpty || _data.getUint8(entries.first + 66) != _rootType) {
      return const {};
    }
    final names = <String>{};
    final visited = <int>{};
    final pending = [_data.getUint32(entries.first + 76, Endian.little)];
    while (pending.isNotEmpty) {
      final id = pending.removeLast();
      if (id == _noStream || id >= entries.length || !visited.add(id)) continue;
      final offset = entries[id];
      if (_data.getUint8(offset + 66) == _streamType) {
        names.add(_entryName(offset));
      }
      pending
        ..add(_data.getUint32(offset + 68, Endian.little))
        ..add(_data.getUint32(offset + 72, Endian.little));
    }
    return names;
  }

  String _entryName(int offset) {
    // The stored length counts bytes and includes the terminating NUL.
    final length = _data.getUint16(offset + 64, Endian.little);
    if (length < 2 || length > 64) return '';
    return String.fromCharCodes([
      for (var i = 0; i < length - 2; i += 2)
        _data.getUint16(offset + i, Endian.little),
    ]);
  }

  List<int> _directoryEntryOffsets() {
    final offsets = <int>[];
    final visited = <int>{};
    int? sector = _data.getUint32(48, Endian.little);
    while (sector != null &&
        visited.length < _maxDirectorySectors &&
        visited.add(sector)) {
      final start = _sectorOffset(sector);
      if (start == null) break;
      for (var i = 0; i < _sectorSize; i += _entrySize) {
        offsets.add(start + i);
      }
      sector = _nextSector(sector);
    }
    return offsets;
  }

  /// Byte offset of a sector that lies completely inside the file.
  int? _sectorOffset(int sector) {
    if (sector > _maxRegularSector) return null;
    final offset = (sector + 1) * _sectorSize;
    return offset + _sectorSize <= _data.lengthInBytes ? offset : null;
  }

  int? _nextSector(int sector) {
    final entriesPerSector = _sectorSize ~/ 4;
    final fatSector = _fatSector(sector ~/ entriesPerSector);
    if (fatSector == null) return null;
    final offset = _sectorOffset(fatSector);
    if (offset == null) return null;
    return _data.getUint32(
      offset + (sector % entriesPerSector) * 4,
      Endian.little,
    );
  }

  /// The sector holding part [index] of the allocation table: the first 109
  /// are listed in the header, the others in a chain of extra sectors.
  int? _fatSector(int index) {
    if (index < _headerDifatEntries) {
      return _data.getUint32(76 + index * 4, Endian.little);
    }
    final perSector = _sectorSize ~/ 4 - 1;
    var remaining = index - _headerDifatEntries;
    var sector = _data.getUint32(68, Endian.little);
    final visited = <int>{};
    while (visited.add(sector)) {
      final offset = _sectorOffset(sector);
      if (offset == null) return null;
      if (remaining < perSector) {
        return _data.getUint32(offset + remaining * 4, Endian.little);
      }
      remaining -= perSector;
      sector = _data.getUint32(offset + perSector * 4, Endian.little);
    }
    return null;
  }
}
