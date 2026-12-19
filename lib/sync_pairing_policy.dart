/// Pure validation rules for the Bluetooth employee-pairing handshake.
/// Kept independent from Flutter widgets and device APIs so the security
/// decisions can be exercised by automated unit tests.
class SyncPairingPolicy {
  const SyncPairingPolicy._();

  static bool isSixDigitCode(String? value) =>
      value != null && RegExp(r'^\d{6}.hasMatch(value.trim());

  static bool matchesVerificationCode(String? expected, String? supplied) =>
      isSixDigitCode(expected) && supplied?.trim() == expected;

  static bool isTrustedReconnect({
    required String expectedManager,
    required String expectedWorkspace,
    required String respondingManager,
    required String respondingWorkspace,
    required String? savedPairingToken,
    required String suppliedPairingToken,
  }) =>
      expectedManager.trim().isNotEmpty &&
      expectedWorkspace.trim().isNotEmpty &&
      respondingManager.trim().toLowerCase() ==
          expectedManager.trim().toLowerCase() &&
      respondingWorkspace.trim() == expectedWorkspace.trim() &&
      savedPairingToken != null &&
      savedPairingToken.isNotEmpty &&
      suppliedPairingToken == savedPairingToken;

  static bool isFirstPairingAfterChallenge({
    required bool verifiedThisConnection,
    required String expectedManager,
    required String expectedWorkspace,
    required String respondingManager,
    required String respondingWorkspace,
  }) =>
      verifiedThisConnection &&
      (expectedManager.trim().isEmpty ||
          respondingManager.trim().toLowerCase() ==
              expectedManager.trim().toLowerCase()) &&
      (expectedWorkspace.trim().isEmpty ||
          respondingWorkspace.trim() == expectedWorkspace.trim());

  static bool acceptsApprovedAuthorization({
    required String role,
    required String respondingManager,
    required String respondingWorkspace,
    required String suppliedPairingToken,
    required bool trustedReconnect,
    required bool firstPairingAfterChallenge,
  }) =>
      role == 'employee' &&
      respondingManager.trim().isNotEmpty &&
      respondingWorkspace.trim().isNotEmpty &&
      suppliedPairingToken.isNotEmpty &&
      (trustedReconnect || firstPairingAfterChallenge);
}
).hasMatch(value.trim());

  static bool matchesVerificationCode(String? expected, String? supplied) =>
      isSixDigitCode(expected) && supplied?.trim() == expected;

  static bool isTrustedReconnect({
    required String expectedManager,
    required String expectedWorkspace,
    required String respondingManager,
    required String respondingWorkspace,
    required String? savedPairingToken,
    required String suppliedPairingToken,
  }) =>
      expectedManager.trim().isNotEmpty &&
      expectedWorkspace.trim().isNotEmpty &&
      respondingManager.trim().toLowerCase() ==
          expectedManager.trim().toLowerCase() &&
      respondingWorkspace.trim() == expectedWorkspace.trim() &&
      savedPairingToken != null &&
      savedPairingToken.isNotEmpty &&
      suppliedPairingToken == savedPairingToken;

  static bool isFirstPairingAfterChallenge({
    required bool verifiedThisConnection,
    required String expectedManager,
    required String expectedWorkspace,
    required String respondingManager,
    required String respondingWorkspace,
  }) =>
      verifiedThisConnection &&
      (expectedManager.trim().isEmpty ||
          respondingManager.trim().toLowerCase() ==
              expectedManager.trim().toLowerCase()) &&
      (expectedWorkspace.trim().isEmpty ||
          respondingWorkspace.trim() == expectedWorkspace.trim());

  static bool acceptsApprovedAuthorization({
    required String role,
    required String respondingManager,
    required String respondingWorkspace,
    required String suppliedPairingToken,
    required bool trustedReconnect,
    required bool firstPairingAfterChallenge,
  }) =>
      role == 'employee' &&
      respondingManager.trim().isNotEmpty &&
      respondingWorkspace.trim().isNotEmpty &&
      suppliedPairingToken.isNotEmpty &&
      (trustedReconnect || firstPairingAfterChallenge);
}
