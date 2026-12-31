import 'package:flutter_test/flutter_test.dart';
import 'package:business_accounting_system/device_identity.dart';

class MemorySecretStore implements DeviceSecretStore {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }
}

void main() {
  test('identity secret is stable for the same workspace and device', () async {
    final store = MemorySecretStore();
    final repository = DeviceIdentityRepository(store);
    final first = await repository.loadOrCreate(
      deviceId: 'device-1',
      workspaceId: 'workspace-a',
    );
    final second = await repository.loadOrCreate(
      deviceId: 'device-1',
      workspaceId: 'workspace-a',
    );
    expect(second.secret, first.secret);
    expect(store.values, hasLength(1));
  });

  test('different workspaces receive isolated secrets', () async {
    final store = MemorySecretStore();
    final repository = DeviceIdentityRepository(store);
    final first = await repository.loadOrCreate(
      deviceId: 'device-1',
      workspaceId: 'workspace-a',
    );
    final second = await repository.loadOrCreate(
      deviceId: 'device-1',
      workspaceId: 'workspace-b',
    );
    expect(second.secret, isNot(first.secret));
    expect(store.values, hasLength(2));
  });

  test('proof is deterministic and bound to the challenge', () async {
    final identity = DeviceIdentity(
      deviceId: 'device-1',
      workspaceId: 'workspace-a',
      secret: 'MDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWY',
    );
    final proof = identity.proofFor('challenge-1');
    expect(proof, identity.proofFor('challenge-1'));
    expect(proof, isNot(identity.proofFor('challenge-2')));
    expect(identity.verifyProof('challenge-1', proof), isTrue);
    expect(identity.verifyProof('challenge-2', proof), isFalse);
    expect(identity.verifyProof('challenge-1', '${proof}0'), isFalse);
  });

  test('approved pairing secret migrates into secure workspace identity', () async {
    final store = MemorySecretStore();
    final repository = DeviceIdentityRepository(store);
    const token = 'MDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWY';
    final identity = await repository.adoptApprovedSecret(
      deviceId: 'device-1',
      workspaceId: 'workspace-a',
      secret: token,
    );
    expect(identity.secret, token);
    expect(store.values, hasLength(1));
  });

  test('migration refuses to overwrite a different device secret', () async {
    final store = MemorySecretStore();
    final repository = DeviceIdentityRepository(store);
    await repository.loadOrCreate(
      deviceId: 'device-1',
      workspaceId: 'workspace-a',
    );
    expect(
      () => repository.adoptApprovedSecret(
        deviceId: 'device-1',
        workspaceId: 'workspace-a',
        secret: 'MDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWY',
      ),
      throwsStateError,
    );
  });

  test('empty identifiers are rejected', () async {
    final repository = DeviceIdentityRepository(MemorySecretStore());
    expect(
      () => repository.loadOrCreate(deviceId: '', workspaceId: 'workspace-a'),
      throwsArgumentError,
    );
  });

  test('invalid stored secrets are rejected', () async {
    final store = MemorySecretStore()
      ..values['workspace_device_secret_v1_workspace-a_device-1'] = 'bad';
    final repository = DeviceIdentityRepository(store);
    expect(
      () => repository.loadOrCreate(
        deviceId: 'device-1',
        workspaceId: 'workspace-a',
      ),
      throwsFormatException,
    );
  });
}
