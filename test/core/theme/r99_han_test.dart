import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/r99_han.dart';
import 'package:studyking/core/theme/r99_style.dart';

class _Bundle extends CachingAssetBundle {
  _Bundle({required this.there});

  final bool there;
  final List<String> asked = [];

  @override
  Future<ByteData> load(String key) async {
    asked.add(key);
    if (!there) throw StateError('no such asset');
    return ByteData.sublistView(File(R99Han.asset).readAsBytesSync());
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a print that could not be read is asked for again, then never', () async {
    final missing = _Bundle(there: false);
    await R99Han.load(missing);
    expect(missing.asked, [R99Han.asset]);

    final there = _Bundle(there: true);
    await Future.wait([R99Han.load(there), R99Han.load(there)]);
    await R99Han.load(there);
    expect(there.asked, [R99Han.asset]);
  });

  test('the text of the interface falls back to it first', () {
    expect(R99Type.fallback.first, R99Han.family);
  });

  test('it has every Chinese character of the interface', () {
    final cut = File(
      'tool/cjk_cut/characters.txt',
    ).readAsStringSync().runes.toSet();
    final used = File('lib/l10n/app_zh.arb')
        .readAsStringSync()
        .runes
        .where((rune) => rune >= 0x3000 && rune <= 0x9fff);
    expect(
      [
        for (final rune in used)
          if (!cut.contains(rune)) String.fromCharCode(rune),
      ],
      isEmpty,
      reason:
          'add them to tool/cjk_cut/characters.txt and cut the font again, '
          'as assets/fonts/README.md says',
    );
  });
}
