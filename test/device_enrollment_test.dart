import 'package:flutter_test/flutter_test.dart';
import 'package:business_accounting_system/device_enrollment.dart';

void main() {
  final now = DateTime.utc(2026, 12, 31, 10);

  DeviceEnrollmentRequest request({
    String deviceId = 'device-1',
    String workspaceId = 'workspace-1',
    String challenge = '482915',
    DateTime? requestedAt,
  }) => DeviceEnrollmentRequest(
    deviceId: deviceId,
    workspaceId: workspaceId,
    challenge: challenge,
    requestedAt: requestedAt ?? now,
  );

  test('request round trips without employee account fields', () {
    final original = request();
    final restored = DeviceEnrollmentRequest.fromJson(original.toJson());
    expect(restored.deviceId, original.deviceId);
    expect(restored.workspaceId, original.workspaceId);
    expect(restored.challenge, original.challenge);
    expect(restored.hasValidIdentity, isTrue);
    expect(restored.toJson().containsKey('username'), isFalse);
    expect(restored.toJson().containsKey('accountId'), isFalse);
  });

  test('rejects missing identity and malformed verification code', () {
    expect(request(deviceId: '').hasValidIdentity, isFalse);
    expect(request(workspaceId: '').hasValidIdentity, isFalse);
    expect(request(challenge: '12345').hasValidChallenge, isFalse);
    expect(request(challenge: '1234567').hasValidChallenge, isFalse);
    expect(request(challenge: '12a456').hasValidChallenge, isFalse);
  });

  test('request expires after two minutes and rejects future timestamps', () {
    expect(request().isFreshAt(now), isTrue);
    expect(
      request(requestedAt: now.subtract(const Duration(minutes: 2)))
          .isFreshAt(now),
      isTrue,
    );
    expect(
      request(requestedAt: now.subtract(const Duration(minutes: 3)))
          .isFreshAt(now),
      isFalse,
    );
    expect(
      request(requestedAt: now.add(const Duration(seconds: 1)))
          .isFreshAt(now),
      isFalse,
    );
  });

  test('approval requires same workspace, verified code and manager approval', () {
    const policy = DeviceEnrollmentPolicy();
    final pending = request();
    bool canApprove({
      String workspace = 'workspace-1',
      bool code = true,
      bool manager = true,
      bool registered = false,
    }) => policy.canApprove(
      request: pending,
      managerWorkspaceId: workspace,
      challengeVerified: code,
      managerConfirmed: manager,
      deviceAlreadyRegistered: registered,
      now: now,
    );

    expect(canApprove(), isTrue);
    expect(canApprove(workspace: 'other-workspace'), isFalse);
    expect(canApprove(code: false), isFalse);
    expect(canApprove(manager: false), isFalse);
    expect(canApprove(registered: true), isFalse);
  });

  test('uses supplied device label or a stable default alias', () {
    expect(request().defaultAlias(3), 'موظف 3');
    final labeled = DeviceEnrollmentRequest(
      deviceId: 'device-1',
      workspaceId: 'workspace-1',
      challenge: '482915',
      requestedAt: now,
      deviceLabel: 'جهاز المستودع',
    );
    expect(labeled.defaultAlias(3), 'جهاز المستودع');
  });
}
