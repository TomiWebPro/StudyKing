import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/ingestion/services/compound_file_probe.dart';

import '../../../helpers/compound_file_builder.dart';

void main() {
  bool probe(Uint8List bytes) =>
      CompoundFileProbe.isEncryptedOfficePackage(bytes);

  test('recognizes an encrypted Office package (#4206)', () {
    expect(probe(buildEncryptedOfficeFile()), isTrue);
  });

  test('follows a directory chain past the header part of the table', () {
    // Sector 14000 is covered by allocation-table part 109, the first one the
    // header has no room for. The names fill two directory sectors.
    final bytes = buildCompoundFile(
      padding: 14000,
      rootStreams: const [
        'One',
        'Two',
        'Three',
        'EncryptionInfo',
        'EncryptedPackage',
      ],
    );
    expect(probe(bytes), isTrue);
  });

  test('an ordinary compound file is not encrypted', () {
    expect(
      probe(buildCompoundFile(rootStreams: const ['WordDocument', '1Table'])),
      isFalse,
    );
    expect(
      probe(buildCompoundFile(rootStreams: const ['EncryptionInfo'])),
      isFalse,
    );
  });

  test('the names outside the root directory prove nothing', () {
    final asText = 'EncryptionInfo EncryptedPackage'
        .split('')
        .map((c) => '$c\u0000')
        .join();
    expect(
      probe(
        buildCompoundFile(
          rootStreams: const ['WordDocument'],
          padding: 1,
          paddingText: asText,
        ),
      ),
      isFalse,
    );
    expect(
      probe(
        buildCompoundFile(
          rootStreams: const ['WordDocument'],
          nestedStreams: const ['EncryptionInfo', 'EncryptedPackage'],
        ),
      ),
      isFalse,
      reason: 'an embedded encrypted document does not encrypt its host',
    );
  });

  test('truncated and foreign files are not encrypted', () {
    final bytes = buildEncryptedOfficeFile();
    for (final length in [0, 8, 511, 512, 700, 1023]) {
      expect(probe(Uint8List.sublistView(bytes, 0, length)), isFalse);
    }
    expect(probe(Uint8List(4096)), isFalse);
    expect(
      probe(Uint8List.fromList([0x50, 0x4B, 3, 4, ...List.filled(600, 0)])),
      isFalse,
    );
  });
}
