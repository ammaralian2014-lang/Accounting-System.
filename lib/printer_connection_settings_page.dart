import 'dart:async';
import 'package:flutter/material.dart';
import 'package:thermal_printer_plus/thermal_printer.dart';

class PrinterConnectionSettingsPage extends StatefulWidget {
  const PrinterConnectionSettingsPage({
    super.key,
    required this.initialSettings,
    required this.onSave,
  });
  final Map<String, dynamic> initialSettings;
  final Future<void> Function(Map<String, dynamic> values) onSave;
  @override
  State<PrinterConnectionSettingsPage> createState() =>
      _PrinterConnectionSettingsPageState();
}

class _PrinterConnectionSettingsPageState
    extends State<PrinterConnectionSettingsPage> {
  late String _printMethod,
      _paperSize,
      _connectionType,
      _printerName,
      _printerAddress,
      _vendorId,
      _productId,
      _port;
  late final TextEditingController _ipController, _portController;
  StreamSubscription<PrinterDevice>? _scanSubscription;
  final List<PrinterDevice> _devices = [];
  bool _scanning = false, _saving = false;
  String? _scanMessage;

  @override
  void initState() {
    super.initState();
    final s = widget.initialSettings;
    _printMethod = s['invoicePrintMethod']?.toString() == 'thermal'
        ? 'thermal'
        : 'android';
    final storedPaper = s['invoicePaperSize']?.toString();
    _paperSize = _printMethod == 'thermal'
        ? (storedPaper == '58' ? '58' : '80')
        : (storedPaper == 'a5' ? 'a5' : 'a4');
    _connectionType =
        [
          'bluetooth',
          'usb',
          'network',
        ].contains(s['invoicePrinterType']?.toString())
        ? s['invoicePrinterType'].toString()
        : 'network';
    _printerName = s['invoicePrinterName']?.toString() ?? '';
    _printerAddress = s['invoicePrinterAddress']?.toString() ?? '';
    _vendorId = s['invoicePrinterVendorId']?.toString() ?? '';
    _productId = s['invoicePrinterProductId']?.toString() ?? '';
    _port = s['invoicePrinterPort']?.toString() ?? '9100';
    _ipController = TextEditingController(text: _printerAddress);
    _portController = TextEditingController(text: _port);
  }

  @override
  void dispose() {
    _scanSubscription?.cancel();
    _ipController.dispose();
    _portController.dispose();
    super.dispose();
  }

  PrinterType get _printerType => switch (_connectionType) {
    'bluetooth' => PrinterType.bluetooth,
    'usb' => PrinterType.usb,
    _ => PrinterType.network,
  };

  Future<void> _scan() async {
    await _scanSubscription?.cancel();
    setState(() {
      _devices.clear();
      _scanning = true;
      _scanMessage = _connectionType == 'network'
          ? 'جارٍ البحث عن الطابعات على شبكة Wi-Fi المحلية...'
          : 'جارٍ البحث عن الأجهزة...';
    });
    try {
      _scanSubscription = PrinterManager.instance
          .discovery(type: _printerType)
          .listen(
            (device) {
              if (!mounted) return;
              final duplicate = _devices.any(
                (item) =>
                    (device.address != null &&
                        item.address == device.address) ||
                    (device.vendorId != null &&
                        item.vendorId == device.vendorId &&
                        item.productId == device.productId),
              );
              if (!duplicate) {
                setState(() {
                  _devices.add(device);
                  _scanMessage = 'تم العثور على ${_devices.length} جهاز';
                });
              }
            },
            onError: (Object error) {
              if (!mounted) return;
              setState(() {
                _scanning = false;
                _scanMessage = 'تعذر إكمال البحث: $error';
              });
            },
            onDone: () {
              if (!mounted) return;
              setState(() {
                _scanning = false;
                _scanMessage = _devices.isEmpty
                    ? 'لم يتم العثور على طابعات. تأكد من اتصال الهاتف والطابعة بالشبكة نفسها.'
                    : 'انتهى البحث. الأجهزة الظاهرة: ${_devices.length}';
              });
            },
          );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _scanMessage = 'تعذر بدء البحث: $error';
      });
    }
  }

  void _selectDevice(PrinterDevice device) {
    setState(() {
      _printerName = device.name;
      _printerAddress = device.address ?? '';
      _vendorId = device.vendorId ?? '';
      _productId = device.productId ?? '';
      _ipController.text = _printerAddress;
      _scanMessage = 'تم اختيار ${device.name}';
    });
  }

  Future<void> _save() async {
    if (_printMethod == 'thermal' &&
        _printerName.trim().isEmpty &&
        _printerAddress.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اختر طابعة أو أدخل عنوانها أولاً')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.onSave({
        'invoicePrintMethod': _printMethod,
        'invoicePaperSize': _paperSize,
        'invoiceDefaultPrintFormat': _printMethod == 'android'
            ? _paperSize
            : 'roll',
        if (_printMethod == 'thermal')
          'invoicePaperWidth': int.parse(_paperSize),
        'invoicePrinterType': _connectionType,
        'invoicePrinterName': _printerName,
        'invoicePrinterAddress': _printerAddress.trim(),
        'invoicePrinterVendorId': _vendorId,
        'invoicePrinterProductId': _productId,
        'invoicePrinterPort': _port,
      });
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('تم حفظ إعدادات الطابعة')));
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر حفظ الإعدادات: $error')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final network = _connectionType == 'network';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('إعدادات الطابعة')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'طريقة الطباعة',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _printMethod,
              decoration: const InputDecoration(
                labelText: 'طريقة الطباعة',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'android', child: Text('عبر أندرويد')),
                DropdownMenuItem(
                  value: 'thermal',
                  child: Text('حرارية مباشرة'),
                ),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() {
                  _printMethod = value;
                  _paperSize = value == 'thermal' ? '80' : 'a4';
                });
              },
            ),
            const SizedBox(height: 20),
            DropdownButtonFormField<String>(
              initialValue: _paperSize,
              decoration: InputDecoration(
                labelText: _printMethod == 'thermal'
                    ? 'عرض ورق الطابعة الحرارية'
                    : 'مقاس الورق الافتراضي عبر أندرويد',
                border: const OutlineInputBorder(),
              ),
              items: _printMethod == 'thermal'
                  ? const [
                      DropdownMenuItem(value: '58', child: Text('حراري 58 مم')),
                      DropdownMenuItem(value: '80', child: Text('حراري 80 مم')),
                    ]
                  : const [
                      DropdownMenuItem(value: 'a4', child: Text('A4')),
                      DropdownMenuItem(value: 'a5', child: Text('A5')),
                    ],
              onChanged: (value) {
                if (value != null) setState(() => _paperSize = value);
              },
            ),
            if (_printMethod == 'thermal') ...[
              const SizedBox(height: 20),
              const Text(
                'نوع الاتصال',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _connectionType,
                decoration: const InputDecoration(
                  labelText: 'الاتصال بالطابعة',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'bluetooth',
                    child: Text('Bluetooth'),
                  ),
                  DropdownMenuItem(
                    value: 'network',
                    child: Text('Wi-Fi / شبكة'),
                  ),
                  DropdownMenuItem(value: 'usb', child: Text('USB / OTG')),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _connectionType = value;
                    _devices.clear();
                    _scanMessage = null;
                  });
                },
              ),
              const SizedBox(height: 12),
              if (network) ...[
                TextField(
                  controller: _ipController,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'عنوان IP للطابعة (اختياري)',
                    hintText: 'مثال: 192.168.1.50',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (value) =>
                      setState(() => _printerAddress = value.trim()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _portController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'منفذ الشبكة',
                    hintText: '9100',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (value) =>
                      _port = value.trim().isEmpty ? '9100' : value.trim(),
                ),
                const SizedBox(height: 8),
                const Text(
                  'يبحث التطبيق عن الطابعات القابلة للاكتشاف على الشبكة المحلية نفسها. قد لا تظهر بعض الطابعات؛ عندها أدخل عنوان IP والمنفذ يدوياً.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
              if (_printerName.isNotEmpty)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.print),
                  title: Text(_printerName),
                  subtitle: Text(_printerAddress),
                  trailing: IconButton(
                    tooltip: 'إلغاء اختيار الطابعة',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() {
                      _printerName = '';
                      _printerAddress = '';
                      _vendorId = '';
                      _productId = '';
                    }),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: _scanning ? null : _scan,
                icon: _scanning
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.search),
                label: Text(
                  network ? 'البحث عن الطابعات القريبة' : 'البحث عن الأجهزة',
                ),
              ),
              if (_scanMessage != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(_scanMessage!),
                ),
              ..._devices.map(
                (device) => Card(
                  child: ListTile(
                    leading: const Icon(Icons.print_outlined),
                    title: Text(device.name),
                    subtitle: Text(device.address ?? 'USB'),
                    trailing: Icon(
                      _printerAddress == (device.address ?? '') &&
                              _printerName == device.name
                          ? Icons.check_circle
                          : Icons.chevron_left,
                      color:
                          _printerAddress == (device.address ?? '') &&
                              _printerName == device.name
                          ? Colors.green
                          : null,
                    ),
                    onTap: () => _selectDevice(device),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save),
              label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ الإعدادات'),
            ),
          ],
        ),
      ),
    );
  }
}
