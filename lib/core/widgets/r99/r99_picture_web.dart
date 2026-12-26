import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui_web' as ui_web;

/// Decodes one JPEG [picture] of a film beside the main thread.
///
/// The codec of the engine decodes there too, but then copies each picture on
/// the main thread, which takes a fifth of the time a frame has.
Future<ui.Image> decodePicture(Uint8List picture) async {
  final file = _Blob([picture.toJS].toJS, _Kind(type: 'image/jpeg'));
  final bitmap = await _createImageBitmap(file).toDart;
  return ui_web.createImageFromImageBitmap(bitmap);
}

/// How many pictures are decoded at a time. A browser takes longer for one,
/// but does not mind to do some more of them.
const int decoders = 6;

@JS('Blob')
extension type _Blob._(JSObject _) implements JSObject {
  external factory _Blob(JSArray<JSAny> parts, _Kind kind);
}

extension type _Kind._(JSObject _) implements JSObject {
  external factory _Kind({String type});
}

@JS('createImageBitmap')
external JSPromise<JSObject> _createImageBitmap(_Blob file);
