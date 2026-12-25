import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';
import 'bluetooth_sync_service.dart';

class BluetoothSyncPage extends StatefulWidget {
  const BluetoothSyncPage({
    super.key,
    required this.service,
    required this.isManager,
    required this.peerAddressKey,
    required this.managerServerEnabledKey,
    required this.onSyncNow,
    required this.lastSyncAtKey,
  });
  final BluetoothSyncService service;
  final bool isManager;
  final String peerAddressKey;
  final String managerServerEnabledKey;
  final Future<String> Function() onSyncNow;
  final String lastSyncAtKey;

  @override
  State<BluetoothSyncPage> createState() => _BluetoothSyncPageState();
}

class _BluetoothSyncPageState extends State<BluetoothSyncPage> {
  StreamSubscription<BluetoothSyncEvent>? _events;
  final List<BtcDevice> _devices = [];
  final List<String> _messages = [];
  bool _scanning = false;
  bool _busy = false;
  bool _listening = false;
  bool _syncingNow = false;
  String? _lastSuccessfulSync;
  int _connections = 0;

  @override
  void initState() {
    super.initState();
    _listening = widget.service.isServerRunning;
    _connections = widget.service.connectedPeers;
    _loadLastSuccessfulSync();
    if (!widget.isManager)
      widget.service.resumeAutoReconnect(storageKey: widget.peerAddressKey);
    _events = widget.service.events.listen((event) {
      if (!mounted) return;
      setState(() {
        if (event.type == 'serverStarted') _listening = true;
        if (event.type == 'serverStopped') _listening = false;
        if (event.type == 'connected') {
          _connections++;
          _messages.insert(0, 'تم الاتصال بالجهاز ${event.address ?? ''}');
        }
        if (event.type == 'disconnected') {
          _connections = (_connections - 1).clamp(0, 1000).toInt();
          _messages.insert(0, 'انقطع الاتصال بالجهاز ${event.address ?? ''}');
        }
        if (event.type == 'error')
          _messages.insert(0, event.messageText ?? 'حدث خطأ');
        if (_messages.length > 30) _messages.removeLast();
      });
    });
  }

  @override
  void dispose() {
    _events?.cancel();
    super.dispose();
  }

  Future<void> _startServer() async {
    setState(() => _busy = true);
    try {
      await widget.service.startListening();
      await widget.service.makeDiscoverable();
      final prefs = await SharedPreferences.getInstance();
      if (widget.isManager)
        await prefs.setBool(widget.managerServerEnabledKey, true);
      if (mounted) setState(() => _listening = true);
    } catch (e) {
      _show('تعذر تشغيل استقبال المزامنة: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() async {
    setState(() {
      _scanning = true;
      _devices.clear();
    });
    try {
      final found = await widget.service.discover();
      if (mounted)
        setState(() {
          _devices.addAll(found);
        });
      if (found.isEmpty)
        _show(
          'لم يتم العثور على أجهزة. تأكد من تشغيل البلوتوث وجعل جهاز المدير مرئياً.',
        );
    } catch (e) {
      _show('تعذر البحث عن الأجهزة: $e');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _connect(BtcDevice device) async {
    setState(() => _busy = true);
    try {
      await widget.service.connectTo(device.address);
      await widget.service.rememberPeerAndAutoReconnect(
        device.address,
        storageKey: widget.peerAddressKey,
      );
      _show('تم إنشاء اتصال البلوتوث مع ${device.displayName}');
    } catch (e) {
      _show('تعذر الاتصال: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadLastSuccessfulSync() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(widget.lastSyncAtKey);
    if (mounted) setState(() => _lastSuccessfulSync = value);
  }

  String _formatLastSync(String? value) {
    if (value == null || value.isEmpty) return 'لم تتم مزامنة ناجحة بعد';
    final date = DateTime.tryParse(value)?.toLocal();
    if (date == null) return 'لم تتم مزامنة ناجحة بعد';
    final two = (int n) => n.toString().padLeft(2, '0');
    return 'آخر مزامنة ناجحة: ${date.year}-${two(date.month)}-${two(date.day)}  ${two(date.hour)}:${two(date.minute)}';
  }

  Future<void> _syncNow() async {
    if (_syncingNow) return;
    setState(() => _syncingNow = true);
    try {
      final message = await widget.onSyncNow();
      await _loadLastSuccessfulSync();
      _show(message);
    } catch (error) {
      _show('تعذر بدء المزامنة: $error');
    } finally {
      if (mounted) setState(() => _syncingNow = false);
    }
  }

  void _show(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('المزامنة عبر البلوتوث')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.isManager ? 'جهاز المدير' : 'جهاز الموظف',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.isManager
                        ? 'شغّل الاستقبال ليتمكن الموظفون من العثور على هذا الجهاز والاتصال به.'
                        : 'ابحث عن جهاز المدير القريب ثم اختره للاتصال.',
                  ),
                  const SizedBox(height: 12),
                  if (widget.isManager)
                    FilledButton.icon(
                      onPressed: _busy ? null : _startServer,
                      icon: Icon(
                        _listening
                            ? Icons.bluetooth_connected
                            : Icons.bluetooth,
                      ),
                      label: Text(
                        _listening ? 'الاستقبال يعمل' : 'تشغيل استقبال الأجهزة',
                      ),
                    )
                  else
                    FilledButton.icon(
                      onPressed: _scanning || _busy ? null : _scan,
                      icon: const Icon(Icons.bluetooth_searching),
                      label: Text(
                        _scanning ? 'جارٍ البحث...' : 'البحث عن جهاز المدير',
                      ),
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _syncingNow ? null : _syncNow,
                      icon: _syncingNow
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync),
                      label: Text(_syncingNow ? 'جارٍ طلب المزامنة...' : 'مزامنة الآن'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text('الأجهزة المتصلة حالياً: $_connections'),
                  const SizedBox(height: 6),
                  Text(
                    _formatLastSync(_lastSuccessfulSync),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          if (!widget.isManager && _devices.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'الأجهزة التي تم العثور عليها',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            ..._devices.map(
              (device) => Card(
                child: ListTile(
                  leading: const Icon(Icons.phone_android),
                  title: Text(device.displayName),
                  subtitle: Text(device.address),
                  trailing: const Icon(Icons.link),
                  onTap: _busy ? null : () => _connect(device),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text('سجل الاتصال', style: Theme.of(context).textTheme.titleMedium),
          if (_messages.isEmpty)
            const ListTile(title: Text('لا توجد أحداث اتصال بعد')),
          ..._messages.map(
            (message) => ListTile(
              dense: true,
              leading: const Icon(Icons.sync),
              title: Text(message),
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
              'ملاحظة: هذه الصفحة تدير اتصال البلوتوث المباشر. لا تغلق التطبيق أثناء اختبار الاتصال الأولي.',
              style: TextStyle(color: Colors.orange),
            ),
          ),
        ],
      ),
    );
  }
}
