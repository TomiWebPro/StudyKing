/// Shared CSV cell encoder for all CSV exports (CWE-1236 mitigation).
///
/// Every value written to a `.csv` file must go through [csvCell]:
///  1. Neutralize spreadsheet formula injection by prefixing a single quote
///     when the first character is `=`, `+`, `-`, `@`, tab or CR.
///  2. Apply RFC-4180 quoting (wrap in `"..."`, double embedded quotes)
///     when the value contains `,`, `"`, `\n` or `\r`.
///
/// CSV is data, not display: callers must keep invariant English formatting
/// (AGENTS.md i18n convention) and pass already-formatted strings in.
String csvCell(Object? value) {
  var s = value?.toString() ?? '';
  if (s.isNotEmpty && '=+-@\t\r'.contains(s[0])) {
    s = "'$s";
  }
  if (s.contains(RegExp(r'[",\n\r]'))) {
    s = '"${s.replaceAll('"', '""')}"';
  }
  return s;
}
