import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/sun.dart';
import 'package:studyking/core/utils/time_zone_places.dart';

/// Finds out roughly where the reader is, for the light outside of the window
/// in the 1999 interface.
///
/// The time zone of the device has to do: it is there without a question to
/// the reader, and nothing is sent anywhere.
class ReaderPlaceService {
  ReaderPlaceService({Future<String> Function()? timeZone})
    : _timeZone = timeZone ?? _ofDevice;

  static final Logger _logger = const Logger('ReaderPlaceService');

  final Future<String> Function() _timeZone;

  static Future<String> _ofDevice() async =>
      (await FlutterTimezone.getLocalTimezone()).identifier;

  /// The place of the reader, or null if the zone of the device has none.
  Future<Result<GeoPlace?>> find() async {
    try {
      return Result.success(placeOfTimeZone(await _timeZone()));
    } catch (error, stack) {
      _logger.w('The time zone of this device is not known', error, stack);
      return Result.failure('The time zone of this device is not known');
    }
  }
}
