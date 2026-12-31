import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class TrustedBluetoothDevicesPage extends StatefulWidget {
  const TrustedBluetoothDevicesPage({
    super.key,
    required this.onRevoke,
    required this.storageKey,
    this.registryStorageKey,
    this.onRename,
    this.onPermissionsChanged,
    this.permissionLabels = const <int, String>{},
  });
  final Future<void> Function(String deviceId) onRevoke;
  final String storageKey;
  final String? registryStorageKey;
  final Future<void> Function(String deviceId, String alias)? onRename;
  final Future<void> Function(String deviceId, Set<int> permissions)? onPermissionsChanged;
  final Map<int, String> permissionLabels;

  @override
  State<TrustedBluetoothDevicesPage> createState() =>
      _TrustedBluetoothDevicesPageState();
}

class _TrustedBluetoothDevicesPageState
    extends State<TrustedBluetoothDevicesPage> {
  List<String> _devices = [];
  Map<String, Map<String, dynamic>> _registry = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _devices = prefs.getStringList(widget.storageKey) ?? <String>[];
      _registry = {};
      final records = widget.registryStorageKey == null ? <String>[] : (prefs.getStringList(widget.registryStorageKey!) ?? <String>[]);
      for (final raw in records) { try { final record = Map<String, dynamic>.from(jsonDecode(raw) as Map); final id = record['deviceId']?.toString() ?? ''; if (id.isNotEmpty) _registry[id] = record; } catch (_) {} }
      _loading = false;
    });
  }

  Future<void> _rename(String id) async {
    final controller = TextEditingController(text: _registry[id]?['alias']?.toString() ?? '');
    final alias = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(title: const Text('تغيير اسم الجهاز'), content: TextField(controller: controller, autofocus: true, decoration: const InputDecoration(labelText: 'الاسم المستعار')), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('حفظ'))]));
    controller.dispose();
    if (alias == null || alias.trim().isEmpty || widget.onRename == null) return;
    await widget.onRename!(id, alias.trim());
    await _load();
  }

  Future<void> _editPermissions(String id) async {
    final record = _registry[id];
    if (record == null || record['role'] == 'server' || record['active'] == false || widget.onPermissionsChanged == null) return;
    final raw = record['permissions'];
    final selected = raw is List ? raw.map((value) => int.tryParse(value.toString())).whereType<int>().toSet() : <int>{};
    final result = await showDialog<Set<int>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text('صلاحيات ${record['alias'] ?? 'الجهاز'}'),
          content: SizedBox(width: 360, child: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: widget.permissionLabels.entries.map((entry) => CheckboxListTile(
              dense: true, contentPadding: EdgeInsets.zero, title: Text(entry.value),
              value: selected.contains(entry.key),
              onChanged: (value) => refresh(() { if (value == true) { selected.add(entry.key); } else { selected.remove(entry.key); } }),
            )).toList(),
          ))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, selected), child: const Text('حفظ الصلاحيات')),
          ],
        ),
      ),
    );
    if (result == null) return;
    await widget.onPermissionsChanged!(id, result);
    await _load();
  }

  Future<void> _revoke(String id) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إلغاء الثقة بالجهاز؟'),
        content: const Text(
          'لن يستطيع هذا الجهاز مزامنة البيانات بعد إلغاء اعتماده.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('إلغاء الاعتماد'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await widget.onRevoke(id);
    await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('الأجهزة الموثوقة')),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _devices.isEmpty
        ? const Center(child: Text('لا توجد أجهزة معتمدة حتى الآن.'))
        : ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: _devices.length,
            separatorBuilder: (_, __) => const Divider(),
            itemBuilder: (_, i) => ListTile(
              leading: const Icon(Icons.verified_user, color: Colors.green),
              title: Text(_registry[_devices[i]]?['alias']?.toString() ?? 'جهاز ${i + 1}'),
              subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SelectableText(_devices[i]), Text('الصلاحيات: ${(_registry[_devices[i]]?['permissions'] as List?)?.length ?? 0}'), if (_registry[_devices[i]]?['lastSeenAt'] != null) Text('آخر ظهور: ${_registry[_devices[i]]!['lastSeenAt']}'), if (_registry[_devices[i]]?['lastSyncAt'] != null) Text('آخر مزامنة: ${_registry[_devices[i]]!['lastSyncAt']}')]),
              trailing: Wrap(spacing: 0, children: [
                IconButton(tooltip: 'تغيير الاسم', icon: const Icon(Icons.edit_outlined), onPressed: widget.onRename == null ? null : () => _rename(_devices[i])),
                IconButton(tooltip: 'الصلاحيات', icon: const Icon(Icons.tune), onPressed: widget.onPermissionsChanged == null || _registry[_devices[i]]?['role'] == 'server' ? null : () => _editPermissions(_devices[i])),
                IconButton(tooltip: 'إلغاء الاعتماد', icon: const Icon(Icons.remove_circle_outline), onPressed: () => _revoke(_devices[i]))
              ]),
            ),
          ),
  );
}

typedef ConflictResolver =
    Future<void> Function(
      Map<String, dynamic> conflict, {
      required bool useRemote,
    });

class SyncConflictReviewPage extends StatefulWidget {
  const SyncConflictReviewPage({
    super.key,
    required this.conflicts,
    required this.onResolve,
  });
  final List<Map<String, dynamic>> conflicts;
  final ConflictResolver onResolve;

  @override
  State<SyncConflictReviewPage> createState() => _SyncConflictReviewPageState();
}

class _SyncConflictReviewPageState extends State<SyncConflictReviewPage> {
  @override
  Widget build(BuildContext context) {
    final unresolved = widget.conflicts
        .where((c) => c['status'] == 'unresolved')
        .toList()
        .reversed
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('مراجعة تعارضات المزامنة')),
      body: unresolved.isEmpty
          ? const Center(child: Text('لا توجد تعارضات بحاجة إلى حل.'))
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: unresolved.length,
              itemBuilder: (context, index) {
                final conflict = unresolved[index];
                final remote = conflict['remoteOperation'] is Map
                    ? Map<String, dynamic>.from(
                        conflict['remoteOperation'] as Map,
                      )
                    : <String, dynamic>{};
                final localAction = remote['action'] == 'delete'
                    ? 'حذف'
                    : 'تعديل';
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'القسم: ${conflict['section'] ?? ''}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text('معرّف السجل: ${conflict['recordId'] ?? ''}'),
                        Text('التغيير القادم من الجهاز الآخر: $localAction'),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: () async {
                                await widget.onResolve(
                                  conflict,
                                  useRemote: false,
                                );
                                if (mounted) setState(() {});
                              },
                              child: const Text('الاحتفاظ بنسختي'),
                            ),
                            FilledButton(
                              onPressed: () async {
                                await widget.onResolve(
                                  conflict,
                                  useRemote: true,
                                );
                                if (mounted) setState(() {});
                              },
                              child: const Text('اعتماد نسخة الجهاز الآخر'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
