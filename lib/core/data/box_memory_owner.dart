/// A service that mirrors one or more Hive boxes in memory and persists by
/// rewriting the whole box from that in-memory mirror.
///
/// Such a service is the owner of its boxes' in-memory state: an external
/// mutation of the box (sign-out clear, backup restore) that does not go
/// through the owner leaves it stale, and the next save resurrects cleared
/// records or overwrites restored ones (#3773). [DataBackupService] consults
/// owners through [runWithBoxQuiesced] so its clear/restore runs between the
/// owner's saves and the owner reloads afterwards.
abstract interface class BoxMemoryOwner {
  /// Names of the boxes this owner keeps mirrored in memory.
  Set<String> get ownedBoxNames;

  /// Runs [action] (an external mutation of this owner's boxes) after the
  /// owner's already-queued saves have finished, then reloads the in-memory
  /// mirror from the boxes.
  ///
  /// Saves queued while [action] runs execute afterwards against the reloaded
  /// state, so they cannot write pre-mutation state back into the boxes.
  Future<T> runWithBoxQuiesced<T>(Future<T> Function() action);
}
