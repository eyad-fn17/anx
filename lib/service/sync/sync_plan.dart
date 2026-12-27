/// What an automatic (two-way) database sync should do.
enum AutoSyncAction { none, upload, ask }

/// Decides from what changed since the last successful sync.
///
/// Each side is compared only with its own earlier value, so clock differences
/// between the device and the server don't matter. An automatic sync never
/// downloads by itself: if the remote changed, the user chooses.
AutoSyncAction planAutoSync({
  required DateTime localModified,
  required DateTime remoteModified,
  required DateTime? lastSyncedLocal,
  required DateTime? lastSyncedRemote,
}) {
  if (lastSyncedRemote == null ||
      lastSyncedRemote.difference(remoteModified).inSeconds.abs() > 5) {
    return AutoSyncAction.ask;
  }
  if (lastSyncedLocal != null &&
      localModified.isAtSameMomentAs(lastSyncedLocal)) {
    return AutoSyncAction.none;
  }
  return AutoSyncAction.upload;
}
