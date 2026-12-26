import 'package:flutter/services.dart';

import '../utils/logger.dart';

/// The Chinese print of the 1999 interface: the common characters of Noto
/// Serif SC, cut by `tool/cjk_cut`.
///
/// It is read only once Chinese is in use together with the experimental
/// interfaces. In `pubspec.yaml` it would be a font every reader loads at the
/// start, on the web before the first picture. Until it is there, and for rare
/// characters, the print of the device stands in.
abstract final class R99Han {
  static const String family = 'NotoSerifHans';
  static const String asset = 'assets/fonts/NotoSerifHans.ttf';

  static final Logger _logger = const Logger('R99Han');
  static Future<void>? _reading;

  static Future<void> load([AssetBundle? bundle]) =>
      _reading ??= _read(bundle ?? rootBundle);

  static Future<void> _read(AssetBundle bundle) async {
    try {
      await (FontLoader(family)..addFont(bundle.load(asset))).load();
    } catch (error, stack) {
      _logger.w('The Chinese print could not be read', error, stack);
      // The next change of the interface may try again.
      _reading = null;
    }
  }
}
