import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/l10n/generated/app_localizations.dart';

/// The heading of a bottom sheet with a visible way out beside it, so leaving
/// does not depend on knowing that a sheet can be swiped away (#4343).
class SheetHeader extends StatelessWidget {
  const SheetHeader({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: AppLocalizations.of(context)!.close,
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
      ],
    );
  }
}
