/// Trust boundary for `file://` inputs (#3496).
///
/// The app only ever constructs a `file://` reference from a path the file
/// picker just returned. Pasted notes and restored sources can carry
/// arbitrary `file://` strings, so a local path may only be opened when it
/// is exactly the picker-provided [pickedFilePath] for this content.
bool isTrustedLocalFileUri(String value, String? pickedFilePath) =>
    pickedFilePath != null &&
    pickedFilePath.isNotEmpty &&
    value == 'file://$pickedFilePath';

/// The first `file://` reference among [values] that is not backed by
/// [pickedFilePath], or null when every reference is trusted.
String? firstUntrustedLocalFileUri(
  Iterable<String?> values,
  String? pickedFilePath,
) {
  for (final value in values) {
    if (value == null || !value.startsWith('file://')) continue;
    if (!isTrustedLocalFileUri(value, pickedFilePath)) return value;
  }
  return null;
}

/// Student-readable rejection for a `file://` reference with no picker
/// behind it. Kept in English like the other extraction failure messages
/// (they are persisted verbatim and rendered as-is).
const String untrustedLocalFileUriMessage =
    'Local files can only be read when they are opened from the file '
    'picker. Pick the file again, or paste its text instead.';
