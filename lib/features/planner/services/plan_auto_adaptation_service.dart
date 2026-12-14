import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';

/// Kind of plan change an auto-proposal suggests.
///
/// The proposal never mutates the plan itself — it only describes what
/// [PlannerService]-level primitive (`redistribute`, `regenerate`, `extend`)
/// the student could confirm. Execution stays behind [ConfirmationGate].
enum PlanAutoProposalKind {
  redistribute,
  regenerate,
  extend,
}

/// A missed-workload auto-proposal derived from adherence signals.
///
/// Generated from [AdherenceDeviation] + missed-lesson counts. The plan is
/// untouched until the student explicitly confirms via [ConfirmationGate]
/// (vision §4.1: adjustment proposals — never silent commits).
class PlanAutoProposal {
  final PlanAutoProposalKind kind;

  /// Minutes of missed workload the proposal would redistribute.
  final int missedMinutes;

  /// Days of absence the proposal accounts for.
  final int missedDays;

  /// Strategy string forwarded to the underlying primitive
  /// (e.g. `days:3`, `all`, `extend:3`, `regenerate`).
  final String strategy;

  /// Machine-readable reason code (`absence`, `lowAdherence`, `missedWorkload`).
  /// User-facing copy is resolved in the widget via existing l10n keys so the
  /// service stays locale-independent.
  final String reasonCode;

  const PlanAutoProposal({
    required this.kind,
    required this.missedMinutes,
    required this.missedDays,
    required this.strategy,
    required this.reasonCode,
  });

  /// Exact arguments bound to the [ConfirmationGate] token. The token is
  /// single-use and argument-bound: an edited proposal cannot be applied with
  /// an earlier token.
  Map<String, dynamic> get gateArgs => {
        'kind': kind.name,
        'missedMinutes': missedMinutes,
        'missedDays': missedDays,
        'strategy': strategy,
      };

  /// Fingerprint used to de-duplicate dismissals within a session.
  String get fingerprint => ConfirmationGate.fingerprint(gateArgs);
}

/// Generates missed-workload auto-proposals from adherence signals and gates
/// them behind [ConfirmationGate].
///
/// Reuses the existing plan primitives conceptually (`regenerateFromAdherence`
/// / `redistribute` / `extend`) without calling them: this service only
/// proposes. The caller (e.g. `PlannerNotifier` via the widget) executes the
/// matching primitive after [confirmProposal] succeeds, so no plan mutation
/// can happen silently.
class PlanAutoAdaptationService {
  static final Logger _logger =
      const Logger('PlanAutoAdaptationService');

  final ConfirmationGate _gate;
  final Clock _clock;

  /// Fingerprint → staged token. Staging is idempotent within a session so
  /// rebuilding the proposal on every provider evaluation does not grow the
  /// gate store without bound (the gate itself caps at `maxPending`).
  final Map<String, String> _stagedTokens = {};

  PlanAutoAdaptationService({ConfirmationGate? gate, Clock? clock})
      : _gate = gate ?? ConfirmationGate(),
        _clock = clock ?? SystemClock();

  /// Builds the auto-proposal for the current adherence snapshot, or `null`
  /// when there is no actionable drift.
  ///
  /// Decision order mirrors the manual catch-up flow (`CatchUpSheet`):
  /// absence first, then low-adherence regeneration, then plain missed
  /// workload. All inputs are clamped to non-negative values.
  Future<Result<PlanAutoProposal?>> buildProposal({
    AdherenceDeviation? deviation,
    int missedMinutes = 0,
    int missedLessonsCount = 0,
    int? daysSinceLastActivity,
  }) async {
    try {
      final safeMissedMinutes = missedMinutes < 0 ? 0 : missedMinutes;
      final safeMissedCount =
          missedLessonsCount < 0 ? 0 : missedLessonsCount;
      final absenceDays = daysSinceLastActivity ??
          (deviation is AbsenceDeviation
              ? deviation.daysSinceLastActivity
              : 0);
      final safeAbsenceDays = absenceDays < 0 ? 0 : absenceDays;

      // Touch the clock so DST-sensitive callers share the same "today"
      // anchor (calendar-day semantics, not elapsed 24h periods).
      _clock.now();

      if (safeAbsenceDays >= 3) {
        if (safeAbsenceDays >= 7 || safeMissedMinutes <= 0) {
          return Result.success(PlanAutoProposal(
            kind: PlanAutoProposalKind.extend,
            missedMinutes: safeMissedMinutes,
            missedDays: safeAbsenceDays,
            strategy: 'extend:$safeAbsenceDays',
            reasonCode: 'absence',
          ));
        }
        return Result.success(PlanAutoProposal(
          kind: PlanAutoProposalKind.redistribute,
          missedMinutes: safeMissedMinutes,
          missedDays: safeAbsenceDays,
          strategy: 'all',
          reasonCode: 'absence',
        ));
      }

      if (deviation != null && deviation.requiresRegeneration) {
        return Result.success(PlanAutoProposal(
          kind: PlanAutoProposalKind.regenerate,
          missedMinutes: safeMissedMinutes,
          missedDays: safeAbsenceDays,
          strategy: 'regenerate',
          reasonCode: 'lowAdherence',
        ));
      }

      if (safeMissedCount > 0 || safeMissedMinutes > 0) {
        return Result.success(PlanAutoProposal(
          kind: PlanAutoProposalKind.redistribute,
          missedMinutes: safeMissedMinutes,
          missedDays: safeAbsenceDays,
          strategy: 'days:3',
          reasonCode: 'missedWorkload',
        ));
      }

      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to build auto-adaptation proposal', e);
      return Result.failure(
        'PlanAutoAdaptationService.buildProposal: $e',
      );
    }
  }

  /// Stages [proposal] behind the [ConfirmationGate] and returns the
  /// single-use token. Idempotent for identical proposals so repeated UI
  /// rebuilds reuse the pending token instead of minting new ones.
  Future<Result<String>> stageProposal(PlanAutoProposal proposal) async {
    try {
      final fingerprint = proposal.fingerprint;
      final existing = _stagedTokens[fingerprint];
      if (existing != null) return Result.success(existing);
      final token = _gate.propose(proposal.gateArgs);
      _stagedTokens[fingerprint] = token;
      // Bound the cache the same way the gate bounds its store.
      while (_stagedTokens.length > 32) {
        _stagedTokens.remove(_stagedTokens.keys.first);
      }
      return Result.success(token);
    } catch (e) {
      _logger.w('Failed to stage auto-adaptation proposal', e);
      return Result.failure(
        'PlanAutoAdaptationService.stageProposal: $e',
      );
    }
  }

  /// Consumes [token] for [proposal]. Returns `true` only when the token is
  /// known, unexpired, unused, and bound to the exact proposal arguments.
  /// A `false` result is an expected rejection (unknown/edited/expired
  /// token), not an error — the caller must not mutate the plan.
  Future<Result<bool>> confirmProposal(
    String token,
    PlanAutoProposal proposal,
  ) async {
    try {
      final consumed = _gate.consume(token, proposal.gateArgs);
      if (consumed) _stagedTokens.remove(proposal.fingerprint);
      if (!consumed) {
        _logger.w('Auto-adaptation confirmation rejected (token mismatch)');
      }
      return Result.success(consumed);
    } catch (e) {
      _logger.w('Failed to confirm auto-adaptation proposal', e);
      return Result.failure(
        'PlanAutoAdaptationService.confirmProposal: $e',
      );
    }
  }
}
