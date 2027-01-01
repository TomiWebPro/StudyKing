import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class FileUploadWidget extends StatefulWidget {
  final String? currentAnswer;
  final bool isSubmitted;
  final ValueChanged<String?> onAnswerChanged;

  const FileUploadWidget({
    super.key,
    this.currentAnswer,
    this.isSubmitted = false,
    required this.onAnswerChanged,
  });

  @override
  State<FileUploadWidget> createState() => _FileUploadWidgetState();
}

class _FileUploadWidgetState extends State<FileUploadWidget> {
  static final Logger _logger = const Logger('FileUploadWidget');
  String? _localAnswer;

  @override
  void initState() {
    super.initState();
    _localAnswer = widget.currentAnswer;
  }

  @override
  void didUpdateWidget(covariant FileUploadWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentAnswer != widget.currentAnswer) {
      _localAnswer = widget.currentAnswer;
    }
  }

  Future<void> _pickFile() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'txt', 'md'],
        withReadStream: true,
      );
      if (!mounted) return;
      if (result != null && result.files.isNotEmpty) {
        final file = result.files.first;
        final bytes = BytesBuilder(copy: false);
        const limit = 10 * 1024 * 1024;
        if (file.size > limit) throw const FormatException('Upload exceeds 10 MiB');
        final stream = file.readStream;
        if (stream != null) {
          await for (final chunk in stream) {
            if (!mounted) return;
            if (bytes.length + chunk.length > limit) throw const FormatException('Upload exceeds 10 MiB');
            bytes.add(chunk);
          }
        } else if (file.bytes != null) {
          bytes.add(file.bytes!);
        }
        if (!mounted || widget.isSubmitted) return;
        if (bytes.isEmpty || bytes.length > limit) throw const FormatException('Invalid attachment');
        final name = file.name.replaceAll('||', '_');
        final answer = '$name||${base64Encode(bytes.takeBytes())}';
        setState(() => _localAnswer = answer);
        widget.onAnswerChanged(answer);
      }
    } catch (e) {
      _logger.w('Failed to pick file', e);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.somethingWentWrong)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final hasFile = _localAnswer != null && _localAnswer!.isNotEmpty;
    final fileName = hasFile ? _localAnswer!.split('||').first : null;
    // The button already exposes one labelled button node; an extra Semantics
    // wrapper would duplicate it with a conflicting name (#3784).
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          onPressed: widget.isSubmitted ? null : _pickFile,
          icon: Icon(hasFile ? Icons.check_circle : Icons.upload_file),
          label: Text(hasFile ? l10n.fileAttached : l10n.uploadFile),
        ),
        if (hasFile && fileName != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              fileName,
              style: Theme.of(context).textTheme.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }
}
