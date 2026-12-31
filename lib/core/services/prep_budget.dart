import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// Preparation spend categories that divide the student's preparation token
/// budget (docs/vision_next_term.md §4.2).
///
/// [taskTypeKey] is the exact string written to
/// [LlmUsageRecord.taskType] by preparation work, so a
/// [PrepBudgetService] can read live spend straight off
/// [LlmUsageMeter.getTotalTokensPerTaskTypeSince] without inventing a parallel
/// tracker. The `background` key intentionally matches
/// `LlmTaskType.background`'s recorded name, so background prep shows up in
/// the same aggregate the meter already maintains.
enum PrepCategory {
  /// PDF / textbook / notes ingestion into the knowledge base (§4.1).
  pdfIngestion,

  /// Question-bank expansion: variants, difficulty tagging (§4.1).
  questionVariants,

  /// Lesson pre-generation: blocks, examples, exercises, homework (§4.1).
  lessonPrep,

  /// Embedding + retrieval pipeline tokens (§4.1).
  embeddings,

  /// Catch-all for background/idle preparation work.
  background;

  String get taskTypeKey {
    switch (this) {
      case PrepCategory.pdfIngestion:
        return 'pdf_ingestion';
      case PrepCategory.questionVariants:
        return 'question_variants';
      case PrepCategory.lessonPrep:
        return 'lesson_prep';
      case PrepCategory.embeddings:
        return 'embeddings';
      case PrepCategory.background:
        return 'background';
    }
  }

  /// Reverse lookup: returns the [PrepCategory] whose [taskTypeKey] matches
  /// [key], or `null` when [key] is not a recognised preparation category.
  /// Used by the LlmTaskManagerScreen filter dropdown to map raw task-type
  /// strings to localized category labels.
  static PrepCategory? fromTaskTypeKey(String key) {
    for (final category in PrepCategory.values) {
      if (category.taskTypeKey == key) return category;
    }
    return null;
  }
}

/// Rolling window over which per-category preparation caps are enforced.
///
/// Spend timestamped before the window is excluded by
/// [PrepBudgetService], so an exhausted category becomes spendable again
/// once its old spend rolls out of the window instead of staying capped
/// forever (issue #893).
enum PrepBudgetWindow {
  /// Rolling 24-hour window.
  day,

  /// Rolling 7-day window (the default; matches the "week of simulated
  /// off-periods" acceptance scenario in vision §4.4).
  week;

  Duration get duration => switch (this) {
        PrepBudgetWindow.day => const Duration(days: 1),
        PrepBudgetWindow.week => const Duration(days: 7),
      };

  /// Reverse lookup by [Enum.name]; unknown/absent names fall back to [week].
  static PrepBudgetWindow fromName(String? name) {
    for (final window in PrepBudgetWindow.values) {
      if (window.name == name) return window;
    }
    return PrepBudgetWindow.week;
  }
}

/// Student-steerable preparation budget (docs/vision_next_term.md §4.2).
///
/// Holds per-category token caps plus an enabled switch ("Prepare while I'm
/// away" master toggle). Caps are absolute token amounts within the rolling
/// [window]; the Settings surface presents them as percentages of a rolling
/// budget and persists student edits.
///
/// The caps are a *partition* of one budget, not independent allowances
/// (issue #1041): every category — including the [PrepCategory.background]
/// catch-all — counts toward [referenceTotalTokens], so the caps always sum
/// to at most that reference and their percentages can never exceed 100% in
/// total. [withPercent], the settings controller's cap setters,
/// [clampedToReferenceBudget] (applied by the repository on load/save) and
/// the aggregate check in [canSpend] all enforce the partition, and the
/// Settings surface shows the total allocated share. [PrepBudget.defaults]
/// keeps the §4.2 vision ratio for the four named categories
/// (PDF→KB : Q-bank : lesson prep : embeddings = 40:30:20:10) scaled to a
/// 90% share, with background taking the remaining 10%, so the defaults sum
/// to exactly the 500 000-token reference (36/27/18/9/10%).
///
/// Also holds quiet-hours configuration: when [quietHoursStart] and
/// [quietHoursEnd] are both set, the [IdleExecutor] defers heavy prep tasks
/// during the quiet window to prevent disturbing the student at night
/// (vision §4.2: "Prepare while I'm away" master switch + quiet-hours).
class PrepBudget {
  /// When false, no preparation tokens may be spent (master switch off).
  final bool enabled;

  /// Per-category token caps. A category absent from the map has a cap of 0.
  final Map<PrepCategory, int> caps;

  /// Hour of day (0–23) when quiet hours begin, or null when quiet hours
  /// are not configured. When the window wraps midnight (e.g. start 22,
  /// end 8) the check handles the wraparound.
  final int? quietHoursStart;

  /// Hour of day (0–23) when quiet hours end, or null when quiet hours
  /// are not configured.
  final int? quietHoursEnd;

  /// Set of subject IDs for which preparation is disabled.
  /// Empty means all subjects are enabled (default). When a subject's
  /// toggle is switched off in Settings, its ID is added here so the
  /// IdleExecutor can skip prep for that syllabus (vision §4.2:
  /// "per-syllabus opt-in").
  final Set<String> disabledSubjects;

  /// Rolling window the caps apply to. Only spend timestamped within this
  /// window counts against [caps]; older spend is ignored.
  final PrepBudgetWindow window;

  const PrepBudget({
    required this.enabled,
    required this.caps,
    this.quietHoursStart,
    this.quietHoursEnd,
    this.disabledSubjects = const {},
    this.window = PrepBudgetWindow.week,
  });

  /// Start of the rolling budget window containing [now] (inclusive).
  DateTime windowStart(DateTime now) => now.subtract(window.duration);

  /// Default caps: the four vision categories keep their §4.2 relative
  /// split (40:30:20:10) scaled to 90% of the 500k reference, and the
  /// background catch-all takes the remaining 10% *inside* the same
  /// reference (issue #1041) — 36/27/18/9/10%, summing to exactly 500k.
  /// Quiet hours and per-subject opt-in are null/empty by default (student
  /// must configure them).
  static const PrepBudget defaults = PrepBudget(
    enabled: true,
    caps: {
      PrepCategory.pdfIngestion: 180000,
      PrepCategory.questionVariants: 135000,
      PrepCategory.lessonPrep: 90000,
      PrepCategory.embeddings: 45000,
      PrepCategory.background: 50000,
    },
    quietHoursStart: null,
    quietHoursEnd: null,
    disabledSubjects: {},
    window: PrepBudgetWindow.week,
  );

  /// Fail-closed budget used before a persisted budget has loaded (or when
  /// loading it failed): preparation is disabled and every cap is 0, so a
  /// corrupt/unreadable persisted value can never silently re-enable token
  /// spend the student had switched off (issue #1068).
  static const PrepBudget denyAll = PrepBudget(
    enabled: false,
    caps: {
      PrepCategory.pdfIngestion: 0,
      PrepCategory.questionVariants: 0,
      PrepCategory.lessonPrep: 0,
      PrepCategory.embeddings: 0,
      PrepCategory.background: 0,
    },
    window: PrepBudgetWindow.week,
  );

  /// A copy with the provided fields replaced.
  ///
  /// Because `null` already means "keep the current value" for the nullable
  /// quiet-hours fields, passing null cannot clear them (issue #1936). Set
  /// [clearQuietHours] to reset both hours to null first; explicitly provided
  /// [quietHoursStart]/[quietHoursEnd] still win over the clear.
  PrepBudget copyWith({
    bool? enabled,
    Map<PrepCategory, int>? caps,
    int? quietHoursStart,
    int? quietHoursEnd,
    bool clearQuietHours = false,
    Set<String>? disabledSubjects,
    PrepBudgetWindow? window,
  }) {
    return PrepBudget(
      enabled: enabled ?? this.enabled,
      // Always copy the collections (even caller-provided ones): PrepBudget is
      // treated as an immutable value, so a caller mutating the map/set it
      // passed must never change live budget state without a copyWith, save or
      // notification (issue #2121).
      caps: Map<PrepCategory, int>.of(caps ?? this.caps),
      quietHoursStart: clearQuietHours
          ? quietHoursStart
          : (quietHoursStart ?? this.quietHoursStart),
      quietHoursEnd: clearQuietHours
          ? quietHoursEnd
          : (quietHoursEnd ?? this.quietHoursEnd),
      disabledSubjects: Set<String>.of(disabledSubjects ?? this.disabledSubjects),
      window: window ?? this.window,
    );
  }

  /// A copy with quiet hours disabled. Equivalent to
  /// `copyWith(clearQuietHours: true)` and clearer at call sites that only
  /// want to turn the quiet window off.
  PrepBudget withoutQuietHours() => copyWith(clearQuietHours: true);

  /// Whether [now] falls within the quiet-hours window, meaning heavy prep
  /// tasks should be deferred to avoid disturbing the student.
  ///
  /// Returns false when quiet hours are not configured (either hour is null)
  /// or when start == end (no window). Handles midnight wraparound: a window
  /// like 22:00–08:00 covers hours 22–23 and 0–7.
  bool shouldDeferForQuietHours(DateTime now) {
    final start = quietHoursStart;
    final end = quietHoursEnd;
    if (start == null || end == null) return false;
    if (start == end) return false;
    final hour = now.hour;
    if (start < end) {
      // Same-day window, e.g. 09:00–17:00.
      return hour >= start && hour < end;
    } else {
      // Wraparound window, e.g. 22:00–08:00 → covers 22,23 + 0–7.
      return hour >= start || hour < end;
    }
  }

  /// Whether preparation is enabled for [subjectId]. Returns false when the
  /// subject has been explicitly disabled by the student via the per-subject
  /// prep toggle in Settings. An empty [disabledSubjects] set means all
  /// subjects are enabled (default behaviour).
  bool isPrepEnabledForSubject(String subjectId) {
    if (disabledSubjects.isEmpty) return true;
    // Compared normalized (#2041): the id may come from a model, and " Math "
    // must not prepare what the student paused as "math".
    final wanted = subjectId.normalized;
    return !disabledSubjects.any((id) => id.normalized == wanted);
  }

  /// Reference total budget used to map absolute caps to percentages in the
  /// Settings surface. The vision §4.2 default split (40/30/20/10) is expressed
  /// as caps over this total, so the student can steer each category as a
  /// percentage of a known whole.
  static const int referenceTotalTokens = 500000;

  /// Sum of all per-category caps (negative caps count as zero). Under the
  /// partition invariant (issue #1041) this never exceeds
  /// [referenceTotalTokens] for budgets written through the enforcing
  /// paths; legacy/raw-constructed budgets may exceed it until clamped via
  /// [clampedToReferenceBudget].
  int get totalCappedTokens {
    var total = 0;
    for (final category in PrepCategory.values) {
      final cap = caps[category] ?? 0;
      if (cap > 0) total += cap;
    }
    return total;
  }

  /// Total allocated share, as a percentage of [referenceTotalTokens]
  /// (0–100 for partition-valid budgets). Shown in Settings so the student
  /// sees the whole budget is one 500k pot, not five independent ones.
  int get totalPercentAllocated =>
      ((totalCappedTokens / referenceTotalTokens) * 100).round();

  /// Tokens [category] may still be raised by before the caps would exceed
  /// [referenceTotalTokens] (issue #1041 partition room). Zero when the
  /// other categories already consume the whole reference.
  int roomForCategory(PrepCategory category) {
    var others = 0;
    for (final c in PrepCategory.values) {
      if (c == category) continue;
      final cap = caps[c] ?? 0;
      if (cap > 0) others += cap;
    }
    final room = referenceTotalTokens - others;
    return room > 0 ? room : 0;
  }

  /// A copy whose caps satisfy the partition invariant: every cap is
  /// clamped to at least zero and proportionally scaled down (preserving
  /// their relative sizes) when they sum to more than
  /// [referenceTotalTokens]. Returns `this` unchanged when the budget is
  /// already valid, so callers can detect normalization with [identical].
  /// Applied by the repository on load/save so legacy persisted budgets
  /// (whose caps could sum to 550k) are brought inside the reference.
  PrepBudget clampedToReferenceBudget() {
    var hasNegative = false;
    var total = 0;
    for (final category in PrepCategory.values) {
      final cap = caps[category] ?? 0;
      if (cap < 0) hasNegative = true;
      if (cap > 0) total += cap;
    }
    if (!hasNegative && total <= referenceTotalTokens) return this;
    // Only negatives to remove: zero them and leave the others as set, never
    // scale a partition that is under the reference up to it.
    if (total <= referenceTotalTokens) {
      return copyWith(caps: {
        for (final c in PrepCategory.values)
          c: (caps[c] ?? 0) > 0 ? caps[c]! : 0,
      });
    }
    return copyWith(caps: {
      for (final c in PrepCategory.values)
        c: (caps[c] ?? 0) > 0
            ? ((caps[c]! * referenceTotalTokens) ~/ total)
            : 0,
    });
  }

  /// Percentage of [referenceTotalTokens] allocated to [category] (0–100).
  int percentFor(PrepCategory category) {
    final cap = caps[category] ?? 0;
    return ((cap / referenceTotalTokens) * 100).round();
  }

  /// A copy with the cap for [category] set to the token amount implied by
  /// [percent] of [referenceTotalTokens] (clamped to 0–100), further
  /// clamped to the partition room left by the other categories so the
  /// summed percentages can never exceed 100% (issue #1041).
  PrepBudget withPercent(PrepCategory category, int percent) {
    final clamped = percent.clamp(0, 100);
    final requested = (clamped / 100 * referenceTotalTokens).round();
    final room = roomForCategory(category);
    final cap = requested > room ? room : requested;
    return copyWith(caps: {
      for (final c in PrepCategory.values) c: c == category ? cap : (caps[c] ?? 0),
    });
  }

  /// Tokens remaining in [category] for the given per-task-type spend map,
  /// clamped to zero once the cap is exhausted. [spentByCategory] must
  /// already be restricted to the rolling [window] — [PrepBudgetService]
  /// does that via the meter's timestamp-filtered aggregates; direct
  /// callers passing all-time spend get all-time accounting.
  int remainingFor(PrepCategory category, Map<String, int> spentByCategory) {
    final cap = caps[category] ?? 0;
    final spent = spentByCategory[category.taskTypeKey] ?? 0;
    final remaining = cap - spent;
    return remaining > 0 ? remaining : 0;
  }

  /// Whether [tokens] more may be spent in [category] without exceeding its
  /// cap. Denied entirely when the budget is disabled (master switch off).
  ///
  /// Also enforces the aggregate partition (issue #1041): the spend must
  /// fit inside [referenceTotalTokens] across *all* categories, so a legacy
  /// over-allocated budget (caps summing past the reference) still cannot
  /// authorize more than the intended total.
  bool canSpend(
    PrepCategory category,
    int tokens,
    Map<String, int> spentByCategory,
  ) {
    if (!enabled) return false;
    if (tokens < 0) return false;
    if (tokens > 0) {
      var totalSpent = 0;
      for (final c in PrepCategory.values) {
        final spent = spentByCategory[c.taskTypeKey] ?? 0;
        if (spent > 0) totalSpent += spent;
      }
      if (tokens > referenceTotalTokens - totalSpent) return false;
    }
    return remainingFor(category, spentByCategory) >= tokens;
  }
}

/// Shared ledger of in-flight preparation token reservations (issue #1933).
///
/// [PrepBudgetService.canSpend] checks recorded meter spend only, so two
/// concurrent prep tasks (the idle queue and a mentor prep tool, or two PDF
/// ingestions) can both pass the cap check before either has recorded usage
/// and together exceed the category cap. A reservation is taken atomically
/// with the check ([PrepBudgetService.tryReserve]) and released when the task
/// finishes, so the second task sees the first one's estimate as already
/// spent.
///
/// Every service metering the same [LlmUsageMeter] shares one ledger
/// ([forMeter]) - the meter is the app-wide spend source of truth, so
/// reservations must be shared alongside it, across separately constructed
/// [PrepBudgetService] instances.
class PrepReservationLedger {
  static final Expando<PrepReservationLedger> _byMeter =
      Expando<PrepReservationLedger>('PrepReservationLedger');

  /// The ledger shared by every [PrepBudgetService] metering [meter].
  static PrepReservationLedger forMeter(LlmUsageMeter meter) =>
      _byMeter[meter] ??= PrepReservationLedger();

  final Map<String, int> _reserved = {};

  PrepReservationLedger();

  /// Tokens currently reserved in [taskTypeKey] by in-flight prep tasks.
  int reservedFor(String taskTypeKey) => _reserved[taskTypeKey] ?? 0;

  /// Snapshot of the outstanding reservations, keyed by task type.
  Map<String, int> get reservedByTaskType => Map<String, int>.unmodifiable(_reserved);

  PrepReservation _reserve(String taskTypeKey, int tokens) {
    if (tokens > 0) {
      _reserved[taskTypeKey] = reservedFor(taskTypeKey) + tokens;
    }
    return PrepReservation._(this, taskTypeKey, tokens);
  }

  void _release(String taskTypeKey, int tokens) {
    if (tokens <= 0) return;
    final remaining = reservedFor(taskTypeKey) - tokens;
    if (remaining > 0) {
      _reserved[taskTypeKey] = remaining;
    } else {
      _reserved.remove(taskTypeKey);
    }
  }
}

/// Lease on tokens reserved in a [PrepReservationLedger] for one in-flight
/// prep task. Callers must [release] it on completion, failure and deferral.
class PrepReservation {
  final PrepReservationLedger _ledger;
  final String _taskTypeKey;
  final int tokens;
  final bool _owns;
  bool _released = false;

  PrepReservation._(this._ledger, this._taskTypeKey, this.tokens)
      : _owns = true;

  PrepReservation._view(PrepReservation owner)
      : _ledger = owner._ledger,
        _taskTypeKey = owner._taskTypeKey,
        tokens = owner.tokens,
        _owns = false;

  /// The prep category (task-type key) this lease was reserved in. Lets a
  /// caller re-entering the same invocation recognise an enclosing lease
  /// instead of reserving the same estimate a second time (#3442).
  String get taskTypeKey => _taskTypeKey;

  bool get isReleased => _released;

  /// A non-owning view of this lease for a nested consumer (#3442): same
  /// category and tokens, but [release] is a no-op, so a prep tool running
  /// inside an idle-executor task can adopt the executor's reservation
  /// without ending it early. The owner releases the real lease.
  PrepReservation view() => PrepReservation._view(this);

  /// Returns the reserved tokens to the ledger. Idempotent, and a no-op on
  /// a non-owning [view] - only the lease owner releases.
  void release() {
    if (_released || !_owns) return;
    _released = true;
    _ledger._release(_taskTypeKey, tokens);
  }
}

/// Enforces a [PrepBudget] against live spend recorded in [LlmUsageMeter].
///
/// This is the minimal, testable solidification of vision §4.2/§4.4: it
/// exposes per-category remaining spend and a `canSpend` gate read directly
/// from the meter's per-task-type aggregates, so a student who halves one
/// category's cap never silently starves the others. It does not drive the
/// meter itself — consuming it (recording a pre-run token estimate before a
/// background task spends) is the follow-up wiring step; this layer only
/// consumes what the meter already records.
///
/// Cap enforcement ([remainingFor]/[canSpend]) and the per-category spend /
/// cost counters are *rolling-window* figures: only usage records
/// timestamped within [PrepBudget.window] count, so spend older than the
/// window stops blocking a category (issue #893). The prep-vs-live totals
/// ([totalPrepTokens]/[totalLiveTokens]) intentionally stay all-time — they
/// are transparency counters, not cap enforcement.
class PrepBudgetService {
  final LlmUsageMeter _meter;
  final PrepBudget budget;
  final DateTime Function() _now;

  /// In-flight reservations counted against the caps by [canSpend],
  /// [remainingFor] and [tryReserve] (issue #1933). Defaults to the ledger
  /// shared by every service metering the same [LlmUsageMeter].
  final PrepReservationLedger reservations;

  PrepBudgetService({
    required LlmUsageMeter meter,
    this.budget = PrepBudget.defaults,
    DateTime Function()? now,
    PrepReservationLedger? reservations,
  })  : _meter = meter,
        _now = now ?? DateTime.now,
        reservations = reservations ?? PrepReservationLedger.forMeter(meter);

  /// Inclusive start of the current rolling budget window.
  DateTime get windowStart => budget.windowStart(_now());

  /// Tokens per task type within the rolling window only.
  Map<String, int> _windowedTokensPerTaskType() =>
      _meter.getTotalTokensPerTaskTypeSince(windowStart);

  /// Meter spend within the window plus outstanding in-flight reservations,
  /// i.e. the effective spend a cap check must compare against.
  Map<String, int> _effectiveTokensPerTaskType() {
    final spent = Map<String, int>.of(_windowedTokensPerTaskType());
    for (final entry in reservations.reservedByTaskType.entries) {
      spent[entry.key] = (spent[entry.key] ?? 0) + entry.value;
    }
    return spent;
  }

  /// Estimated cost per task type within the rolling window only.
  Map<String, double> _windowedCostPerTaskType() =>
      _meter.getTotalCostPerTaskTypeSince(windowStart);

  /// Live tokens spent per category *within the rolling window* (for §4.2
  /// "live counters: tokens per category"), so the counters agree with
  /// [remainingFor]: spent-in-window + remaining = cap. Unrecognised task
  /// types in the meter are ignored.
  Map<PrepCategory, int> spendingByCategory() {
    final byType = _windowedTokensPerTaskType();
    final out = <PrepCategory, int>{};
    for (final category in PrepCategory.values) {
      out[category] = byType[category.taskTypeKey] ?? 0;
    }
    return out;
  }

  /// Live est. cost spent per category *within the rolling window* (for
  /// §4.2 "est. cost per category").
  /// Unrecognised / null-taskType records in the meter are ignored — they
  /// are treated as live spend, not attributed to any prep category, exactly
  /// as [spendingByCategory] does for tokens. This keeps the per-category
  /// cost counters consistent with the token counters and prevents the
  /// `unknown`-bucket total from being inflated across every empty category.
  Map<PrepCategory, double> costByCategory() {
    final byType = _windowedCostPerTaskType();
    final out = <PrepCategory, double>{};
    for (final category in PrepCategory.values) {
      out[category] = byType[category.taskTypeKey] ?? 0.0;
    }
    return out;
  }

  /// Total tokens spent across all preparation categories, read straight
  /// from the meter's per-task-type aggregates. Realises the §4.2 "live
  /// counters: tokens per category" counter as an aggregate; the §4.4
  /// prep-vs-live thesis test compares it against live chat tokens.
  int totalPrepTokens() {
    final byType = _meter.getTotalTokensPerTaskType();
    var total = 0;
    for (final category in PrepCategory.values) {
      total += byType[category.taskTypeKey] ?? 0;
    }
    return total;
  }

  /// Total tokens spent on live (non-preparation) work — the complement of
  /// [totalPrepTokens] against the meter's per-task-type aggregates
  /// (Vision Next-Term §0 thesis: "Students must be able to see where tokens
  /// go"). Sums every task-type bucket that is NOT a [PrepCategory], which is
  /// equivalent to `LlmUsageMeter.getTotalTokens() - totalPrepTokens()` but
  /// reads from the same per-task-type snapshot as [totalPrepTokens], keeping
  /// the two values consistent when tests stub the meter with a fake.
  /// Unclassified / null task types (recorded under `unknown`) are treated as
  /// live, so the two sums always partition the meter's total exactly.
  int totalLiveTokens() {
    final byType = _meter.getTotalTokensPerTaskType();
    final prepKeys = {for (final category in PrepCategory.values) category.taskTypeKey};
    var total = 0;
    for (final entry in byType.entries) {
      if (!prepKeys.contains(entry.key)) {
        total += entry.value;
      }
    }
    return total;
  }

  /// Tokens remaining in [category] against the live meter and any in-flight
  /// reservations, counting only spend inside the rolling window.
  int remainingFor(PrepCategory category) =>
      budget.remainingFor(category, _effectiveTokensPerTaskType());

  /// Whether the "Prepare while I'm away" master switch is on. The
  /// [IdleExecutor] consults this independently of any per-task token
  /// estimate (issue #884): when it is false no prep task may run, even one
  /// that carries no estimate for the category-cap check.
  bool get isEnabled => budget.enabled;

  /// Whether [tokens] more can be spent in [category] without exceeding its
  /// rolling-window cap, counting in-flight reservations (and only when the
  /// budget is enabled). Read-only: it does not reserve - use [tryReserve]
  /// for an atomic check-and-reserve.
  bool canSpend(PrepCategory category, int tokens) =>
      budget.canSpend(category, tokens, _effectiveTokensPerTaskType());

  /// Atomically checks the [category] cap and reserves [tokens] for an
  /// in-flight task, returning the lease to [PrepReservation.release] on
  /// completion/failure, or null when the cap (meter spend plus outstanding
  /// reservations) does not allow it (issue #1933).
  PrepReservation? tryReserve(PrepCategory category, int tokens) {
    if (!budget.enabled || tokens < 0) return null;
    if (tokens > 0) {
      final cap = budget.caps[category] ?? 0;
      final used = _effectiveTokensPerTaskType()[category.taskTypeKey] ?? 0;
      if (cap - used < tokens) return null;
    }
    return reservations._reserve(category.taskTypeKey, tokens);
  }

  /// Whether the student has configured quiet hours and [now] falls within
  /// the quiet window. Delegates to [PrepBudget.shouldDeferForQuietHours]
  /// so the [IdleExecutor] can call this single method to decide whether to
  /// defer a task.
  bool shouldDeferForQuietHours(DateTime now) => budget.shouldDeferForQuietHours(now);

  /// Whether preparation is enabled for [subjectId] (per-syllabus opt-in).
  bool isPrepEnabledForSubject(String subjectId) =>
      budget.isPrepEnabledForSubject(subjectId);
}
