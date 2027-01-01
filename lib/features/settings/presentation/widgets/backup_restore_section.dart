import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Backup, restore and auto-backup actions for the settings screen.
///
/// `DataBackupService` rejects export and restore on web, so on web the
/// actions are replaced by a single disabled entry with an explanation
/// instead of letting the user walk through dialogs that can only end in a
/// failure snackbar (#1502).
class BackupRestoreSection extends StatelessWidget {
  const BackupRestoreSection({
    super.key,
    required this.isWeb,
    required this.onExportBackup,
    required this.onImportBackup,
    required this.onAutoBackup,
    this.isImporting = false,
  });

  final bool isWeb;
  final VoidCallback onExportBackup;
  final VoidCallback onImportBackup;
  final VoidCallback onAutoBackup;

  /// True while an import/restore runs: the import entry is disabled so two
  /// restores cannot interleave (#2391).
  final bool isImporting;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: isWeb
          ? ListTile(
              enabled: false,
              leading: const Icon(Icons.cloud_off),
              title: Text(l10n.backupAndRestore),
              subtitle: Text(l10n.backupUnavailableOnWeb),
            )
          : Column(
              children: [
                _tile(
                  l10n.exportBackup,
                  l10n.exportAllDataDescription,
                  Icons.backup,
                  onExportBackup,
                ),
                _tile(
                  l10n.importBackup,
                  l10n.importFromFileDescription,
                  Icons.restore_page,
                  isImporting ? null : onImportBackup,
                ),
                _tile(
                  l10n.autoBackup,
                  l10n.autoBackupDescription,
                  Icons.schedule,
                  onAutoBackup,
                ),
              ],
            ),
    );
  }

  Widget _tile(String title, String subtitle, IconData icon, VoidCallback? onTap) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const DirectionalChevron(size: AppIconSize.action),
      onTap: onTap,
    );
  }
}
