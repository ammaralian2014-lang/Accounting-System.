import 'package:flutter_test/flutter_test.dart';
import 'package:business_accounting_system/device_registry.dart';

void main() {
  final createdAt = DateTime.utc(2026, 12, 31);

  WorkspaceDevice device({
    String id = 'android-device-1',
    String alias = 'موظف ١',
    String role = 'worker',
  }) => WorkspaceDevice(
    deviceId: id,
    alias: alias,
    role: role,
    permissions: {1, 6},
    active: true,
    createdAt: createdAt,
  );

  test('device JSON round trip preserves identity and metadata', () {
    final original = device();
    final restored = WorkspaceDevice.fromJson(original.toJson());
    expect(restored.deviceId, original.deviceId);
    expect(restored.alias, original.alias);
    expect(restored.role, original.role);
    expect(restored.permissions, original.permissions);
  });

  test('renaming changes alias but preserves device ID', () {
    final registry = WorkspaceDeviceRegistry([device()]);
    registry.rename('android-device-1', 'موظف المبيعات');
    expect(registry.find('android-device-1')?.alias, 'موظف المبيعات');
    expect(registry.devices.single.deviceId, 'android-device-1');
  });

  test('duplicate device IDs are rejected', () {
    final registry = WorkspaceDeviceRegistry([device()]);
    expect(() => registry.register(device()), throwsStateError);
  });

  test('permissions are maintained per device', () {
    final registry = WorkspaceDeviceRegistry([device()]);
    registry.setPermissions('android-device-1', {6, 7});
    expect(registry.find('android-device-1')?.permissions, {6, 7});
  });

  test('worker can be revoked but primary device cannot', () {
    final registry = WorkspaceDeviceRegistry([
      device(),
      device(id: 'server-1', alias: 'الجهاز الرئيسي', role: 'server'),
    ]);
    registry.revoke('android-device-1');
    expect(registry.find('android-device-1')?.active, isFalse);
    expect(() => registry.revoke('server-1'), throwsStateError);
  });

  test('invalid device records are rejected', () {
    expect(
      () => WorkspaceDevice.fromJson({'deviceId': '', 'alias': 'x'}),
      throwsFormatException,
    );
  });
}
