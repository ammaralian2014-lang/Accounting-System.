/// Account-free device enrollment primitives.
///
/// A worker joins a workspace as a physical device. No employee username,
/// password, or account ID is part of this request. The manager still has to
/// approve the request after the one-time verification challenge is confirmed.
class DeviceEnrollmentRequest {
  const DeviceEnrollmentRequest({
    required this.deviceId,
    required this.workspaceId,
    required this.challenge,
    required this.requestedAt,
    this.deviceLabel = '',
    this.protocolVersion = 2,
  });

  final String deviceId;
  final String workspaceId;
  final String challenge;
  final DateTime requestedAt;
  final String deviceLabel;
  final int protocolVersion;

  bool get hasValidIdentity =>
      deviceId.trim().isNotEmpty &&
      workspaceId.trim().isNotEmpty &&
      protocolVersion >= 2;

  bool get hasValidChallenge =>
      RegExp(r'^\d{6}$').hasMatch(challenge.trim());

  bool isFreshAt(DateTime now, {Duration validity = const Duration(minutes: 2)}) {
    final age = now.toUtc().difference(requestedAt.toUtc());
    return age >= Duration.zero && age <= validity;
  }

  String defaultAlias(int workerNumber) {
    final supplied = deviceLabel.trim();
    return supplied.isNotEmpty ? supplied : 'موظف $workerNumber';
  }

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'workspaceId': workspaceId,
        'challenge': challenge,
        'requestedAt': requestedAt.toUtc().toIso8601String(),
        'deviceLabel': deviceLabel,
        'protocolVersion': protocolVersion,
      };

  factory DeviceEnrollmentRequest.fromJson(Map<String, dynamic> json) {
    final requestedAt =
        DateTime.tryParse(json['requestedAt']?.toString() ?? '');
    if (requestedAt == null) {
      throw const FormatException('Invalid device enrollment timestamp');
    }
    final request = DeviceEnrollmentRequest(
      deviceId: json['deviceId']?.toString() ?? '',
      workspaceId: json['workspaceId']?.toString() ?? '',
      challenge: json['challenge']?.toString() ?? '',
      requestedAt: requestedAt,
      deviceLabel: json['deviceLabel']?.toString() ?? '',
      protocolVersion:
          int.tryParse(json['protocolVersion']?.toString() ?? '') ?? 0,
    );
    if (!request.hasValidIdentity || !request.hasValidChallenge) {
      throw const FormatException('Invalid device enrollment request');
    }
    return request;
  }
}

/// Explicit manager-side approval gate for first-time worker devices.
class DeviceEnrollmentPolicy {
  const DeviceEnrollmentPolicy();

  bool canApprove({
    required DeviceEnrollmentRequest request,
    required String managerWorkspaceId,
    required bool challengeVerified,
    required bool managerConfirmed,
    required bool deviceAlreadyRegistered,
    required DateTime now,
  }) {
    return request.hasValidIdentity &&
        request.hasValidChallenge &&
        request.workspaceId.trim() == managerWorkspaceId.trim() &&
        request.isFreshAt(now) &&
        challengeVerified &&
        managerConfirmed &&
        !deviceAlreadyRegistered;
  }
}
