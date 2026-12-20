import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show boxMemoryOwnersProvider;
import '../services/data_backup_service.dart';

final dataBackupServiceProvider = Provider<DataBackupService>((ref) {
  return DataBackupService(
    // Lazy: only a clear/restore needs these owners, and most call sites
    // (settings read, widget tests) never mutate boxes (#3773). The owners
    // themselves are wired in app_providers.dart, which may reference
    // feature providers; a feature provider must not import another feature.
    boxOwners: () => ref.read(boxMemoryOwnersProvider),
  );
});
