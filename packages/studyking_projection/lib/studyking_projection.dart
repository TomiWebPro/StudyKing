import 'package:flutter/services.dart';

/// Start only after MediaProjection consent, before opening the WebRTC track.
abstract final class ProjectionService {
  static const _channel = MethodChannel('app.studyking/projection');
  static Future<void> start() =>
      _channel.invokeMethod<void>('start').timeout(const Duration(seconds: 8));
  static Future<void> stop() => _channel.invokeMethod<void>('stop');
}
