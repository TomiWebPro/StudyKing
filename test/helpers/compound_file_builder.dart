import 'dart:typed_data';

/// Builds a minimal OLE compound file (512-byte sectors) whose directory lists
/// [rootStreams] under the root and [nestedStreams] under a storage of the
/// root. [padding] sectors of [paddingText] come before the directory.
Uint8List buildCompoundFile({
  List<String> rootStreams = const [],
  List<String> nestedStreams = const [],
  int padding = 0,
  String paddingText = '',
}) {
  const sectorSize = 512;
  const none = 0xFFFFFFFF;
  const endOfChain = 0xFFFFFFFE;
  final entries = <Uint8List>[];

  Uint8List entry(String name, int type, {int right = none, int child = none}) {
    final bytes = Uint8List(128);
    final data = ByteData.sublistView(bytes);
    for (var i = 0; i < name.length; i++) {
      data.setUint16(i * 2, name.codeUnitAt(i), Endian.little);
    }
    data
      ..setUint16(64, (name.length + 1) * 2, Endian.little)
      ..setUint8(66, type)
      ..setUint32(68, none, Endian.little)
      ..setUint32(72, right, Endian.little)
      ..setUint32(76, child, Endian.little);
    return bytes;
  }

  final hasStorage = nestedStreams.isNotEmpty;
  final rootChildren = rootStreams.length + (hasStorage ? 1 : 0);
  entries.add(entry('Root Entry', 5, child: rootChildren == 0 ? none : 1));
  for (var i = 0; i < rootStreams.length; i++) {
    final id = i + 1;
    entries.add(entry(rootStreams[i], 2, right: id < rootChildren ? id + 1 : none));
  }
  if (hasStorage) {
    entries.add(entry('ObjectPool', 1, child: rootChildren + 1));
    for (var i = 0; i < nestedStreams.length; i++) {
      entries.add(
        entry(
          nestedStreams[i],
          2,
          right: i + 1 < nestedStreams.length ? rootChildren + 2 + i : none,
        ),
      );
    }
  }
  while (entries.length % 4 != 0) {
    entries.add(Uint8List(128));
  }

  final directorySectors = entries.length ~/ 4;
  // Order: padding, directory, allocation table, extra table index.
  var fatSectors = 1;
  late int extraSectors;
  while (true) {
    extraSectors = fatSectors > 109 ? ((fatSectors - 109) / 127).ceil() : 0;
    final total = padding + directorySectors + fatSectors + extraSectors;
    if (total <= fatSectors * 128) break;
    fatSectors++;
  }
  final firstFat = padding + directorySectors;
  final firstExtra = firstFat + fatSectors;
  final bytes = Uint8List((firstExtra + extraSectors + 1) * sectorSize);
  final data = ByteData.sublistView(bytes);
  bytes.setAll(0, const [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]);
  data
    ..setUint16(30, 9, Endian.little)
    ..setUint32(44, fatSectors, Endian.little)
    ..setUint32(48, padding, Endian.little)
    ..setUint32(68, extraSectors == 0 ? endOfChain : firstExtra, Endian.little)
    ..setUint32(72, extraSectors, Endian.little);
  for (var i = 0; i < 109; i++) {
    data.setUint32(76 + i * 4, i < fatSectors ? firstFat + i : none, Endian.little);
  }
  for (var i = 109; i < fatSectors; i++) {
    final slot = i - 109;
    final offset = (firstExtra + slot ~/ 127 + 1) * sectorSize;
    data.setUint32(offset + (slot % 127) * 4, firstFat + i, Endian.little);
  }
  for (var i = 0; i < extraSectors; i++) {
    data.setUint32(
      (firstExtra + i + 1) * sectorSize + 127 * 4,
      i + 1 < extraSectors ? firstExtra + i + 1 : endOfChain,
      Endian.little,
    );
  }

  bytes.setAll(sectorSize, paddingText.codeUnits);
  for (var i = 0; i < entries.length; i++) {
    bytes.setAll((padding + 1) * sectorSize + i * 128, entries[i]);
  }
  for (var i = 0; i < directorySectors; i++) {
    data.setUint32(
      (firstFat + 1) * sectorSize + (padding + i) * 4,
      i + 1 < directorySectors ? padding + i + 1 : endOfChain,
      Endian.little,
    );
  }
  return bytes;
}

/// What Office writes for a password-protected DOCX, XLSX or PPTX.
Uint8List buildEncryptedOfficeFile() => buildCompoundFile(
      rootStreams: const ['EncryptedPackage', 'EncryptionInfo'],
      nestedStreams: const ['DataSpaceMap', 'Version'],
    );
