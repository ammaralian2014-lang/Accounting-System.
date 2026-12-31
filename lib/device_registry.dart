/// Device-centric workspace registry models.
///
/// These models deliberately contain no login username or password. A device's
/// stable ID is its identity; its alias is only a display label. Authentication
/// of a remote device must still be performed by the Bluetooth pairing layer.
class WorkspaceDevice {
  const WorkspaceDevice({
    required this.deviceId,
    required this.alias,
    required this.role,
    required this.permissions,
    required this.active,
    required this.createdAt,
    this.lastSeenAt,
    this.lastSyncAt,
  });

  final String deviceId;
  final String alias;
  final String role; // 'server' or 'worker'
  final Set<int> permissions;
  final bool active;
  final DateTime createdAt;
  final DateTime? lastSeenAt;
  final DateTime? lastSyncAt;

  WorkspaceDevice copyWith({
    String? alias,
    Set<int>? permissions,
    bool? active,
    DateTime? lastSeenAt,
    DateTime? lastSyncAt,
  }) => WorkspaceDevice(
    deviceId: deviceId,
    alias: alias ?? this.alias,
    role: role,
    permissions: permissions ?? this.permissions,
    active: active ?? this.active,
    createdAt: createdAt,
    lastSeenAt: lastSeenAt ?? this.lastSeenAt,
    lastSyncAt: lastSyncAt ?? this.lastSyncAt,
  );

  Map<String, dynamic> toJson() => {
    'deviceId': deviceId,
    'alias': alias,
    'role': role,
    'permissions': permissions.toList()..sort(),
    'active': active,
    'createdAt': createdAt.toUtc().toIso8601String(),
    if (lastSeenAt != null) 'lastSeenAt': lastSeenAt!.toUtc().toIso8601String(),
    if (lastSyncAt != null) 'lastSyncAt': lastSyncAt!.toUtc().toIso8601String(),
  };

  factory WorkspaceDevice.fromJson(Map<String, dynamic> json) {
    final id = json['deviceId']?.toString().trim() ?? '';
    final alias = json['alias']?.toString().trim() ?? '';
    final role = json['role']?.toString() ?? '';
    final createdAt = DateTime.tryParse(json['createdAt']?.toString() ?? '');
    if (id.isEmpty || alias.isEmpty ||
        (role != 'server' && role != 'worker') || createdAt == null) {
      throw const FormatException('Invalid workspace device record');
    }
    final rawPermissions = json['permissions'];
    final permissions = rawPermissions is List
        ? rawPermissions.map((value) => int.tryParse(value.toString()))
            .whereType<int>().toSet()
        : <int>{};
    DateTime? parseOptionalDate(dynamic value) =>
        value == null ? null : DateTime.tryParse(value.toString());
    return WorkspaceDevice(
      deviceId: id,
      alias: alias,
      role: role,
      permissions: permissions,
      active: json['active'] != false,
      createdAt: createdAt,
      lastSeenAt: parseOptionalDate(json['lastSeenAt']),
      lastSyncAt: parseOptionalDate(json['lastSyncAt']),
    );
  }
}

/// Pure registry operations used by the manager's local workspace store.
class WorkspaceDeviceRegistry {
  WorkspaceDeviceRegistry(Iterable<WorkspaceDevice> devices)
      : _devices = {for (final device in devices) device.deviceId: device};

  final Map<String, WorkspaceDevice> _devices;

  List<WorkspaceDevice> get devices =>
      List<WorkspaceDevice>.unmodifiable(_devices.values);

  WorkspaceDevice? find(String deviceId) => _devices[deviceId];

  void register(WorkspaceDevice device) {
    if (_devices.containsKey(device.deviceId)) {
      throw StateError('Device ID is already registered');
    }
    _devices[device.deviceId] = device;
  }

  void rename(String deviceId, String alias) {
    final normalized = alias.trim();
    if (normalized.isEmpty) throw ArgumentError.value(alias, 'alias');
    final device = _require(deviceId);
    _devices[deviceId] = device.copyWith(alias: normalized);
  }

  void setPermissions(String deviceId, Set<int> permissions) {
    final device = _require(deviceId);
    _devices[deviceId] = device.copyWith(permissions: permissions);
  }

  void revoke(String deviceId) {
    final device = _require(deviceId);
    if (device.role == 'server') {
      throw StateError('The primary device cannot be revoked');
    }
    _devices[deviceId] = device.copyWith(active: false);
  }

  WorkspaceDevice _require(String deviceId) =>
      _devices[deviceId] ?? (throw StateError('Unknown device ID'));
}
