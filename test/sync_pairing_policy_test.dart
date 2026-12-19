import 'package:flutter_test/flutter_test.dart';
import 'package:business_accounting_system/sync_pairing_policy.dart';

void main() {
  group('SyncPairingPolicy verification code', () {
    test('accepts exactly six digits', () {
      expect(SyncPairingPolicy.isSixDigitCode('123456'), isTrue);
      expect(SyncPairingPolicy.isSixDigitCode('12345'), isFalse);
      expect(SyncPairingPolicy.isSixDigitCode('1234567'), isFalse);
      expect(SyncPairingPolicy.isSixDigitCode('12a456'), isFalse);
      expect(SyncPairingPolicy.isSixDigitCode(null), isFalse);
    });

    test('matches only the active six-digit challenge', () {
      expect(
        SyncPairingPolicy.matchesVerificationCode('123456', '123456'),
        isTrue,
      );
      expect(
        SyncPairingPolicy.matchesVerificationCode('123456', ' 123456 '),
        isTrue,
      );
      expect(
        SyncPairingPolicy.matchesVerificationCode('123456', '123457'),
        isFalse,
      );
      expect(
        SyncPairingPolicy.matchesVerificationCode(null, '123456'),
        isFalse,
      );
      expect(
        SyncPairingPolicy.matchesVerificationCode('expired', 'expired'),
        isFalse,
      );
    });
  });

  group('SyncPairingPolicy pending pairing cancellation', () {
    test('requires the same live device ID and Bluetooth address', () {
      bool valid({String? deviceId = 'device-1', String? address = 'AA:BB'}) =>
          SyncPairingPolicy.isPendingPairingStillValid(
            expectedDeviceId: 'device-1',
            activeDeviceId: deviceId,
            expectedAddress: 'AA:BB',
            activeAddress: address,
          );

      expect(valid(), isTrue);
      expect(valid(deviceId: null), isFalse);
      expect(valid(deviceId: 'other-device'), isFalse);
      expect(valid(address: null), isFalse);
      expect(valid(address: 'CC:DD'), isFalse);
    });
  });

  group('SyncPairingPolicy authorization', () {
    test(
      'accepts trusted reconnect only with matching manager, workspace and token',
      () {
        expect(
          SyncPairingPolicy.isTrustedReconnect(
            expectedManager: 'owner',
            expectedWorkspace: 'shop-1',
            respondingManager: 'OWNER',
            respondingWorkspace: 'shop-1',
            savedPairingToken: 'secret-token',
            suppliedPairingToken: 'secret-token',
          ),
          isTrue,
        );
        expect(
          SyncPairingPolicy.isTrustedReconnect(
            expectedManager: 'owner',
            expectedWorkspace: 'shop-1',
            respondingManager: 'owner',
            respondingWorkspace: 'shop-2',
            savedPairingToken: 'secret-token',
            suppliedPairingToken: 'secret-token',
          ),
          isFalse,
        );
        expect(
          SyncPairingPolicy.isTrustedReconnect(
            expectedManager: 'owner',
            expectedWorkspace: 'shop-1',
            respondingManager: 'owner',
            respondingWorkspace: 'shop-1',
            savedPairingToken: 'secret-token',
            suppliedPairingToken: 'wrong-token',
          ),
          isFalse,
        );
        expect(
          SyncPairingPolicy.isTrustedReconnect(
            expectedManager: 'owner',
            expectedWorkspace: 'shop-1',
            respondingManager: 'owner',
            respondingWorkspace: 'shop-1',
            savedPairingToken: null,
            suppliedPairingToken: 'secret-token',
          ),
          isFalse,
        );
      },
    );

    test(
      'requires this connection to complete the first-pairing challenge',
      () {
        expect(
          SyncPairingPolicy.isFirstPairingAfterChallenge(
            verifiedThisConnection: true,
            expectedManager: '',
            expectedWorkspace: '',
            respondingManager: 'owner',
            respondingWorkspace: 'shop-1',
          ),
          isTrue,
        );
        expect(
          SyncPairingPolicy.isFirstPairingAfterChallenge(
            verifiedThisConnection: false,
            expectedManager: '',
            expectedWorkspace: '',
            respondingManager: 'owner',
            respondingWorkspace: 'shop-1',
          ),
          isFalse,
        );
        expect(
          SyncPairingPolicy.isFirstPairingAfterChallenge(
            verifiedThisConnection: true,
            expectedManager: 'owner',
            expectedWorkspace: 'shop-1',
            respondingManager: 'attacker',
            respondingWorkspace: 'shop-1',
          ),
          isFalse,
        );
      },
    );

    test(
      'rejects approved authorization without a valid employee proof path',
      () {
        bool allowed({
          String role = 'employee',
          String token = 'token',
          bool trusted = false,
          bool challenged = false,
        }) => SyncPairingPolicy.acceptsApprovedAuthorization(
          role: role,
          respondingManager: 'owner',
          respondingWorkspace: 'shop-1',
          suppliedPairingToken: token,
          trustedReconnect: trusted,
          firstPairingAfterChallenge: challenged,
        );
        expect(allowed(trusted: true), isTrue);
        expect(allowed(challenged: true), isTrue);
        expect(allowed(), isFalse);
        expect(allowed(role: 'manager', trusted: true), isFalse);
        expect(allowed(token: '', challenged: true), isFalse);
      },
    );
  });
}
