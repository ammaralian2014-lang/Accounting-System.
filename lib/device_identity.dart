import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class DeviceSecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class FlutterDeviceSecretStore implements DeviceSecretStore {
  FlutterDeviceSecretStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
}

/// Local cryptographic identity for a physical device.
/// Approved pairing material is kept in Android secure storage and is not
/// transmitted again as part of later identity proofs.
class DeviceIdentity {
  DeviceIdentity({
    required this.deviceId,
    required this.workspaceId,
    required this.secret,
  });

  final String deviceId;
  final String workspaceId;
  final String secret;

  static List<int> _decodeSecret(String value) {
    final normalized = value + ('=' * ((4 - value.length % 4) % 4));
    return base64Url.decode(normalized);
  }

  String proofFor(String challenge) {
    if (challenge.trim().isEmpty) {
      throw ArgumentError.value(challenge, 'challenge');
    }
    final key = _decodeSecret(secret);
    final message = utf8.encode('$workspaceId|$deviceId|$challenge');
    return Hmac(sha256, key).convert(message).toString();
  }

  /// Compares a received proof without exiting on the first mismatching byte.
  bool verifyProof(String challenge, String suppliedProof) {
    if (suppliedProof.length != 64) return false;
    final expected = proofFor(challenge);
    var difference = 0;
    for (var i = 0; i < expected.length; i++) {
      difference |= expected.codeUnitAt(i) ^ suppliedProof.codeUnitAt(i);
    }
    return difference == 0;
  }
}

class DeviceIdentityRepository {
  DeviceIdentityRepository(this._store);

  final DeviceSecretStore _store;

  String _key(String workspaceId, String deviceId) =>
      'workspace_device_secret_v1_${Uri.encodeComponent(workspaceId)}_${Uri.encodeComponent(deviceId)}';

  /// Migrates an already-approved Bluetooth pairing token into the
  /// workspace-scoped device identity slot without changing the token.
  Future<DeviceIdentity> adoptApprovedSecret({
    required String deviceId,
    required String workspaceId,
    required String secret,
  }) async {
    final id = deviceId.trim();
    final workspace = workspaceId.trim();
    if (id.isEmpty || workspace.isEmpty) {
      throw ArgumentError('Device ID and workspace ID are required.');
    }
    try {
      if (DeviceIdentity._decodeSecret(secret).length != 32) {
        throw const FormatException('Invalid pairing secret length.');
      }
    } catch (_) {
      throw const FormatException('Approved pairing secret is invalid.');
    }
    final key = _key(workspace, id);
    final existing = await _store.read(key);
    if (existing != null && existing != secret) {
      throw StateError('A different secure identity is already registered.');
    }
    if (existing == null) {
      await _store.write(key, secret);
      if (await _store.read(key) != secret) {
        throw StateError('Secure device identity migration failed.');
      }
    }
    return DeviceIdentity(deviceId: id, workspaceId: workspace, secret: secret);
  }

  Future<DeviceIdentity> loadOrCreate({
    required String deviceId,
    required String workspaceId,
  }) async {
    final id = deviceId.trim();
    final workspace = workspaceId.trim();
    if (id.isEmpty || workspace.isEmpty) {
      throw ArgumentError('Device ID and workspace ID are required.');
    }
    final key = _key(workspace, id);
    var secret = await _store.read(key);
    if (secret == null || secret.isEmpty) {
      final random = math.Random.secure();
      secret = base64Url
          .encode(List<int>.generate(32, (_) => random.nextInt(256)))
          .replaceAll('=', '');
      await _store.write(key, secret);
      final verified = await _store.read(key);
      if (verified != secret) {
        throw StateError('Secure device identity could not be verified.');
      }
    }
    try {
      if (DeviceIdentity._decodeSecret(secret).length != 32) {
        throw const FormatException('Invalid device secret length.');
      }
    } catch (_) {
      throw const FormatException('Stored device identity is invalid.');
    }
    return DeviceIdentity(
      deviceId: id,
      workspaceId: workspace,
      secret: secret,
    );
  }
}
