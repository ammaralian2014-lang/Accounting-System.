# Bluetooth synchronization device test plan

## Implemented in source (not yet device-verified)
- [x] Manager-controlled first-time device approval.
- [x] Per-device random pairing token stored in Android secure storage and checked on reconnect.
- [x] Manager trusted-device list and revocation action.
- [x] First-pair accounting snapshot for syncable sections only; credentials and settings are excluded.
- [x] Snapshot chunking, SHA-256 verification, and local rollback marker for interrupted persistence.
- [x] Explicit confirmation before replacing non-empty local accounting data.
- [x] Conflict review UI with local/remote resolution and a new outbound resolution operation.
- [x] Per-recipient acknowledgements on the manager so one employee's ACK does not suppress delivery to other employees.
- [x] Manager relay of accepted employee operations to the other trusted devices.
- [x] Periodic resend of unacknowledged operations while the app process is active.

## Required physical Android tests
1. Install the same signed APK on a manager phone and two employee phones.
2. Start the manager RFCOMM server and make it discoverable. Scan/connect from employee A; approve on manager; verify initial snapshot and SHA-256 validation.
3. Connect employee B; verify its snapshot reflects manager data and does not replay old outbox operations in a way that rolls back newer state.
4. Create an operation on employee A. Verify manager receives it and employee B receives the relayed operation. Verify A does not see a self-conflict echo.
5. Create an operation on manager and verify both employees receive it independently. Disconnect B before the operation; reconnect B and verify it receives the pending operation even if A already acknowledged it.
6. Revoke A on manager. Verify A cannot send operations, request a snapshot, or acknowledge manager operations after revocation. Verify reconnect requires a new approval.
7. Disconnect during snapshot chunks and during an operation batch; force-close/restart the app and verify no partial snapshot is treated as complete and pending operations resume.
8. Create same-record edits on manager and employee while disconnected. Verify both are retained as a conflict; test keeping local and accepting remote. Test delete-vs-edit.
9. Turn Bluetooth off, move out of range, return, and turn Bluetooth on. Verify reconnection and queue drain while the app process remains active. Verify manager reception auto-restores after the manager signs in again following the idle lock.
10. Record phone models, Android versions, app version, and logs. Run `flutter pub get`, `flutter analyze`, `flutter test`, and signed release build on the pinned Flutter 3.44.0 toolchain.

## Known limitation
The source-editing environment does not provide Flutter/Dart SDK or two physical Android devices. The source checks are not a substitute for compilation and device tests. Android may suspend/kill the app in the background; no foreground service has been implemented, so continuous background sync is not claimed.
