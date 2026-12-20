import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/idle_executor_providers.dart'
    show idleExecutorProvider;
import '../../../core/providers/llm_providers.dart' show llmUsageMeterProvider;
import '../../ingestion/providers/ingestion_providers.dart'
    show bulkIngestionServiceProvider;
import '../services/data_backup_service.dart';

final dataBackupServiceProvider = Provider<DataBackupService>((ref) {
  return DataBackupService(
    // Lazy: only a clear/restore needs these owners, and most call sites
    // (settings read, widget tests) never mutate boxes (#3773).
    boxOwners: () => [
      ref.read(llmUsageMeterProvider),
      ref.read(idleExecutorProvider),
      ref.read(bulkIngestionServiceProvider),
    ],
  );
});
