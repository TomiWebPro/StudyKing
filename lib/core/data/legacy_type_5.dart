/// Historic on-disk union for Hive typeId 5.
///
/// TypeId 5 originally belonged to the legacy `ProfileData` model stored
/// in the `profile` box. It was later reused for `PendingActionModel`
/// stored in the `pending_actions` box, so frames already on disk under
/// id 5 may be either shape depending on which box holds them.
/// `PendingActionModel` is now written under the fresh typeId 46 and
/// `UserProfile` under typeId 10; this interface only lets the compat
/// adapter registered for id 5 decode both legacy shapes (see
/// `LegacyType5Adapter` in `hive_type_ids.dart`).
abstract interface class LegacyType5 {}
