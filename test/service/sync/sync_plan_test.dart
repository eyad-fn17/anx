import 'package:anx_reader/service/sync/sync_plan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final synced = DateTime.utc(2026, 1, 1, 12);
  final later = synced.add(const Duration(minutes: 1));
  final earlier = synced.subtract(const Duration(hours: 1));

  AutoSyncAction plan({
    DateTime? local,
    DateTime? remote,
    DateTime? lastLocal,
    DateTime? lastRemote,
  }) =>
      planAutoSync(
        localModified: local ?? earlier,
        remoteModified: remote ?? synced,
        lastSyncedLocal: lastLocal,
        lastSyncedRemote: lastRemote,
      );

  test('nothing changed: leaves both databases alone', () {
    expect(plan(lastLocal: earlier, lastRemote: synced), AutoSyncAction.none);
  });

  test('local change uploads, even if the device clock is behind', () {
    final changed = earlier.add(const Duration(seconds: 1));
    expect(
      plan(local: changed, lastLocal: earlier, lastRemote: synced),
      AutoSyncAction.upload,
    );
  });

  test('remote change always asks', () {
    expect(
      plan(remote: later, lastLocal: earlier, lastRemote: synced),
      AutoSyncAction.ask,
    );
  });

  test('never synced asks', () {
    expect(plan(), AutoSyncAction.ask);
  });

  test('first run after an app update uploads over its own last sync', () {
    expect(plan(lastRemote: synced), AutoSyncAction.upload);
  });
}
