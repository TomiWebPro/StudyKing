import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/plan_repository.dart';

/// Hive-backed storage for the active learning plan.
///
/// Widget tests override this with an in-memory fake so they never open a
/// real box.
final planRepositoryProvider =
    Provider<PlanRepository>((ref) => PlanRepository());
