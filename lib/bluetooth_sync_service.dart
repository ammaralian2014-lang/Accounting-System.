import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';

/// RFCOMM transport used by the accounting sync protocol.
/// The application layer is responsible for validating and applying operations
/// and acknowledging operationIds only after durable local persistence.
class BluetoothSyncService {
  BluetoothSyncService({FlutterClassicBluetooth? bluetooth})
    : _bluetooth = bluetooth ?? FlutterClassicBluetooth();

  static const String serviceName = 'BusinessAccountingSync';
  static const String serviceUuid = '7c9e6679-7425-40de-944b-e07fc1f90ae7';

  final FlutterClassicBluetooth _bluetooth;
  BtcServerSocket? _server;
  final Map<String, BtcConnection> _connections = {};
  final Map<String, StreamSubscription<String>> _subscriptions = {};
  final Map<String, StreamSubscription<BtcConnectionState>>
  _stateSubscriptions = {};
  final StreamController<BluetoothSyncEvent> _events =
      StreamController<BluetoothSyncEvent>.broadcast();
  bool _disposed = false;
  Timer? _reconnectTimer;
  String? _preferredPeerAddress;
  bool _reconnectInProgress = false;

  Stream<BluetoothSyncEvent> get events => _events.stream;
  bool get isServerRunning => _server != null;
  int get connectedPeers => _connections.length;

  Future<void> requestPermissions({
    Set<BtcPermission> permissions = const {BtcPermission.connect},
  }) async {
    final status = await _bluetooth.checkPermissions(permissions: permissions);
    if (status == BtcPermissionStatus.granted ||
        status == BtcPermissionStatus.notRequired)
      return;
    final requested = await _bluetooth.requestPermissions(
      permissions: permissions,
    );
    if (requested != BtcPermissionStatus.granted &&
        requested != BtcPermissionStatus.notRequired) {
      throw StateError('لم يتم منح أذونات البلوتوث المطلوبة');
    }
  }

  Future<bool> ensureBluetoothEnabled({
    Set<BtcPermission> permissions = const {BtcPermission.connect},
  }) async {
    await requestPermissions(permissions: permissions);
    if (await _bluetooth.isEnabled()) return true;
    final caps = await _bluetooth.getPlatformCapabilities();
    if (!caps.canEnableBluetooth) return false;
    return _bluetooth.enableBluetooth();
  }

  Future<void> startListening() async {
    if (!await ensureBluetoothEnabled(
      permissions: const {BtcPermission.connect},
    )) {
      throw StateError('يرجى تشغيل البلوتوث من إعدادات الجهاز');
    }
    if (_server != null) return;
    _server = await _bluetooth.startServer(
      serviceName: serviceName,
      uuid: serviceUuid,
      secure: true,
    );
    _server!.connections.listen(
      (connection) => _attach(connection),
      onError: (Object error) =>
          _events.add(BluetoothSyncEvent.error(error.toString())),
    );
    _events.add(const BluetoothSyncEvent.serverStarted());
  }

  Future<void> makeDiscoverable({int seconds = 300}) async {
    await requestPermissions(permissions: const {BtcPermission.advertise});
    final caps = await _bluetooth.getPlatformCapabilities();
    if (caps.canSetDiscoverable) await _bluetooth.setDiscoverable(seconds);
  }

  Future<List<BtcDevice>> discover({
    Duration timeout = const Duration(seconds: 12),
  }) async {
    if (!await ensureBluetoothEnabled(
      permissions: const {BtcPermission.scan, BtcPermission.connect},
    )) {
      throw StateError('يرجى تشغيل البلوتوث من إعدادات الجهاز');
    }
    return _bluetooth.scan(timeout: timeout);
  }

  Future<void> connectTo(String address, {bool enableIfDisabled = true}) async {
    await requestPermissions(permissions: const {BtcPermission.connect});
    if (!await _bluetooth.isEnabled()) {
      if (!enableIfDisabled)
        throw StateError('البلوتوث متوقف؛ شغّله لاستئناف المزامنة');
      final caps = await _bluetooth.getPlatformCapabilities();
      if (!caps.canEnableBluetooth || !await _bluetooth.enableBluetooth()) {
        throw StateError('يرجى تشغيل البلوتوث من إعدادات الجهاز');
      }
    }
    final existing = _connections.values.any(
      (c) => c.address == address && c.isConnected,
    );
    if (existing) return;
    final caps = await _bluetooth.getPlatformCapabilities();
    if (caps.canBondDevices) {
      final paired = await _bluetooth.getPairedDevices();
      if (!paired.any((device) => device.address == address)) {
        final bonded = await _bluetooth.bondDevice(address);
        if (!bonded) throw StateError('تعذر إقران الجهاز عبر البلوتوث');
      }
    }
    final connection = await _bluetooth.connect(
      address: address,
      uuid: serviceUuid,
      secure: true,
      timeout: const Duration(seconds: 20),
    );
    _attach(connection);
  }

  Future<void> rememberPeerAndAutoReconnect(
    String address, {
    required String storageKey,
  }) async {
    _preferredPeerAddress = address;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, address);
    _startReconnectLoop();
  }

  Future<void> resumeAutoReconnect({required String storageKey}) async {
    final prefs = await SharedPreferences.getInstance();
    final address = prefs.getString(storageKey) ?? '';
    if (address.isEmpty) return;
    _preferredPeerAddress = address;
    _startReconnectLoop();
  }

  void _startReconnectLoop() {
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer.periodic(const Duration(seconds: 8), (_) async {
      final address = _preferredPeerAddress;
      if (_disposed ||
          _reconnectInProgress ||
          address == null ||
          address.isEmpty)
        return;
      final connected = _connections.values.any(
        (c) => c.address == address && c.isConnected,
      );
      if (connected) return;
      _reconnectInProgress = true;
      try {
        await connectTo(address, enableIfDisabled: false);
      } catch (_) {
        // Retry on the next interval. Pending accounting operations remain local.
      } finally {
        _reconnectInProgress = false;
      }
    });
  }

  void _attach(BtcConnection connection) {
    if (_disposed) {
      connection.close();
      return;
    }
    // The plugin exposes connection.id as int; normalize it because the
    // service uses String keys for its connection maps and sync events.
    final key = connection.id.toString();
    _connections[key] = connection;
    _events.add(BluetoothSyncEvent.connected(key, connection.address));
    _subscriptions.remove(key)?.cancel();
    _subscriptions[key] = connection.input.lines().listen(
      (line) {
        try {
          final decoded = jsonDecode(line);
          if (decoded is Map<String, dynamic>) {
            _events.add(
              BluetoothSyncEvent.message(
                key,
                connection.address,
                Map<String, dynamic>.from(decoded),
              ),
            );
          }
        } catch (error) {
          _events.add(
            BluetoothSyncEvent.error('رسالة مزامنة غير صالحة: $error'),
          );
        }
      },
      onError: (Object error) => _events.add(
        BluetoothSyncEvent.error('انقطع تدفق بيانات البلوتوث: $error'),
      ),
      onDone: () => _removeConnection(key),
    );
    _stateSubscriptions.remove(key)?.cancel();
    _stateSubscriptions[key] = connection.stateStream.listen(
      (state) {
        if (state == BtcConnectionState.disconnected) _removeConnection(key);
      },
      onError: (Object error) {
        _events.add(
          BluetoothSyncEvent.error('تعذر متابعة حالة الاتصال: $error'),
        );
        _removeConnection(key);
      },
    );
  }

  /// Returns the remote Bluetooth address bound to this live connection.
  String? addressFor(String connectionId) =>
      _connections[connectionId]?.address;

  Future<void> send(String connectionId, Map<String, dynamic> message) async {
    final connection = _connections[connectionId];
    if (connection == null || !connection.isConnected) {
      throw StateError('اتصال البلوتوث غير متاح');
    }
    await connection.output.writeLine(jsonEncode(message));
  }

  Future<void> broadcast(Map<String, dynamic> message) async {
    final failed = <String>[];
    for (final entry in _connections.entries.toList()) {
      try {
        await send(entry.key, message);
      } catch (_) {
        failed.add(entry.key);
      }
    }
    for (final key in failed) {
      _removeConnection(key);
    }
  }

  Future<void> disconnect(String connectionId) async {
    final connection = _connections[connectionId];
    if (connection == null) return;
    try {
      await connection.finish();
    } finally {
      connection.dispose();
      _removeConnection(connectionId);
    }
  }

  void _removeConnection(String key) {
    _subscriptions.remove(key)?.cancel();
    _stateSubscriptions.remove(key)?.cancel();
    final connection = _connections.remove(key);
    if (connection != null) {
      _events.add(BluetoothSyncEvent.disconnected(key, connection.address));
    }
  }

  Future<void> stopListening() async {
    final server = _server;
    _server = null;
    if (server != null) await server.close();
    _events.add(const BluetoothSyncEvent.serverStopped());
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _reconnectTimer?.cancel();
    await stopListening();
    for (final key in _connections.keys.toList()) {
      final connection = _connections.remove(key);
      try {
        await connection?.close();
        connection?.dispose();
      } catch (_) {}
    }
    for (final subscription in _subscriptions.values) {
      await subscription.cancel();
    }
    for (final subscription in _stateSubscriptions.values) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    _stateSubscriptions.clear();
    await _events.close();
  }
}

@immutable
class BluetoothSyncEvent {
  const BluetoothSyncEvent._(
    this.type, {
    this.connectionId,
    this.address,
    this.payload,
    this.messageText,
  });

  const BluetoothSyncEvent.serverStarted() : this._('serverStarted');
  const BluetoothSyncEvent.serverStopped() : this._('serverStopped');
  const BluetoothSyncEvent.connected(String id, String address)
    : this._('connected', connectionId: id, address: address);
  const BluetoothSyncEvent.disconnected(String id, String address)
    : this._('disconnected', connectionId: id, address: address);
  const BluetoothSyncEvent.message(
    String id,
    String address,
    Map<String, dynamic> payload,
  ) : this._('message', connectionId: id, address: address, payload: payload);
  const BluetoothSyncEvent.error(String text)
    : this._('error', messageText: text);

  final String type;
  final String? connectionId;
  final String? address;
  final Map<String, dynamic>? payload;
  final String? messageText;
}
