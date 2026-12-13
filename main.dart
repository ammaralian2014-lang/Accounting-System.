import 'dart:async';
import 'dart:io' show File;
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';


Map<String, dynamic> defaultDisplaySettings() => {
  'darkMode': false,
  'headingFontSize': 18.0,
  'bodyFontSize': 14.0,
  'headingColor': '#222222',
  'bodyColor': '#333333',
  'backgroundColor': '#F8F7F4',
};

Color displayColorFromHex(dynamic value, {Color fallback = const Color(0xFF333333)}) {
  final raw = value?.toString().replaceAll('#', '').trim() ?? '';
  if (raw.length != 6) return fallback;
  final parsed = int.tryParse('FF$raw', radix: 16);
  return parsed == null ? fallback : Color(parsed);
}

final ValueNotifier<Map<String, dynamic>> appDisplayNotifier =
    ValueNotifier<Map<String, dynamic>>(defaultDisplaySettings());

/// يحافظ على شكل الجدول التقليدي، مع ضغط المسافات والخط على الشاشات الصغيرة.
class ResponsiveDataTable extends StatelessWidget {
  const ResponsiveDataTable({
    super.key,
    required this.columns,
    required this.rows,
    this.sortColumnIndex,
    this.sortAscending = true,
    this.showCheckboxColumn = true,
    this.headingRowColor,
    this.columnSpacing = 56,
  });

  final List<DataColumn> columns;
  final List<DataRow> rows;
  final int? sortColumnIndex;
  final bool sortAscending;
  final bool showCheckboxColumn;
  final MaterialStateProperty<Color?>? headingRowColor;
  final double columnSpacing;

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final compact = screenWidth < 900;
    final spacing = compact
        ? (screenWidth / (columns.length * 3.2)).clamp(3.0, 9.0).toDouble()
        : columnSpacing;

    final baseStyle = Theme.of(context).textTheme.bodySmall;
    final headingStyle = Theme.of(context).textTheme.labelSmall;

    return DataTable(
      sortColumnIndex: sortColumnIndex,
      sortAscending: sortAscending,
      showCheckboxColumn: showCheckboxColumn,
      headingRowColor: headingRowColor,
      columnSpacing: spacing,
      horizontalMargin: compact ? 5 : 12,
      headingRowHeight: compact ? 38 : 56,
      dataRowMinHeight: compact ? 34 : 48,
      dataRowMaxHeight: compact ? 52 : 64,
      dividerThickness: compact ? 0.5 : 1,
      headingTextStyle: compact
          ? headingStyle?.copyWith(fontSize: 10, fontWeight: FontWeight.w700)
          : headingStyle,
      dataTextStyle: compact
          ? baseStyle?.copyWith(fontSize: 10.5, height: 1.15)
          : baseStyle,
      columns: columns,
      rows: rows,
    );
  }
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AmmarApp());
}

class AmmarApp extends StatelessWidget {
  const AmmarApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, dynamic>>(
      valueListenable: appDisplayNotifier,
      builder: (context, display, _) {
        final darkMode = display['darkMode'] == true;
        final background = darkMode
            ? const Color(0xFF121212)
            : displayColorFromHex(
                display['backgroundColor'],
                fallback: const Color(0xFFF8F7F4),
              );
        final headingColor = darkMode
            ? const Color(0xFFF5F5F5)
            : displayColorFromHex(
                display['headingColor'],
                fallback: const Color(0xFF222222),
              );
        final bodyColor = darkMode
            ? const Color(0xFFE0E0E0)
            : displayColorFromHex(
                display['bodyColor'],
                fallback: const Color(0xFF333333),
              );
        final headingSize =
            (display['headingFontSize'] as num?)?.toDouble() ?? 18.0;
        final bodySize =
            (display['bodyFontSize'] as num?)?.toDouble() ?? 14.0;
        final brightness = darkMode ? Brightness.dark : Brightness.light;
        final colorScheme = ColorScheme.fromSeed(
          seedColor: const Color(0xFFB89550),
          brightness: brightness,
          surface: background,
        );
        final baseTextTheme = ThemeData(
          brightness: brightness,
          useMaterial3: true,
        ).textTheme.apply(
          bodyColor: bodyColor,
          displayColor: headingColor,
          fontSizeFactor: 1,
        );

        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'محاسبة حلويات عمار',
          builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: child ?? const SizedBox.shrink(),
          ),
          theme: ThemeData(
            useMaterial3: true,
            brightness: brightness,
            colorScheme: colorScheme,
            scaffoldBackgroundColor: background,
            canvasColor: background,
            cardColor: darkMode ? const Color(0xFF1E1E1E) : Colors.white,
            dividerColor: darkMode ? Colors.white24 : Colors.black12,
            textTheme: baseTextTheme.copyWith(
              headlineLarge: baseTextTheme.headlineLarge?.copyWith(
                fontSize: headingSize,
                color: headingColor,
              ),
              headlineMedium: baseTextTheme.headlineMedium?.copyWith(
                fontSize: headingSize,
                color: headingColor,
              ),
              headlineSmall: baseTextTheme.headlineSmall?.copyWith(
                fontSize: headingSize,
                color: headingColor,
              ),
              titleLarge: baseTextTheme.titleLarge?.copyWith(
                fontSize: headingSize,
                color: headingColor,
              ),
              titleMedium: baseTextTheme.titleMedium?.copyWith(
                fontSize: headingSize,
                color: headingColor,
              ),
              titleSmall: baseTextTheme.titleSmall?.copyWith(
                color: headingColor,
              ),
              bodyLarge: baseTextTheme.bodyLarge?.copyWith(
                fontSize: bodySize,
                color: bodyColor,
              ),
              bodyMedium: baseTextTheme.bodyMedium?.copyWith(
                fontSize: bodySize,
                color: bodyColor,
              ),
              bodySmall: baseTextTheme.bodySmall?.copyWith(
                fontSize: bodySize,
                color: bodyColor,
              ),
              labelLarge: baseTextTheme.labelLarge?.copyWith(
                color: headingColor,
              ),
            ),
            appBarTheme: AppBarTheme(
              backgroundColor: darkMode
                  ? const Color(0xFF1E1E1E)
                  : const Color(0xFF171717),
              foregroundColor: Colors.white,
              centerTitle: true,
            ),
          ),
          home: const HomePage(),
        );
      },
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int tab = 0;
  final List<int> tabHistory = [];
  final Map<String, String> inventoryDisplayUnits = {};
  String inventoryTypeFilter = 'الكل';
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  bool loading = true;
  OverlayEntry? _messageOverlay;
  Timer? _messageTimer;

  final Map<String, List<Map<String, dynamic>>> data = {
    'purchases': [],
    'recipes': [],
    'productions': [],
    'sales': [],
    'expenses': [],
    'debts': [],
    'debtPayments': [],
    'cashMovements': [],
    'capitalSnapshots': [],
    'customers': [],
    'suppliers': [],
    'items': [],
    'stockIssues': [],
    'stockAdjustments': [],
  };

  // إعدادات مستقلة عن سجلات المحاسبة للحفاظ على توافق البيانات القديمة.
  Map<String, dynamic> settings = {
    'currencySymbol': 'ل.س',
    'displaySettings': defaultDisplaySettings(),
    'storeName': 'حلويات عمار',
    'storePhone': '',
    'storeAddress': '',
    'reportPrintHeader': {
      'content': '{اسم المحل}\nالهاتف: {الهاتف}\nالعنوان: {العنوان}',
      'fontSize': 9.0,
      'lineSpacing': 3.0,
      'alignment': 'وسط',
      'color': '#666666',
    },
    'reportPrintFooter': {
      'content': 'صفحة {صفحة} من {عدد الصفحات}',
      'fontSize': 8.0,
      'lineSpacing': 2.0,
      'alignment': 'وسط',
      'color': '#666666',
    },
    'invoicePaperWidth': 80,
    'invoiceDefaultPrintFormat': 'roll',
    'invoiceA4FontSize': 11.0,
    'invoicePrintEnding': {
      'content': 'شكراً لثقتكم بـ{اسم المحل}',
      'fontSize': 12.0,
      'lineSpacing': 2.0,
      'alignment': 'وسط',
      'color': '#222222',
    },
    'decimalDigits': 2,
    'defaultPurchasePayment': 'نقدي',
    'defaultSalePayment': 'نقدي',
    'defaultUnit': 'كغ',
    'weekStartDay': 'الاثنين',
    'units': ['كغ', 'غرام', 'ليتر', 'مل', 'قطعة', 'علبة', 'كرتونة'],
    'types': ['خام', 'جاهز', 'مصنّع', 'تغليف'],
  };

  // ترتيب القائمة الجانبية؛ النسخ الاحتياطي متاح من داخل الإعدادات فقط.
  // تصنيع الكاتو يتم من الوصفات والتصنيع مثل بقية المنتجات.
  final List<int> drawerPageOrder = [
    0, 1, 2, 3, 4, 5, 6, 7, 8,
    9, 10, 11, 12, 13, 14,
    17, 16,
  ];

  final List<String> pageNames = [
    'الرئيسية',
    'المشتريات',
    'المخزون',
    'الوصفات',
    'التصنيع',
    'البضاعة الناتجة',
    'المبيعات',
    'المصاريف',
    'الديون',
    'الصندوق',
    'الجرد',
    'التقارير',
    'العملاء',
    'الموردون',
    'الأصناف',
    'النسخ الاحتياطي',
    'الإعدادات',
    'سندات الصرف',
  ];

  final List<IconData> pageIcons = [
    Icons.home,
    Icons.shopping_cart,
    Icons.inventory_2,
    Icons.menu_book,
    Icons.precision_manufacturing,
    Icons.inventory,
    Icons.point_of_sale,
    Icons.money_off,
    Icons.account_balance_wallet,
    Icons.account_balance,
    Icons.fact_check,
    Icons.assessment,
    Icons.people,
    Icons.local_shipping,
    Icons.category,
    Icons.backup,
    Icons.settings,
    Icons.outbox,
  ];

  List<String> get units {
    final saved = settings['units'];
    if (saved is List) {
      final values = saved.map((e) => e.toString()).where((e) => e.trim().isNotEmpty).toSet().toList();
      if (values.isNotEmpty) {
        if (!values.contains('سم²')) values.add('سم²');
        return values;
      }
    }
    return ['كغ', 'غرام', 'ليتر', 'مل', 'قطعة', 'علبة', 'كرتونة', 'سم²'];
  }

  String get defaultUnit => units.contains(settings['defaultUnit']?.toString())
      ? settings['defaultUnit'].toString()
      : units.first;

  List<String> get types {
    const core = ['خام', 'جاهز', 'مصنّع', 'تغليف'];
    final saved = settings['types'];
    final extras = saved is List
        ? saved.map((e) => e.toString()).where((e) => e.trim().isNotEmpty).toList()
        : <String>[];
    return {...core, ...extras}.toList();
  }

  Map<String, dynamic> defaultSettings() => {
    'currencySymbol': 'ل.س',
    'displaySettings': defaultDisplaySettings(),
    'reportPrintHeader': {
      'content': '{اسم المحل}\nالهاتف: {الهاتف}\nالعنوان: {العنوان}',
      'fontSize': 9.0,
      'lineSpacing': 3.0,
      'alignment': 'وسط',
      'color': '#666666',
    },
    'reportPrintFooter': {
      'content': 'صفحة {صفحة} من {عدد الصفحات}',
      'fontSize': 8.0,
      'lineSpacing': 2.0,
      'alignment': 'وسط',
      'color': '#666666',
    },
    'invoicePaperWidth': 80,
    'invoiceDefaultPrintFormat': 'roll',
    'invoiceA4FontSize': 11.0,
    'invoicePrintEnding': {
      'content': 'شكراً لثقتكم بـ{اسم المحل}',
      'fontSize': 12.0,
      'lineSpacing': 2.0,
      'alignment': 'وسط',
      'color': '#222222',
    },
    'decimalDigits': 2,
    'defaultPurchasePayment': 'نقدي',
    'defaultSalePayment': 'نقدي',
    'defaultUnit': 'كغ',
    'weekStartDay': 'الاثنين',
    'units': ['كغ', 'غرام', 'ليتر', 'مل', 'قطعة', 'علبة', 'كرتونة'],
    'types': ['خام', 'جاهز', 'مصنّع', 'تغليف'],
  };

  @override
  void initState() {
    super.initState();
    loadData();
  }

  @override
  void dispose() {
    _messageTimer?.cancel();
    _messageOverlay?.remove();
    _messageOverlay = null;
    super.dispose();
  }

  String today() => DateTime.now().toIso8601String().substring(0, 10);

  double n(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(
          value?.toString().replaceAll(',', '.') ?? '',
        ) ??
        0;
  }

  String money(double value) {
    final configuredDigits = int.tryParse(settings['decimalDigits']?.toString() ?? '') ?? 2;
    final digits = configuredDigits.clamp(0, 4).toInt();
    final currency = settings['currencySymbol']?.toString().trim();
    return '${value.toStringAsFixed(digits)} ${currency == null || currency.isEmpty ? 'ل.س' : currency}';
  }

  DateTime? parseDate(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value);
    }
    return DateTime.tryParse(value.toString());
  }

  DateTime? rowDate(Map<String, dynamic> row) {
    return parseDate(row['date'] ?? row['createdAt'] ??
        row['created_at'] ?? row['timestamp']);
  }

  DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  // قائمة منسدلة موحدة مع بحث نصي، تستخدم في جميع مواضع الاختيار.
  Widget searchableDropdownField({
    required String? value,
    required List<String> options,
    required ValueChanged<String?> onChanged,
    InputDecoration? decoration,
    Map<String, String>? labels,
    String? hint,
  }) {
    final selected = options.contains(value) ? value : null;
    return InkWell(
      onTap: options.isEmpty ? null : () async {
        final controller = TextEditingController();
        final result = await showDialog<String>(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (dialogContext, refresh) {
              final query = controller.text.trim().toLowerCase();
              final filtered = options.where((option) {
                final label = (labels?[option] ?? option).toLowerCase();
                return label.contains(query) || option.toLowerCase().contains(query);
              }).toList();
              return AlertDialog(
                title: const Text('ابحث واختر'),
                content: SizedBox(
                  width: 420,
                  height: 420,
                  child: Column(children: [
                    TextField(
                      controller: controller,
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: 'اكتب للبحث...',
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => refresh(() {}),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(child: Text('لا توجد نتائج مطابقة'))
                          : ListView.builder(
                              itemCount: filtered.length,
                              itemBuilder: (_, index) {
                                final option = filtered[index];
                                return ListTile(
                                  title: Text(labels?[option] ?? option),
                                  trailing: option == selected ? const Icon(Icons.check, color: Colors.green) : null,
                                  onTap: () => Navigator.pop(dialogContext, option),
                                );
                              },
                            ),
                    ),
                  ]),
                ),
                actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء'))],
              );
            },
          ),
        );
        controller.dispose();
        if (result != null) onChanged(result);
      },
      child: InputDecorator(
        decoration: (decoration ?? const InputDecoration(border: OutlineInputBorder())).copyWith(
          suffixIcon: const Icon(Icons.arrow_drop_down),
        ),
        child: Text(
          selected == null ? (hint ?? 'اختر') : (labels?[selected] ?? selected),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: selected == null ? Colors.grey.shade600 : null),
        ),
      ),
    );
  }

  final Map<String, DateTime?> _listRangeStarts = {};
  final Map<String, DateTime?> _listRangeEnds = {};

  bool _isWithinListRange(String key, Map<String, dynamic> row) {
    final start = _listRangeStarts[key];
    final end = _listRangeEnds[key];
    if (start == null && end == null) return true;
    final date = rowDate(row);
    if (date == null) return false;
    final day = dateOnly(date);
    if (start != null && day.isBefore(dateOnly(start))) return false;
    if (end != null && day.isAfter(dateOnly(end))) return false;
    return true;
  }

  Future<void> _editListDateRange(String key) async {
    DateTime? start = _listRangeStarts[key];
    DateTime? end = _listRangeEnds[key];
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: const Text('تحديد الفترة الزمنية'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('من تاريخ'),
              subtitle: Text(start == null ? 'غير محدد' : start!.toIso8601String().substring(0, 10)),
              trailing: const Icon(Icons.calendar_month),
              onTap: () async {
                final picked = await showDatePicker(context: dialogContext, initialDate: start ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime(2100));
                if (picked != null) refresh(() { start = dateOnly(picked); if (end != null && end!.isBefore(start!)) end = start; });
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('إلى تاريخ'),
              subtitle: Text(end == null ? 'غير محدد' : end!.toIso8601String().substring(0, 10)),
              trailing: const Icon(Icons.calendar_month),
              onTap: () async {
                final picked = await showDatePicker(context: dialogContext, initialDate: end ?? start ?? DateTime.now(), firstDate: start ?? DateTime(2000), lastDate: DateTime(2100));
                if (picked != null) refresh(() => end = dateOnly(picked));
              },
            ),
          ]),
          actions: [
            TextButton(onPressed: () { setState(() { _listRangeStarts.remove(key); _listRangeEnds.remove(key); }); Navigator.pop(dialogContext); }, child: const Text('إلغاء التصفية')),
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إغلاق')),
            FilledButton(onPressed: () {
              if (start != null && end != null && end!.isBefore(start!)) {
                msg('تاريخ النهاية يجب أن يكون بعد تاريخ البداية');
                return;
              }
              setState(() { _listRangeStarts[key] = start; _listRangeEnds[key] = end; });
              Navigator.pop(dialogContext);
            }, child: const Text('تطبيق')),
          ],
        ),
      ),
    );
  }

  Widget _listDateRangeBar(String key) {
    final start = _listRangeStarts[key];
    final end = _listRangeEnds[key];
    final active = start != null || end != null;
    final label = active
        ? '${start?.toIso8601String().substring(0, 10) ?? 'البداية'} إلى ${end?.toIso8601String().substring(0, 10) ?? 'النهاية'}'
        : 'كل الفترات';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Row(children: [
        Expanded(child: OutlinedButton.icon(
          onPressed: () => _editListDateRange(key),
          icon: const Icon(Icons.date_range),
          label: Text('الفترة: $label', overflow: TextOverflow.ellipsis),
        )),
        if (active) IconButton(tooltip: 'إلغاء التصفية', onPressed: () => setState(() { _listRangeStarts.remove(key); _listRangeEnds.remove(key); }), icon: const Icon(Icons.clear)),
      ]),
    );
  }

  int get weekStartWeekday {
    switch (settings['weekStartDay']?.toString()) {
      case 'السبت': return DateTime.saturday;
      case 'الأحد': return DateTime.sunday;
      default: return DateTime.monday;
    }
  }

  DateTime weekStartFor(DateTime date) {
    final day = dateOnly(date);
    final difference = (day.weekday - weekStartWeekday + 7) % 7;
    return day.subtract(Duration(days: difference));
  }

  Future<void> saveCapitalSnapshot() async {
    final today = dateOnly(DateTime.now());
    final snapshots = data['capitalSnapshots']!;
    final index = snapshots.indexWhere((row) {
      final d = rowDate(row);
      return d != null && sameDay(d, today);
    });
    final snapshot = {
      'date': today.toIso8601String(),
      'capital': operatingCapital,
    };
    if (index >= 0) {
      snapshots[index] = snapshot;
    } else {
      snapshots.add(snapshot);
    }
  }

  bool sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Future<void> loadData() async {
    final prefs = await SharedPreferences.getInstance();

    final rawSettings = prefs.getString('app_settings');
    if (rawSettings != null) {
      try {
        final decodedSettings = jsonDecode(rawSettings);
        if (decodedSettings is Map) {
          settings = {...settings, ...Map<String, dynamic>.from(decodedSettings)};
        }
      } catch (_) {}
    }
    // مفاتيح ميزة الكيس التلقائي لم تعد مستخدمة.
    settings.remove('autoBag');
    settings.remove('bagItemName');

    for (final key in data.keys) {
      final raw = prefs.getString(key);
      if (raw == null) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          data[key] = decoded
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      } catch (_) {}
    }

    // صنف الكيك الخام: مخزونه يقاس بالمساحة وليس بالوزن.
    final rawCakeItems = data['items']!.where((item) => item['name'] == 'كيك خام').toList();
    if (rawCakeItems.isEmpty) {
      data['items']!.add({
        'name': 'كيك خام',
        'type': 'مصنّع',
        'unit': 'سم²',
        'units': <Map<String, dynamic>>[],
        'purchasePrice': 0.0,
        'salePrice': 0.0,
        'isRawCake': true,
        'date': today(),
      });
    } else {
      rawCakeItems.last['type'] = 'مصنّع';
      rawCakeItems.last['unit'] = 'سم²';
      rawCakeItems.last['isRawCake'] = true;
    }
    if (settings['units'] is List && !(settings['units'] as List).contains('سم²')) {
      (settings['units'] as List).add('سم²');
    }

    // إعادة ترقيم جميع فواتير المبيعات والمشتريات مرة واحدة عند تحميل البيانات،
    // مع تحديث رقم الفاتورة في سجلات الديون المرتبطة دون تغيير المبالغ أو الحركات.
    await renumberAllInvoices();
    // إزالة بيانات قسم قوالب الكاتو القديم بعد اعتماد التصنيع بالوصفات العامة.
    await prefs.remove('cakeTemplates');

    await saveCapitalSnapshot();
    await prefs.setString('sales', jsonEncode(data['sales']));
    await prefs.setString('purchases', jsonEncode(data['purchases']));
    await prefs.setString('debts', jsonEncode(data['debts']));
    await prefs.setString('capitalSnapshots', jsonEncode(data['capitalSnapshots']));
    await prefs.setString('items', jsonEncode(data['items']));
    await prefs.setString('app_settings', jsonEncode(settings));
    appDisplayNotifier.value = Map<String, dynamic>.from(
      defaultDisplaySettings()..addAll(
        settings['displaySettings'] is Map
            ? Map<String, dynamic>.from(settings['displaySettings'])
            : <String, dynamic>{},
      ),
    );
    if (mounted) setState(() => loading = false);
  }

  Future<void> saveData() async {
    await saveCapitalSnapshot();
    final prefs = await SharedPreferences.getInstance();
    for (final key in data.keys) {
      await prefs.setString(key, jsonEncode(data[key]));
    }
    await prefs.setString('app_settings', jsonEncode(settings));
    appDisplayNotifier.value = Map<String, dynamic>.from(
      defaultDisplaySettings()..addAll(
        settings['displaySettings'] is Map
            ? Map<String, dynamic>.from(settings['displaySettings'])
            : <String, dynamic>{},
      ),
    );
  }

  void msg(String text) {
    if (!mounted) return;
    _messageTimer?.cancel();
    _messageOverlay?.remove();
    _messageOverlay = null;
    final overlay = Overlay.of(context, rootOverlay: true);
    late final OverlayEntry entry;
    var entryIsActive = true;
    void dismissEntry() {
      if (!entryIsActive) return;
      entryIsActive = false;
      entry.remove();
      if (identical(_messageOverlay, entry)) _messageOverlay = null;
    }
    entry = OverlayEntry(
      builder: (overlayContext) => Positioned.fill(
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Material(
                color: Colors.transparent,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xFF173B63),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFFFD166), width: 2),
                      boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 22, offset: Offset(0, 8))],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.notifications_active, color: Color(0xFFFFD166), size: 28),
                          const SizedBox(width: 14),
                          Expanded(child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600))),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () { _messageTimer?.cancel(); dismissEntry(); },
                            icon: const Icon(Icons.close, color: Colors.white, size: 20),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    _messageOverlay = entry;
    overlay.insert(entry);
    _messageTimer = Timer(const Duration(seconds: 4), dismissEntry);
  }

  Future<void> addRecord(
    String key,
    Map<String, dynamic> record,
  ) async {
    setState(() => data[key]!.add(record));
    await saveData();
  }

  Future<void> deleteRecord(String key, int index) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تأكيد الحذف'),
        content: const Text('هل تريد حذف هذا السجل؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );

    if (ok == true) {
      setState(() => data[key]!.removeAt(index));
      await saveData();
    }
  }

  // ---------------- النماذج العامة ----------------

  Future<Map<String, String>?> form({
    required String title,
    required List<FormInput> fields,
    String? autoPriceField,
    String? autoTypeField,
    String? autoPriceTarget,
    double Function(String name, String type)? priceResolver,
  }) async {
    final controllers = <String, TextEditingController>{};
    final values = <String, String>{};

    for (final field in fields) {
      controllers[field.key] = TextEditingController(
        text: field.initial ?? '',
      );
      values[field.key] = field.initial ?? '';
    }

    void updateAutoPrice(StateSetter refresh) {
      if (autoPriceField == null ||
          autoPriceTarget == null ||
          priceResolver == null) return;

      final name = values[autoPriceField] ?? '';
      final type = autoTypeField == null
          ? ''
          : values[autoTypeField] ?? '';

      final price = priceResolver(name, type);
      controllers[autoPriceTarget]?.text =
          price == 0 ? '' : price.toString();
      values[autoPriceTarget] =
          price == 0 ? '' : price.toString();
      refresh(() {});
    }

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: fields.map((field) {
                  if (field.visibleWhenKey != null &&
                      values[field.visibleWhenKey] != field.visibleWhenValue) {
                    return const SizedBox.shrink();
                  }
                  if (field.isDate) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(field.label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF555555))),
                          const SizedBox(height: 7),
                          InkWell(
                        onTap: () async {
                          final initial = DateTime.tryParse(
                                values[field.key] ?? '',
                              ) ??
                              DateTime.now();

                          final picked = await showDatePicker(
                            context: context,
                            initialDate: initial,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                            helpText: 'اختر التاريخ',
                          );

                          if (picked != null) {
                            refresh(() {
                              values[field.key] =
                                  picked.toIso8601String().substring(0, 10);
                              controllers[field.key]!.text =
                                  values[field.key]!;
                            });
                          }
                        },
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            suffixIcon: const Icon(Icons.calendar_month),
                          ),
                          child: Text(values[field.key] ?? today()),
                        ),
                          ),
                        ],
                      ),
                    );
                  }

                  if (field.options != null) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(field.label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF555555))),
                          const SizedBox(height: 7),
                          Row(children: [
                            Expanded(child: searchableDropdownField(
                              value: field.options!.contains(values[field.key]) ? values[field.key] : null,
                              options: field.options!,
                              decoration: const InputDecoration(border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12)),
                              onChanged: (v) {
                                if (v == null) return;
                                refresh(() { values[field.key] = v; });
                                if (field.key == autoPriceField || field.key == autoTypeField) updateAutoPrice(refresh);
                              },
                            )),
                            if (field.onAdd != null) ...[
                              const SizedBox(width: 6),
                              IconButton.filledTonal(
                                tooltip: 'إضافة عنصر جديد',
                                onPressed: () async {
                                  final added = await field.onAdd!();
                                  if (added == null || added.trim().isEmpty) return;
                                  if (!field.options!.contains(added)) field.options!.add(added);
                                  refresh(() { values[field.key] = added; });
                                  if (field.key == autoPriceField || field.key == autoTypeField) updateAutoPrice(refresh);
                                },
                                icon: const Icon(Icons.add),
                              ),
                            ],
                          ]),
                        ],
                      ),
                    );
                  }

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(field.label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF555555))),
                        const SizedBox(height: 7),
                        TextField(
                      controller: controllers[field.key],
                      keyboardType: field.numeric
                          ? const TextInputType.numberWithOptions(
                              decimal: true,
                            )
                          : TextInputType.text,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      ),
                      onChanged: (v) => values[field.key] = v,
                    ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                for (final field in fields) {
                  if (field.visibleWhenKey != null &&
                      values[field.visibleWhenKey] != field.visibleWhenValue) {
                    continue;
                  }
                  if (!field.isDate && field.options == null) {
                    values[field.key] =
                        controllers[field.key]!.text.trim();
                  }

                  if (field.required &&
                      (values[field.key] ?? '').trim().isEmpty) {
                    msg('يرجى إدخال ${field.label}');
                    return;
                  }
                }

                Navigator.pop(
                  dialogContext,
                  Map<String, String>.from(values),
                );
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );

    for (final controller in controllers.values) {
      controller.dispose();
    }

    return result;
  }

  // ---------------- المخزون والأسعار ----------------

  String normalizeType(dynamic value) {
    if (value == 'raw') return 'خام';
    if (value == 'ready') return 'جاهز';
    if (value == 'manufactured') return 'مصنّع';
    if (value == 'packaging') return 'تغليف';
    return value?.toString() ?? 'خام';
  }

  double packagingFactor(Map<String, dynamic> row) {
    final factor = n(row['conversionFactor']);
    return factor > 0 ? factor : 1;
  }

  String packagingUsageUnit(Map<String, dynamic> row) =>
      row['usageUnit']?.toString() ?? 'قطعة';

  double stock(String name, String type) {
    double quantity = 0;

    for (final p in data['purchases']!) {
      if (p['name'] != name ||
          normalizeType(p['type']) != type) continue;

      quantity += p.containsKey('baseQuantity')
          ? n(p['baseQuantity'])
          : (type == 'تغليف'
              ? n(p['quantity']) * packagingFactor(p)
              : n(p['quantity']));
    }

    if (type == 'مصنّع') {
      for (final p in data['productions']!) {
        if (p['name'] == name) quantity += n(p['quantity']);
      }
    }

    for (final s in data['sales']!) {
      if (s['name'] == name &&
          normalizeType(s['type']) == type) {
        quantity -= s.containsKey('baseQuantity') ? n(s['baseQuantity']) : n(s['quantity']);
      }

      final packaging = s['packaging'];
      if (packaging is List) {
        for (final item in packaging) {
          if (item is Map &&
              item['name'] == name &&
              normalizeType(item['type']) == 'تغليف') {
            quantity -= n(item['baseQuantity'] ?? item['quantity']);
          }
        }
      }
    }

    for (final issue in data['stockIssues']!) {
      if (issue['name'] == name && normalizeType(issue['type']) == type) {
        quantity -= n(issue['baseQuantity'] ?? issue['quantity']);
      }
    }

    // تسويات الجرد: الفرق الموجب يزيد الرصيد والسالب يخفضه.
    for (final adjustment in data['stockAdjustments']!) {
      if (adjustment['name'] == name && normalizeType(adjustment['type']) == type) {
        quantity += n(adjustment['deltaBaseQuantity']);
      }
    }

    for (final production in data['productions']!) {
      final consumed = production['consumed'];
      if (consumed is! List) continue;

      for (final item in consumed) {
        if (item is Map &&
            item['name'] == name &&
            normalizeType(item['type']) == type) {
          quantity -= n(item['baseQuantity'] ?? item['quantity']);
        }
      }
    }

    return quantity;
  }

  List<Map<String, dynamic>> get stockItems {
    final result = <String, Map<String, dynamic>>{};

    for (final p in data['purchases']!) {
      final type = normalizeType(p['type']);
      result['${p['name']}|$type'] = {
        'name': p['name'],
        'type': type,
        'unit': p['baseUnit'] ?? (type == 'تغليف'
            ? packagingUsageUnit(p)
            : p['unit'] ?? 'كغ'),
      };
    }

    for (final p in data['productions']!) {
      result['${p['name']}|مصنّع'] = {
        'name': p['name'],
        'type': 'مصنّع',
        'unit': p['unit'] ?? 'كغ',
      };
    }

    for (final item in data['items']!) {
      final type = normalizeType(item['type']);
      result['${item['name']}|$type'] = {
        'name': item['name'],
        'type': type,
        'unit': item['unit'] ?? 'كغ',
        'minStock': n(item['minStock']),
      };
    }

    return result.values.toList();
  }

  List<Map<String, dynamic>> itemUnits(Map<String, dynamic>? item) {
    if (item == null) return [];
    final base = item['unit']?.toString() ?? 'كغ';
    final result = <Map<String, dynamic>>[
      {'name': base, 'factor': 1.0},
    ];
    final saved = item['units'];
    if (saved is List) {
      for (final entry in saved) {
        if (entry is Map) {
          final name = entry['name']?.toString() ?? '';
          final factor = n(entry['factor']);
          if (name.isNotEmpty && name != base && factor > 0) {
            result.add({'name': name, 'factor': factor});
          }
        }
      }
    }
    return result;
  }

  double unitFactor(Map<String, dynamic>? item, String unit) {
    for (final entry in itemUnits(item)) {
      if (entry['name'] == unit) return n(entry['factor']);
    }
    return 1;
  }

  Map<String, dynamic>? findItem(String name, String type) {
    for (final item in data['items']!.reversed) {
      if (item['name'] == name && normalizeType(item['type']) == type) {
        return item;
      }
    }
    return null;
  }

  double defaultPurchasePrice(String name, String type) {
    final matching = data['items']!.where((e) =>
        e['name'] == name && normalizeType(e['type']) == type);

    if (matching.isNotEmpty) {
      return n(matching.last['purchasePrice']);
    }

    return latestPurchasePrice(name, type);
  }

  double defaultSalePrice(String name, String type) {
    final matching = data['items']!.where((e) =>
        e['name'] == name && normalizeType(e['type']) == type);

    if (matching.isNotEmpty) {
      return n(matching.last['salePrice']);
    }

    return unitCost(name, type);
  }

  double latestPurchasePrice(String name, String type) {
    for (final p in data['purchases']!.reversed) {
      if (p['name'] == name &&
          normalizeType(p['type']) == type) {
        if (type == 'تغليف') {
          return n(p['price']) / packagingFactor(p);
        }
        final factor = n(p['unitFactor']);
        return n(p['price']) * (factor > 0 ? factor : 1);
      }
    }
    return 0;
  }

  double manufacturedUnitCost(String name) {
    for (final p in data['productions']!.reversed) {
      if (p['name'] == name && n(p['quantity']) > 0) {
        return n(p['totalCost']) / n(p['quantity']);
      }
    }
    return 0;
  }

  double unitCost(String name, String type) {
    if (type == 'مصنّع') return manufacturedUnitCost(name);
    return latestPurchasePrice(name, type);
  }

  List<String> itemNamesFor(String type) {
    final names = <String>{};

    for (final item in stockItems) {
      if (item['type'] == type) names.add(item['name'].toString());
    }

    for (final item in data['items']!) {
      if (normalizeType(item['type']) == type) {
        names.add(item['name'].toString());
      }
    }

    return names.toList();
  }

  // ---------------- المشتريات ----------------

  int nextInvoiceNumber(String key) {
    var maximum = 0;
    for (final invoiceKey in ['sales', 'purchases']) {
      for (final row in data[invoiceKey]!) {
        final value = int.tryParse(row['invoiceNumber']?.toString() ?? '');
        if (value != null && value > maximum) maximum = value;
      }
    }
    return maximum + 1;
  }

  Future<void> renumberAllInvoices() async {
    final groups = <String, Map<String, dynamic>>{};
    for (final keyName in ['sales', 'purchases']) {
      final rows = data[keyName]!;
      for (var index = 0; index < rows.length; index++) {
        final row = rows[index];
        final id = row['invoiceId']?.toString() ?? '';
        final legacyKey = row['invoiceNumber'] != null
            ? '${row['date'] ?? ''}|${row['party'] ?? ''}|${row['invoiceNumber']}'
            : 'row:$index';
        final groupKey = id.isNotEmpty ? '$keyName:$id' : '$keyName:legacy:$legacyKey';
        groups.putIfAbsent(groupKey, () => {
          'keyName': keyName,
          'id': id,
          'date': parseDate(row['createdAt'] ?? row['date']) ?? DateTime.fromMillisecondsSinceEpoch(0),
          'firstIndex': index,
          'rows': <Map<String, dynamic>>[],
        });
        (groups[groupKey]!['rows'] as List<Map<String, dynamic>>).add(row);
      }
    }
    final ordered = groups.values.toList()
      ..sort((a, b) {
        final byDate = (a['date'] as DateTime).compareTo(b['date'] as DateTime);
        if (byDate != 0) return byDate;
        return (a['keyName'] as String).compareTo(b['keyName'] as String) == 0
            ? (a['firstIndex'] as int).compareTo(b['firstIndex'] as int)
            : (a['keyName'] as String).compareTo(b['keyName'] as String);
      });
    var number = 1;
    final numberById = <String, int>{};
    for (final group in ordered) {
      for (final row in group['rows'] as List<Map<String, dynamic>>) {
        row['invoiceNumber'] = number;
      }
      final id = group['id'] as String;
      if (id.isNotEmpty) numberById[id] = number;
      number++;
    }
    for (final debt in data['debts']!) {
      final id = debt['invoiceId']?.toString() ?? '';
      if (id.isNotEmpty && numberById.containsKey(id)) {
        debt['invoiceNumber'] = numberById[id];
        final note = debt['note']?.toString() ?? '';
        if (note.startsWith('فاتورة مبيعات رقم ') || note.startsWith('فاتورة مشتريات رقم ')) {
          debt['note'] = note.replaceFirst(RegExp(r'رقم\s+\d+'), 'رقم ${numberById[id]}');
        }
      }
    }
  }

  String newInvoiceId(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch}';

  List<Map<String, dynamic>> availableItemsForInvoice({
    required bool sale,
  }) {
    final allowed = sale
        ? <String>{'خام', 'جاهز', 'مصنّع'}
        : <String>{'خام', 'جاهز', 'تغليف'};
    final result = <String, Map<String, dynamic>>{};
    for (final item in stockItems) {
      final type = normalizeType(item['type']);
      if (allowed.contains(type)) {
        result['${item['name']}|$type'] = Map<String, dynamic>.from(item);
      }
    }
    for (final item in data['items']!) {
      final type = normalizeType(item['type']);
      if (allowed.contains(type)) {
        result['${item['name']}|$type'] = {
          'name': item['name'],
          'type': type,
          'unit': item['unit'] ?? 'كغ',
        };
      }
    }
    return result.values.toList();
  }

  String invoiceChoice(Map<String, dynamic> item) =>
      '${item['name']} — ${normalizeType(item['type'])}';

  Map<String, dynamic>? itemFromInvoiceChoice(
    String? choice,
    List<Map<String, dynamic>> items,
  ) {
    if (choice == null) return null;
    for (final item in items) {
      if (invoiceChoice(item) == choice) return item;
    }
    return null;
  }

  Future<bool> askAddAnotherLine(String title) async {
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(title),
            content: const Text('هل تريد إضافة صنف آخر إلى الفاتورة نفسها؟'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('إنهاء الفاتورة'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('إضافة صنف'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<Map<String, dynamic>?> invoiceEditor({
    required List<Map<String, dynamic>> items,
    required bool sale,
    Map<String, dynamic>? initialInvoice,
  }) async {
    final partyController = TextEditingController();
    final dateController = TextEditingController(
      text: initialInvoice?['date']?.toString() ?? today(),
    );
    final quantityController = TextEditingController(text: '1');
    final itemFieldFocusNode = FocusNode(debugLabel: 'invoice-item-field');
    final priceController = TextEditingController();
    final paidController = TextEditingController();
    final parties = (data[sale ? 'customers' : 'suppliers'] ?? <Map<String, dynamic>>[])
        .map((e) => e['name']?.toString() ?? '')
        .where((e) => e.trim().isNotEmpty)
        .toSet()
        .toList();
    // أسماء افتراضية تظهر في القوائم دون إنشاء سجلات عملاء/موردين مكررة.
    final defaultParty = sale ? 'زبون نقدي' : 'مورد عام';
    if (!parties.contains(defaultParty)) {
      parties.insert(0, defaultParty);
    }
    final existingParty = initialInvoice?['party']?.toString();
    if (existingParty != null && existingParty.trim().isNotEmpty && !parties.contains(existingParty)) {
      parties.insert(0, existingParty);
    }
    String? selectedParty = initialInvoice?['party']?.toString() ?? defaultParty;
    String? selectedChoice;
    String? selectedUnit;
    String payment = initialInvoice?['payment']?.toString() ??
        (sale ? settings['defaultSalePayment'] : settings['defaultPurchasePayment'])?.toString() ?? 'نقدي';
    if (sale && selectedParty == 'زبون نقدي') payment = 'نقدي';
    partyController.text = selectedParty ?? '';
    int pageIndex = 0;
    bool paidTouched = false;
    final lines = <Map<String, dynamic>>[];
    final initialRows = initialInvoice?['rows'];
    if (initialRows is List) {
      for (final row in initialRows) {
        if (row is Map) lines.add(Map<String, dynamic>.from(row));
      }
    }
    final displayedInvoiceNumber = initialInvoice?['invoiceNumber'] ??
        nextInvoiceNumber(sale ? 'sales' : 'purchases');

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) {
          final screen = MediaQuery.sizeOf(context);
          const ink = Color(0xFF171717);
          const gold = Color(0xFFB89550);
          const cream = Color(0xFFFFFCF5);
          final compact = screen.width < 390;
          final chosenItem = selectedChoice == null
              ? null
              : itemFromInvoiceChoice(selectedChoice!, items);
          final quantity = n(quantityController.text);
          final price = n(priceController.text);
          final selectedUnits = chosenItem == null
              ? <Map<String, dynamic>>[]
              : (findItem(chosenItem['name'].toString(), normalizeType(chosenItem['type'])) == null
                  ? <Map<String, dynamic>>[{'name': chosenItem['unit']?.toString() ?? 'كغ', 'factor': 1.0}]
                  : itemUnits(findItem(chosenItem['name'].toString(), normalizeType(chosenItem['type']))));
          final activeUnit = selectedUnit ?? chosenItem?['unit']?.toString() ?? '';
          final activeFactor = chosenItem == null
              ? 1.0
              : unitFactor(findItem(chosenItem['name'].toString(),
                  normalizeType(chosenItem['type'])), activeUnit);
          final entryTotal = quantity * price;
          final invoiceTotal = lines.fold<double>(0, (s, e) => s + n(e['total']));
          if (sale && (payment == 'نقدي' || selectedParty == 'زبون نقدي')) {
            // تبقى آلية فاتورة المبيعات النقدية كما هي.
            paidTouched = false;
            paidController.text = invoiceTotal.toString();
          } else if (!sale && payment == 'نقدي') {
            // فاتورة المشتريات النقدية تُدفع كاملة والدفعة غير قابلة للتعديل.
            paidTouched = false;
            paidController.text = invoiceTotal.toString();
          } else if (!paidTouched) {
            final initialPaid = initialInvoice?['paidAmount'];
            paidController.text = initialPaid != null ? n(initialPaid).toString() : '0';
          }
          final paidValue = n(paidController.text).clamp(0.0, invoiceTotal).toDouble();
          final remainingValue = (invoiceTotal - paidValue).clamp(0.0, double.infinity).toDouble();

          InputDecoration fieldDecoration(String label, {Widget? prefix}) => InputDecoration(
            prefixIcon: prefix,
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 13),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: gold.withOpacity(.55))),
          );

          Widget labeledField(String label, Widget child) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 10.5, height: 1.1, fontWeight: FontWeight.w600, color: ink)),
              const SizedBox(height: 7),
              child,
            ],
          );

          Widget pageHeader() => Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
            decoration: const BoxDecoration(color: ink, borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
            child: Column(children: [
              Row(children: [
                const Icon(Icons.receipt_long_outlined, color: gold, size: 25),
                const SizedBox(width: 9),
                Expanded(child: Text(
                  initialInvoice == null
                      ? (sale ? 'فاتورة مبيعات' : 'فاتورة مشتريات')
                      : (sale ? 'تعديل فاتورة مبيعات' : 'تعديل فاتورة مشتريات'),
                  style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold),
                )),
                Text('${pageIndex + 1} / 2', style: const TextStyle(color: gold, fontWeight: FontWeight.bold)),
              ]),
              const SizedBox(height: 5),
              Align(alignment: Alignment.centerRight, child: Text('رقم الفاتورة: $displayedInvoiceNumber', style: const TextStyle(color: Colors.white70, fontSize: 12))),
              const SizedBox(height: 9),
              ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: pageIndex == 0 ? .5 : 1, minHeight: 5, backgroundColor: Colors.white24, valueColor: const AlwaysStoppedAnimation<Color>(gold))),
            ]),
          );

          Widget detailsPage() => SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(color: cream, borderRadius: BorderRadius.circular(15), border: Border.all(color: gold.withOpacity(.55))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [const Icon(Icons.person_outline, color: gold), const SizedBox(width: 7), Text('بيانات ${sale ? 'العميل' : 'المورد'} والفاتورة', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: ink))]),
                const SizedBox(height: 12),
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(child: labeledField(sale ? 'العميل' : 'المورد', searchableDropdownField(
                    value: parties.contains(selectedParty) ? selectedParty : defaultParty,
                    options: parties,
                    decoration: fieldDecoration('', prefix: const Icon(Icons.person_outline, color: gold)),
                    hint: parties.isEmpty ? 'لا توجد أسماء مسجلة' : 'اختر ${sale ? 'العميل' : 'المورد'}',
                    onChanged: (value) => refresh(() {
                      selectedParty = value;
                      partyController.text = value ?? '';
                      if (sale && value == 'زبون نقدي') { payment = 'نقدي'; paidTouched = false; paidController.text = invoiceTotal.toString(); }
                    }),
                  ))),
                  const SizedBox(width: 6),
                  Padding(padding: const EdgeInsets.only(bottom: 2), child: IconButton.filledTonal(
                    tooltip: sale ? 'إضافة عميل جديد' : 'إضافة مورد جديد',
                    onPressed: () async {
                      final key = sale ? 'customers' : 'suppliers';
                      final added = await createPartyInline(key, sale ? 'إضافة عميل جديد' : 'إضافة مورد جديد');
                      if (added == null) return;
                      if (!parties.contains(added)) parties.add(added);
                      refresh(() { selectedParty = added; partyController.text = added; });
                    },
                    icon: const Icon(Icons.add),
                  )),
                ]),
                const SizedBox(height: 14),
                labeledField('تاريخ الفاتورة', TextField(controller: dateController, decoration: fieldDecoration('', prefix: const Icon(Icons.calendar_today_outlined, color: gold)))),
                const SizedBox(height: 14),
                labeledField(sale ? 'طريقة القبض' : 'طريقة الدفع', searchableDropdownField(
                  value: payment,
                  options: const ['نقدي', 'آجل'],
                  decoration: fieldDecoration('', prefix: const Icon(Icons.payments_outlined, color: gold)),
                  onChanged: (value) => refresh(() { payment = value ?? 'نقدي'; paidTouched = false; paidController.text = payment == 'آجل' ? '0' : invoiceTotal.toString(); }),
                )),
              ]),
            ),
          );

          Future<void> pickInvoiceItem() async {
            final searchController = TextEditingController();
            final chosen = await showDialog<String>(
              context: context,
              builder: (pickerContext) => StatefulBuilder(
                builder: (pickerContext, updatePicker) {
                  final query = searchController.text.trim().toLowerCase();
                  final filtered = items.where((entry) => invoiceChoice(entry).toLowerCase().contains(query)).toList();
                  return AlertDialog(
                    title: const Text('ابحث عن الصنف'),
                    content: SizedBox(
                      width: double.maxFinite,
                      height: MediaQuery.sizeOf(pickerContext).height * .58,
                      child: Column(children: [
                        TextField(
                          controller: searchController,
                          autofocus: true,
                          decoration: const InputDecoration(
                            hintText: 'اكتب اسم الصنف...',
                            prefixIcon: Icon(Icons.search),
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => updatePicker(() {}),
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: filtered.isEmpty
                              ? const Center(child: Text('لا توجد أصناف مطابقة'))
                              : ListView.separated(
                                  itemCount: filtered.length,
                                  separatorBuilder: (_, __) => const Divider(height: 1),
                                  itemBuilder: (context, index) {
                                    final choice = invoiceChoice(filtered[index]);
                                    return ListTile(
                                      dense: true,
                                      title: Text(choice),
                                      onTap: () => Navigator.pop(pickerContext, choice),
                                    );
                                  },
                                ),
                        ),
                      ]),
                    ),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(pickerContext), child: const Text('إلغاء')),
                      FilledButton.icon(
                        onPressed: () => Navigator.pop(pickerContext, '__ADD_NEW_ITEM__'),
                        icon: const Icon(Icons.add),
                        label: const Text('إضافة صنف جديد'),
                      ),
                    ],
                  );
                },
              ),
            );
            searchController.dispose();
            if (chosen == null) return;
            if (chosen == '__ADD_NEW_ITEM__') {
              final beforeCount = data['items']!.length;
              await addItem();
              if (data['items']!.length <= beforeCount) return;
              final addedRecord = data['items']!.last;
              final addedType = normalizeType(addedRecord['type']);
              final Map<String, dynamic> addedItem = {
                'name': addedRecord['name'],
                'type': addedType,
                'unit': addedRecord['unit'] ?? 'كغ',
                'minStock': n(addedRecord['minStock']),
              };
              final allowed = sale
                  ? <String>{'خام', 'جاهز', 'مصنّع'}
                  : <String>{'خام', 'جاهز', 'تغليف'};
              if (!allowed.contains(addedType)) {
                msg('تمت إضافة الصنف، لكن تصنيفه غير متاح في هذه الفاتورة');
                return;
              }
              if (!items.any((entry) => invoiceChoice(entry) == invoiceChoice(addedItem))) items.add(addedItem);
              final addedChoice = invoiceChoice(addedItem);
              final unitPrice = sale
                  ? defaultSalePrice(addedRecord['name'].toString(), addedType)
                  : defaultPurchasePrice(addedRecord['name'].toString(), addedType);
              refresh(() {
                selectedChoice = addedChoice;
                selectedUnit = addedItem['unit']?.toString() ?? 'كغ';
                priceController.text = unitPrice == 0 ? '' : unitPrice.toString();
              });
              return;
            }
            final item = itemFromInvoiceChoice(chosen, items);
            if (item == null) return;
            final name = item['name'].toString();
            final type = normalizeType(item['type']);
            final unitPrice = sale ? defaultSalePrice(name, type) : defaultPurchasePrice(name, type);
            final baseUnit = item['unit']?.toString() ?? 'كغ';
            refresh(() {
              selectedChoice = chosen;
              selectedUnit = baseUnit;
              priceController.text = unitPrice == 0 ? '' : unitPrice.toString();
            });
          }

          Widget productsPage() => Column(children: [
            Expanded(child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: cream, borderRadius: BorderRadius.circular(13), border: Border.all(color: gold.withOpacity(.65))),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(initialInvoice == null ? 'إضافة صنف إلى الفاتورة' : 'إضافة أو تعديل أصناف الفاتورة', style: const TextStyle(color: ink, fontWeight: FontWeight.bold, fontSize: 15)),
                    const SizedBox(height: 9),
                    // عرض اسم الصنف بعرض كامل، ثم توزيع بقية الحقول بمساحات
                    // كافية حتى لا يُقتطع النص أو قيمة الوحدة على شاشات الهاتف.
                    labeledField('اسم الصنف', Focus(
                      focusNode: itemFieldFocusNode,
                      child: InkWell(
                      onTap: pickInvoiceItem,
                      borderRadius: BorderRadius.circular(10),
                      child: InputDecorator(
                        decoration: fieldDecoration('').copyWith(
                          suffixIcon: const Icon(Icons.search, color: Color(0xFFB89550)),
                        ),
                        child: Text(
                          selectedChoice ?? 'اضغط للبحث واختيار الصنف',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: selectedChoice == null ? Colors.black54 : const Color(0xFF171717),
                          ),
                        ),
                      ),
                    ))),
                    const SizedBox(height: 10),
                    LayoutBuilder(builder: (context, constraints) {
                      final quantityField = labeledField('الكمية', TextField(
                        controller: quantityController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: fieldDecoration(''),
                        onTap: () {
                          quantityController.clear();
                          refresh(() {});
                        },
                        onChanged: (_) { refresh(() {}); },
                        style: const TextStyle(fontSize: 13),
                      ));
                      final unitField = labeledField('الوحدة', searchableDropdownField(
                        value: selectedUnits.any((u) => u['name'] == activeUnit) ? activeUnit : (selectedUnits.isNotEmpty ? selectedUnits.first['name'].toString() : null),
                        options: selectedUnits.map((u) => u['name'].toString()).toList(),
                        decoration: fieldDecoration(''),
                        onChanged: (unit) {
                          if (unit == null || chosenItem == null) return;
                          final item = findItem(chosenItem['name'].toString(), normalizeType(chosenItem['type']));
                          final factor = unitFactor(item, unit);
                          final basePrice = sale
                              ? defaultSalePrice(chosenItem['name'].toString(), normalizeType(chosenItem['type']))
                              : defaultPurchasePrice(chosenItem['name'].toString(), normalizeType(chosenItem['type']));
                          refresh(() {
                            selectedUnit = unit;
                            priceController.text = basePrice == 0 ? '' : (basePrice / factor).toString();
                          });
                        },
                      ));
                      final priceField = labeledField('سعر الوحدة', TextField(
                        controller: priceController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: fieldDecoration(''),
                        onChanged: (_) { refresh(() {}); },
                        style: const TextStyle(fontSize: 13),
                      ));
                      if (constraints.maxWidth < 360) {
                        return Column(children: [
                          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(flex: 2, child: quantityField),
                            const SizedBox(width: 9),
                            Expanded(flex: 3, child: unitField),
                          ]),
                          const SizedBox(height: 9),
                          priceField,
                        ]);
                      }
                      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(flex: 2, child: quantityField),
                        const SizedBox(width: 9),
                        Expanded(flex: 3, child: unitField),
                        const SizedBox(width: 9),
                        Expanded(flex: 3, child: priceField),
                      ]);
                    }),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11), decoration: BoxDecoration(color: gold.withOpacity(.12), borderRadius: BorderRadius.circular(9)), child: Text('القيمة: ${money(entryTotal)}', style: const TextStyle(fontWeight: FontWeight.bold, color: ink)))),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: () {
                          final item = chosenItem;
                          if (item == null || quantity <= 0 || price <= 0) { msg('اختر الصنف وأدخل كمية وسعر صحيحين'); return; }

                          // التحقق من المخزون عند إضافة الصنف إلى فاتورة البيع،
                          // مع احتساب الكميات التي أضيفت مسبقاً إلى الفاتورة نفسها.
                          if (sale) {
                            final itemName = item['name'].toString();
                            final itemType = normalizeType(item['type']);
                            final requestedBaseQuantity = quantity / activeFactor;
                            final alreadyAdded = lines.where((line) =>
                              line['name'] == itemName &&
                              normalizeType(line['type']) == itemType
                            ).fold<double>(0, (sum, line) =>
                              sum + (line.containsKey('baseQuantity')
                                ? n(line['baseQuantity'])
                                : n(line['quantity'])
                              )
                            );
                            final available = stock(itemName, itemType) - alreadyAdded;
                            if (available <= 0.0000001) {
                              msg('المادة غير متوفرة في المخزون: $itemName');
                              return;
                            }
                            if (requestedBaseQuantity > available + 0.0000001) {
                              msg('الكمية المطلوبة من $itemName غير متوفرة. المتاح: ${available.toStringAsFixed(3)}');
                              return;
                            }
                          }

                          refresh(() {
                            lines.add({
                              'name': item['name'],
                              'type': normalizeType(item['type']),
                              'unit': activeUnit.isEmpty ? (item['unit'] ?? 'كغ') : activeUnit,
                              'baseUnit': item['unit'] ?? 'كغ',
                              'unitFactor': activeFactor,
                              'quantity': quantity,
                              'baseQuantity': quantity / activeFactor,
                              'price': price,
                              'total': entryTotal,
                            });
                            selectedChoice = null;
                            selectedUnit = null;
                            quantityController.text = '1';
                            priceController.clear();
                          });
                          itemFieldFocusNode.requestFocus();
                        },
                        icon: const Icon(Icons.add), label: const Text('إضافة للفاتورة'),
                        style: FilledButton.styleFrom(backgroundColor: ink, foregroundColor: gold, padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 14, vertical: 12)),
                      ),
                    ]),
                  ]),
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(13), border: Border.all(color: gold.withOpacity(.55))),
                  child: Column(children: [
                    Container(width: double.infinity, padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: ink, borderRadius: const BorderRadius.vertical(top: Radius.circular(12))), child: Text('الأصناف المضافة (${lines.length})', style: const TextStyle(color: gold, fontWeight: FontWeight.bold))),
                    if (lines.isNotEmpty) Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      color: gold.withOpacity(.10),
                      child: const Row(children: [
                        Expanded(flex: 4, child: Text('الصنف', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                        Expanded(flex: 2, child: Text('الكمية/الوحدة', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10))),
                        Expanded(flex: 2, child: Text('سعر الوحدة', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10))),
                        Expanded(flex: 2, child: Text('القيمة', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                        SizedBox(width: 58),
                      ]),
                    ),
                    if (lines.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('لم تتم إضافة أصناف بعد', style: TextStyle(color: Colors.black54)))
                    else ...List.generate(lines.length, (index) {
                      final line = lines[index];
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: gold.withOpacity(.2)))),
                        child: Row(children: [
                          Expanded(flex: 4, child: Text(line['name'].toString(), maxLines: 3, softWrap: true, overflow: TextOverflow.visible, style: const TextStyle(fontWeight: FontWeight.w600))),
                          Expanded(flex: 2, child: Text('${line['quantity']} ${line['unit']}', maxLines: 2, softWrap: true, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11))),
                          Expanded(flex: 2, child: Text(money(n(line['price'])), maxLines: 2, softWrap: true, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11))),
                          Expanded(flex: 2, child: Text(money(n(line['total'])), maxLines: 2, softWrap: true, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11))),
                          SizedBox(width: 58, child: Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 28, minHeight: 30),
                              tooltip: 'تعديل الكمية والوحدة والسعر',
                              onPressed: () async {
                                final line = Map<String, dynamic>.from(lines[index]);
                                final lineItem = findItem(line['name'].toString(), normalizeType(line['type']));
                                final availableUnits = itemUnits(lineItem);
                                final unitNames = availableUnits.map((u) => u['name'].toString()).toList();
                                final currentUnit = line['unit']?.toString() ?? line['baseUnit']?.toString() ?? 'كغ';
                                if (!unitNames.contains(currentUnit)) unitNames.add(currentUnit);
                                final edited = await form(
                                  title: 'تعديل صنف الفاتورة',
                                  fields: [
                                    FormInput('quantity', 'الكمية', initial: line['quantity']?.toString() ?? '', numeric: true),
                                    FormInput('unit', 'الوحدة', options: unitNames, initial: currentUnit),
                                    FormInput('price', 'سعر الوحدة', initial: line['price']?.toString() ?? '', numeric: true),
                                  ],
                                );
                                if (edited == null) return;
                                final newQuantity = n(edited['quantity']);
                                final enteredPrice = n(edited['price']);
                                final newUnit = edited['unit'] ?? currentUnit;
                                final oldFactor = n(line['unitFactor']) > 0 ? n(line['unitFactor']) : 1.0;
                                final factor = newUnit == currentUnit
                                    ? oldFactor
                                    : unitFactor(lineItem, newUnit);
                                final oldPrice = n(line['price']);
                                final newPrice = newUnit != currentUnit && (enteredPrice - oldPrice).abs() < 0.000001
                                    ? (oldPrice * oldFactor / factor)
                                    : enteredPrice;
                                if (newQuantity <= 0 || newPrice <= 0 || factor <= 0) {
                                  msg('تحقق من الكمية والسعر والوحدة');
                                  return;
                                }
                                refresh(() {
                                  lines[index] = {
                                    ...line,
                                    'unit': newUnit,
                                    'unitFactor': factor,
                                    'quantity': newQuantity,
                                    'baseQuantity': newQuantity / factor,
                                    'price': newPrice,
                                    'total': newQuantity * newPrice,
                                  };
                                });
                              },
                              icon: const Icon(Icons.edit_outlined, color: Color(0xFFB89550), size: 18),
                            ),
                            IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 28, minHeight: 30),
                              tooltip: 'حذف',
                              onPressed: () => refresh(() => lines.removeAt(index)),
                              icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                            ),
                          ])),
                        ]),
                      );
                    }),
                    Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12), decoration: BoxDecoration(color: gold.withOpacity(.13), borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12))), child: Row(children: [const Expanded(child: Text('المجموع الإجمالي', style: TextStyle(fontWeight: FontWeight.bold, color: ink, fontSize: 15)),), Text(money(invoiceTotal), style: const TextStyle(fontWeight: FontWeight.bold, color: ink, fontSize: 17))])),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(child: labeledField('الدفعة', TextField(controller: paidController, readOnly: payment == 'نقدي' || (sale && selectedParty == 'زبون نقدي'), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: fieldDecoration(''), onChanged: (_) { paidTouched = true; refresh(() {}); }))),
                      const SizedBox(width: 10),
                      Expanded(child: labeledField('الباقي', InputDecorator(decoration: fieldDecoration(''), child: Text(money(remainingValue), style: const TextStyle(fontWeight: FontWeight.bold))))),
                    ]),
                    const SizedBox(height: 5),
                    Align(alignment: Alignment.centerRight, child: Text('أدخل المبلغ المقبوض/المدفوع فعلياً. الباقي يُسجل ضمن الديون.', style: TextStyle(color: Colors.black54, fontSize: 11))),
                  ]),
                ),
              ]),
            )),
          ]);

          return Dialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: SizedBox(
              width: screen.width,
              height: screen.height * .91,
              child: Column(children: [
                pageHeader(),
                Expanded(child: pageIndex == 0 ? detailsPage() : productsPage()),
                Padding(padding: const EdgeInsets.fromLTRB(10, 6, 10, 10), child: Row(children: [
                  if (pageIndex == 1) ...[
                    Expanded(child: OutlinedButton.icon(onPressed: () => refresh(() => pageIndex = 0), icon: const Icon(Icons.arrow_back), label: const Text('السابق'), style: OutlinedButton.styleFrom(foregroundColor: ink, side: const BorderSide(color: gold)))),
                    const SizedBox(width: 8),
                    Expanded(child: FilledButton.icon(
                      onPressed: () {
                        if (!sale && (selectedParty == null || selectedParty!.trim().isEmpty)) { msg('اختر المورد من القائمة'); refresh(() => pageIndex = 0); return; }
                        if (dateController.text.trim().isEmpty) { msg('أدخل تاريخ الفاتورة'); return; }
                        if (lines.isEmpty) { msg('أضف صنفاً واحداً على الأقل'); return; }
                        final effectiveParty = (selectedParty ?? '').trim().isEmpty
                            ? defaultParty
                            : selectedParty!.trim();
                        final totalNow = lines.fold<double>(0, (sum, row) => sum + n(row['total']));
                        final paidNow = (sale && effectiveParty == 'زبون نقدي') ? totalNow : n(paidController.text);
                        if (paidNow < 0 || paidNow > totalNow + 0.000001) { msg('الدفعة يجب أن تكون بين صفر وإجمالي الفاتورة'); return; }
                        if (!sale && payment == 'نقدي') {
                          // عند إنشاء فاتورة جديدة نتحقق من كامل قيمتها.
                          // عند تعديل فاتورة قائمة نعيد احتساب دفعتها القديمة مؤقتاً،
                          // حتى يُطلب من الصندوق تغطية الزيادة فقط.
                          double previousPaid = 0;
                          if (initialInvoice != null) {
                            final oldRows = (initialInvoice['rows'] as List? ?? const [])
                                .whereType<Map>()
                                .toList();
                            final oldTotal = oldRows.fold<double>(
                              0, (sum, row) => sum + n(row['total']),
                            );
                            final storedPaid = initialInvoice['paidAmount'];
                            if (storedPaid != null && n(storedPaid) > 0) {
                              previousPaid = n(storedPaid);
                            } else if (initialInvoice['payment'] != 'آجل') {
                              previousPaid = oldTotal;
                            }
                          }
                          final availableForEdit = cashBalance + previousPaid;
                          if (paidNow > availableForEdit + 0.000001) {
                            msg('رصيد الصندوق غير كافٍ. المتاح بعد احتساب دفعة الفاتورة السابقة: ${money(availableForEdit)}، والمطلوب: ${money(paidNow)}');
                            refresh(() => pageIndex = 0);
                            return;
                          }
                        }
                        Navigator.pop(dialogContext, {'party': effectiveParty, 'date': dateController.text.trim(), 'payment': paidNow >= totalNow - 0.000001 ? 'نقدي' : 'آجل', 'paidAmount': paidNow, 'balance': totalNow - paidNow, 'lines': lines.map((e) => Map<String, dynamic>.from(e)).toList(), 'printAfterSave': false});
                      },
                      icon: const Icon(Icons.save_outlined), label: const Text('حفظ الفاتورة'),
                      style: FilledButton.styleFrom(backgroundColor: ink, foregroundColor: gold),
                    )),
                    if (sale) ...[
                      const SizedBox(width: 8),
                      Expanded(child: FilledButton.icon(
                        onPressed: () {
                          if (dateController.text.trim().isEmpty) { msg('أدخل تاريخ الفاتورة'); return; }
                          if (lines.isEmpty) { msg('أضف صنفاً واحداً على الأقل'); return; }
                          final effectiveParty = (selectedParty ?? '').trim().isEmpty
                              ? defaultParty
                              : selectedParty!.trim();
                          final totalNow = lines.fold<double>(0, (sum, row) => sum + n(row['total']));
                          final paidNow = (effectiveParty == 'زبون نقدي') ? totalNow : n(paidController.text);
                          if (paidNow < 0 || paidNow > totalNow + 0.000001) { msg('الدفعة يجب أن تكون بين صفر وإجمالي الفاتورة'); return; }
                          Navigator.pop(dialogContext, {'party': effectiveParty, 'date': dateController.text.trim(), 'payment': paidNow >= totalNow - 0.000001 ? 'نقدي' : 'آجل', 'paidAmount': paidNow, 'balance': totalNow - paidNow, 'lines': lines.map((e) => Map<String, dynamic>.from(e)).toList(), 'printAfterSave': true});
                        },
                        icon: const Icon(Icons.print), label: const Text('طباعة وحفظ'),
                        style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: ink),
                      )),
                    ],
                  ] else ...[
                    Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء'), style: OutlinedButton.styleFrom(foregroundColor: ink, side: const BorderSide(color: gold)))),
                    const SizedBox(width: 8),
                    Expanded(child: FilledButton.icon(onPressed: () { if (!sale && (selectedParty == null || selectedParty!.trim().isEmpty)) { msg('اختر المورد من القائمة'); return; } if (dateController.text.trim().isEmpty) { msg('أدخل تاريخ الفاتورة'); return; } refresh(() => pageIndex = 1); }, icon: const Icon(Icons.arrow_forward), label: const Text('التالي: الأصناف'), style: FilledButton.styleFrom(backgroundColor: ink, foregroundColor: gold))),
                  ],
                ])),
              ]),
            ),
          );
        },
      ),
    );
    partyController.dispose();
    dateController.dispose();
    quantityController.dispose();
    itemFieldFocusNode.dispose();
    priceController.dispose();
    paidController.dispose();
    return result;
  }

  Future<void> addPurchase() async {
    final items = availableItemsForInvoice(sale: false);
    if (items.isEmpty) {
      msg('أضف الأصناف من صفحة الأصناف أولاً');
      return;
    }

    final invoice = await invoiceEditor(
      items: items,
      sale: false,
    );
    if (invoice == null) return;
    final header = invoice;
    final cashPaid = n(header['paidAmount']);
    if (cashPaid > 0 && !ensureCashAvailable(cashPaid)) return;
    final linesFromDialog = (invoice['lines'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final lines = <Map<String, dynamic>>[];
    for (final selectedLine in linesFromDialog) {
      if (selectedLine['type'] == 'تغليف') {
        final conversion = await form(
          title: 'إعداد تحويل مادة التغليف: ${selectedLine['name']}',
          fields: [
            FormInput('usageUnit', 'وحدة الاستهلاك',
                options: const ['قطعة', 'علبة', 'كرتونة'], initial: 'قطعة'),
            FormInput('conversionFactor', 'كم وحدة استهلاك في وحدة الشراء؟', numeric: true),
          ],
        );
        if (conversion == null) return;
        final factor = n(conversion['conversionFactor']);
        if (factor <= 0) {
          msg('أدخل معامل تحويل صحيحاً');
          return;
        }
        selectedLine['usageUnit'] = conversion['usageUnit'];
        selectedLine['conversionFactor'] = factor;
      }
      lines.add(selectedLine);
    }
    if (lines.isEmpty) return;

    final invoiceNumber = nextInvoiceNumber('purchases');
    final invoiceId = newInvoiceId('PUR');
    final createdAt = DateTime.now().toIso8601String();
    final invoiceTotal =
        lines.fold<double>(0, (sum, row) => sum + n(row['total']));
    final party = (header['party'] ?? '').trim().isEmpty
        ? 'مورد عام'
        : header['party']!.trim();

    final invoiceRows = lines
        .map((line) => <String, dynamic>{
              ...line,
              'payment': header['payment'],
              'paidAmount': n(header['paidAmount']),
              'balance': n(header['balance']),
              'party': party,
              'date': header['date'],
              'createdAt': createdAt,
              'invoiceId': invoiceId,
              'invoiceNumber': invoiceNumber,
              'invoiceTotal': invoiceTotal,
            })
        .toList();
    setState(() => data['purchases']!.addAll(invoiceRows));
    await saveData();

    if (n(header['balance']) > 0.000001) {
      await addRecord('debts', {
        'direction': 'out',
        'party': party,
        'amount': invoiceTotal,
        'remaining': n(header['balance']),
        'invoiceId': invoiceId,
        'invoiceNumber': invoiceNumber,
        'note': 'فاتورة مشتريات رقم $invoiceNumber',
        'date': header['date'],
      });
    }

    msg('تم تسجيل فاتورة المشتريات رقم $invoiceNumber');
  }

  Future<void> addSale() async {
    final items = availableItemsForInvoice(sale: true);
    if (items.isEmpty) {
      msg('لا توجد أصناف متاحة للبيع');
      return;
    }

    final invoice = await invoiceEditor(
      items: items,
      sale: true,
    );
    if (invoice == null) return;
    final header = invoice;
    final lines = (invoice['lines'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final soldTotals = <String, double>{};
    for (final line in lines) {
      final key = '${line['name']}|${line['type']}';
      soldTotals[key] = (soldTotals[key] ?? 0) + (line.containsKey('baseQuantity') ? n(line['baseQuantity']) : n(line['quantity']));
    }
    for (final entry in soldTotals.entries) {
      final parts = entry.key.split('|');
      final available = stock(parts[0], parts[1]);
      if (entry.value > available + 0.0000001) {
        msg('الكمية غير كافية من ${parts[0]}. المتوفر: ${available.toStringAsFixed(2)}');
        return;
      }
    }
    if (lines.isEmpty) return;

    final packagingTotals = <String, double>{};
    for (final line in lines) {
      final used = line['packaging'];
      if (used is! List) continue;
      for (final package in used) {
        if (package is! Map) continue;
        final packageName = package['name'].toString();
        packagingTotals[packageName] =
            (packagingTotals[packageName] ?? 0) + n(package['quantity']);
      }
    }
    for (final entry in packagingTotals.entries) {
      final availablePackaging = stock(entry.key, 'تغليف');
      if (entry.value > availablePackaging + 0.0000001) {
        msg('مخزون التغليف غير كافٍ من ${entry.key}. المتوفر: $availablePackaging');
        return;
      }
    }

    final invoiceNumber = nextInvoiceNumber('sales');
    final invoiceId = newInvoiceId('SAL');
    final createdAt = DateTime.now().toIso8601String();
    final invoiceTotal =
        lines.fold<double>(0, (sum, row) => sum + n(row['total']));
    final party = (header['party'] ?? '').trim().isEmpty
        ? 'زبون نقدي'
        : header['party']!.trim();
    final previousBalance = party == 'زبون نقدي' ? 0.0 : partyBalance(party, 'in');

    final invoiceRows = lines
        .map((line) => <String, dynamic>{
              ...line,
              'payment': header['payment'],
              'paidAmount': n(header['paidAmount']),
              'balance': n(header['balance']),
              'previousBalance': previousBalance,
              'party': party,
              'date': header['date'],
              'createdAt': createdAt,
              'invoiceId': invoiceId,
              'invoiceNumber': invoiceNumber,
              'invoiceTotal': invoiceTotal,
            })
        .toList();
    setState(() => data['sales']!.addAll(invoiceRows));
    await saveData();

    if (n(header['balance']) > 0.000001 && party != 'زبون نقدي') {
      await addRecord('debts', {
        'direction': 'in',
        'party': party,
        'amount': invoiceTotal,
        'remaining': n(header['balance']),
        'invoiceId': invoiceId,
        'invoiceNumber': invoiceNumber,
        'note': 'فاتورة مبيعات رقم $invoiceNumber',
        'date': header['date'],
      });
    }

    msg('تم تسجيل فاتورة المبيعات رقم $invoiceNumber');

    // الطباعة تتم بعد حفظ الفاتورة وتسجيل حركاتها، ولا تعيد إنشاء أي حركة.
    if (header['printAfterSave'] == true) {
      await printSalesInvoice({
        'invoiceId': invoiceId,
        'invoiceNumber': invoiceNumber,
        'party': party,
        'date': header['date'],
        'createdAt': createdAt,
        'payment': header['payment'],
        'paidAmount': n(header['paidAmount']),
        'balance': n(header['balance']),
        'previousBalance': previousBalance,
        'rows': invoiceRows,
      }, a4Pdf: settings['invoiceDefaultPrintFormat'] == 'a4');
    }
  }

  // ---------------- الوصفات ----------------

  Future<List<Map<String, dynamic>>?> recipeIngredientsEditor({
    List<Map<String, dynamic>> initialIngredients = const [],
  }) async {
    final available = stockItems
        .where((item) => normalizeType(item['type']) != 'تغليف')
        .map((item) => Map<String, dynamic>.from(item))
        .toList();

    for (final ingredient in initialIngredients) {
      final name = ingredient['name']?.toString() ?? '';
      final type = normalizeType(ingredient['type']);
      if (name.isEmpty) continue;
      if (!available.any((item) => item['name'] == name && normalizeType(item['type']) == type)) {
        available.add({
          'name': name,
          'type': type,
          'unit': ingredient['baseUnit'] ?? ingredient['unit'] ?? 'كغ',
        });
      }
    }

    if (available.isEmpty) {
      msg('أدخل مشتريات أو سجّل إنتاجاً أولاً');
      return null;
    }

    String label(Map<String, dynamic> item) =>
        '${item['name']} — ${normalizeType(item['type'])}';

    final rows = <Map<String, dynamic>>[];
    for (final ingredient in initialIngredients) {
      final name = ingredient['name']?.toString() ?? '';
      final type = normalizeType(ingredient['type']);
      final index = available.indexWhere((item) => item['name'] == name && normalizeType(item['type']) == type);
      if (index < 0) continue;
      rows.add({
        'selected': index.toString(),
        'controller': TextEditingController(text: n(ingredient['quantity']).toString()),
        'unit': ingredient['unit']?.toString() ?? available[index]['unit']?.toString() ?? 'كغ',
        'savedFactor': n(ingredient['unitFactor']) > 0 ? n(ingredient['unitFactor']) : 1.0,
      });
    }
    if (rows.isEmpty) {
      rows.add({
        'selected': '0',
        'controller': TextEditingController(),
        'unit': available.first['unit']?.toString() ?? 'كغ',
        'savedFactor': 1.0,
      });
    }

    final result = await showDialog<List<Map<String, dynamic>>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('مكونات الوصفة'),
          content: SizedBox(
            width: 460,
            height: 480,
            child: Column(
              children: [
                const Text('اختر المادة والكمية والوحدة في النافذة نفسها.'),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, index) {
                      final row = rows[index];
                      final selectedIndex = int.tryParse(row['selected'].toString()) ?? 0;
                      final safeIndex = selectedIndex >= 0 && selectedIndex < available.length ? selectedIndex : 0;
                      final item = available[safeIndex];
                      final definition = findItem(item['name'].toString(), normalizeType(item['type']));
                      final unitOptions = itemUnits(definition);
                      if (unitOptions.isEmpty) unitOptions.add({'name': item['unit']?.toString() ?? 'كغ', 'factor': 1.0});
                      final currentUnit = row['unit']?.toString() ?? item['unit']?.toString() ?? 'كغ';
                      if (!unitOptions.any((entry) => entry['name'] == currentUnit)) {
                        unitOptions.add({'name': currentUnit, 'factor': n(row['savedFactor']) > 0 ? n(row['savedFactor']) : 1.0});
                      }
                      return Card(
                        margin: const EdgeInsets.only(bottom: 9),
                        child: Padding(
                          padding: const EdgeInsets.all(9),
                          child: Column(
                            children: [
                              Row(children: [
                                Expanded(
                                  child: searchableDropdownField(
                                    value: safeIndex.toString(),
                                    options: List.generate(available.length, (i) => i.toString()),
                                    labels: {for (final entry in available.asMap().entries) entry.key.toString(): label(entry.value)},
                                    decoration: const InputDecoration(labelText: 'المادة', border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 9, vertical: 9)),
                                    onChanged: (value) {
                                      if (value == null) return;
                                      final nextIndex = int.tryParse(value) ?? 0;
                                      if (nextIndex < 0 || nextIndex >= available.length) return;
                                      final nextItem = available[nextIndex];
                                      final nextUnits = itemUnits(findItem(nextItem['name'].toString(), normalizeType(nextItem['type'])));
                                      if (nextUnits.isEmpty) nextUnits.add({'name': nextItem['unit']?.toString() ?? 'كغ', 'factor': 1.0});
                                      refresh(() {
                                        row['selected'] = value;
                                        row['unit'] = nextItem['unit']?.toString() ?? 'كغ';
                                        row['savedFactor'] = nextUnits.isNotEmpty ? n(nextUnits.first['factor']) : 1.0;
                                      });
                                    },
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'حذف المكون',
                                  onPressed: () {
                                    if (rows.length == 1) {
                                      (row['controller'] as TextEditingController).clear();
                                      return;
                                    }
                                    (row['controller'] as TextEditingController).dispose();
                                    refresh(() => rows.removeAt(index));
                                  },
                                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                                ),
                              ]),
                              const SizedBox(height: 8),
                              Row(children: [
                                Expanded(
                                  flex: 3,
                                  child: TextField(
                                    controller: row['controller'] as TextEditingController,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    decoration: const InputDecoration(labelText: 'الكمية', border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 9, vertical: 12)),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 2,
                                  child: searchableDropdownField(
                                    value: unitOptions.any((entry) => entry['name'] == currentUnit) ? currentUnit : unitOptions.first['name'].toString(),
                                    options: unitOptions.map((entry) => entry['name'].toString()).toList(),
                                    decoration: const InputDecoration(labelText: 'الوحدة', border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 9, vertical: 12)),
                                    onChanged: (value) {
                                      if (value == null) return;
                                      final configured = itemUnits(definition).any((entry) => entry['name'] == value);
                                      final saved = unitOptions.firstWhere((entry) => entry['name'] == value);
                                      final factor = configured ? unitFactor(definition, value) : n(saved['factor']);
                                      refresh(() {
                                        row['unit'] = value;
                                        row['savedFactor'] = factor > 0 ? factor : 1.0;
                                      });
                                    },
                                  ),
                                ),
                              ]),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => refresh(() => rows.add({
                      'selected': '0',
                      'controller': TextEditingController(),
                      'unit': available.first['unit']?.toString() ?? 'كغ',
                      'savedFactor': 1.0,
                    })),
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة مكوّن'),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                final ingredients = <Map<String, dynamic>>[];
                for (final row in rows) {
                  final index = int.tryParse(row['selected'].toString());
                  if (index == null || index < 0 || index >= available.length) {
                    msg('اختر مادة صحيحة');
                    return;
                  }
                  final quantity = n((row['controller'] as TextEditingController).text);
                  final item = available[index];
                  final unit = row['unit']?.toString() ?? item['unit']?.toString() ?? 'كغ';
                  final definition = findItem(item['name'].toString(), normalizeType(item['type']));
                  final configuredUnits = itemUnits(definition);
                  final hasConfiguredUnit = configuredUnits.any((entry) => entry['name'] == unit);
                  final savedFactor = n(row['savedFactor']);
                  final configuredFactor = hasConfiguredUnit ? unitFactor(definition, unit) : 1.0;
                  final factor = savedFactor > 0 ? savedFactor : configuredFactor;
                  if (quantity <= 0 || factor <= 0) {
                    msg('أدخل كمية ووحدة صحيحتين لكل مكوّن');
                    return;
                  }
                  ingredients.add({
                    'name': item['name'],
                    'type': normalizeType(item['type']),
                    'quantity': quantity,
                    'unit': unit,
                    'unitFactor': factor,
                    'baseUnit': item['unit'] ?? 'كغ',
                    'baseQuantity': quantity / factor,
                  });
                }
                if (ingredients.isEmpty) {
                  msg('يجب إضافة مكوّن واحد على الأقل');
                  return;
                }
                Navigator.pop(dialogContext, ingredients);
              },
              child: const Text('حفظ المكونات'),
            ),
          ],
        ),
      ),
    );

    for (final row in rows) {
      (row['controller'] as TextEditingController).dispose();
    }
    return result;
  }

  Future<void> addRecipe() async {
    final manufacturedNames = data['items']!
        .where((item) => normalizeType(item['type']) == 'مصنّع')
        .map((item) => item['name'].toString())
        .where((name) => name.trim().isNotEmpty)
        .toSet()
        .toList();
    if (manufacturedNames.isEmpty) {
      msg('أضف الأصناف المصنعة من صفحة الأصناف أولاً');
      return;
    }
    final v = await form(
      title: 'بيانات الوصفة',
      fields: [
        FormInput('name', 'اسم المنتج المصنع', options: manufacturedNames),
        FormInput('baseOutput', 'كمية الناتج المرجعية (بالوحدة الأساسية للصنف)', numeric: true),
      ],
    );
    if (v == null) return;
    final name = (v['name'] ?? '').trim();
    final isRawCakeRecipe = name == 'كيك خام';
    final recipeOutputUnit = findItem(name, 'مصنّع')?['unit']?.toString() ?? (isRawCakeRecipe ? 'سم²' : defaultUnit);
    final baseOutput = isRawCakeRecipe ? 2400.0 : n(v['baseOutput']);
    if (name.isEmpty || baseOutput <= 0) {
      msg('كمية الناتج المرجعية يجب أن تكون أكبر من صفر');
      return;
    }
    if (data['recipes']!.any((recipe) => recipe['name'] == name)) {
      msg('توجد وصفة بهذا الاسم مسبقاً');
      return;
    }
    final ingredients = await recipeIngredientsEditor();
    if (ingredients == null) return;
    await addRecord('recipes', {
      'name': name,
      'unit': recipeOutputUnit,
      'baseOutput': baseOutput,
      'quantity': baseOutput,
      'ingredients': ingredients,
      'isRawCake': isRawCakeRecipe,
      'date': today(),
    });
    msg('تم حفظ الوصفة ومكوناتها');
  }

  Future<void> editRecipe(Map<String, dynamic> recipe) async {
    final manufacturedNames = data['items']!
        .where((item) => normalizeType(item['type']) == 'مصنّع')
        .map((item) => item['name'].toString())
        .where((name) => name.trim().isNotEmpty)
        .toSet()
        .toList();
    final oldName = recipe['name']?.toString() ?? '';
    if (oldName.isNotEmpty && !manufacturedNames.contains(oldName)) manufacturedNames.insert(0, oldName);
    if (manufacturedNames.isEmpty) {
      msg('أضف الأصناف المصنعة من صفحة الأصناف أولاً');
      return;
    }
    final details = await form(
      title: 'تعديل بيانات الوصفة',
      fields: [
        FormInput('name', 'اسم المنتج المصنع', options: manufacturedNames, initial: oldName),
        FormInput('baseOutput', 'كمية الناتج المرجعية (بالوحدة الأساسية للصنف)', initial: (recipe['baseOutput'] ?? recipe['quantity'] ?? '').toString(), numeric: true),
      ],
    );
    if (details == null) return;
    final newName = (details['name'] ?? '').trim();
    final isRawCakeRecipe = newName == 'كيك خام';
    final recipeOutputUnit = findItem(newName, 'مصنّع')?['unit']?.toString() ?? (isRawCakeRecipe ? 'سم²' : recipe['unit']?.toString() ?? defaultUnit);
    final baseOutput = isRawCakeRecipe ? 2400.0 : n(details['baseOutput']);
    if (newName.isEmpty || baseOutput <= 0) {
      msg('أدخل اسم الوصفة وكمية ناتج صحيحة');
      return;
    }
    if (data['recipes']!.any((other) => !identical(other, recipe) && other['name'] == newName)) {
      msg('توجد وصفة أخرى بالاسم نفسه');
      return;
    }
    final oldIngredients = (recipe['ingredients'] is List)
        ? (recipe['ingredients'] as List).whereType<Map>().map((entry) => Map<String, dynamic>.from(entry)).toList()
        : <Map<String, dynamic>>[];
    final ingredients = await recipeIngredientsEditor(initialIngredients: oldIngredients);
    if (ingredients == null) return;
    setState(() {
      recipe['name'] = newName;
      recipe['unit'] = recipeOutputUnit;
      recipe['baseOutput'] = baseOutput;
      recipe['quantity'] = baseOutput;
      recipe['ingredients'] = ingredients;
      recipe['isRawCake'] = isRawCakeRecipe;
      recipe['updatedDate'] = today();
      if (oldName != newName) {
        for (final production in data['productions']!) {
          if (production['name'] == oldName) production['name'] = newName;
        }
      }
    });
    await saveData();
    msg('تم تعديل الوصفة ومكوناتها');
  }

  Future<void> deleteRecipe(Map<String, dynamic> recipe) async {
    final name = recipe['name']?.toString() ?? 'هذه الوصفة';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تأكيد حذف الوصفة'),
        content: Text('هل تريد حذف وصفة "$name"؟ لن تُحذف سجلات التصنيع السابقة.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حذف')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => data['recipes']!.remove(recipe));
    await saveData();
    msg('تم حذف الوصفة مع الاحتفاظ بسجلات التصنيع السابقة');
  }

  // ---------------- التصنيع ----------------

  Future<void> addProduction({Map<String, dynamic>? existing, String? presetRecipeName}) async {
    final recipes = data['recipes']!
        .where((r) => r['ingredients'] is List && (r['ingredients'] as List).isNotEmpty)
        .toList();
    if (existing != null && !recipes.any((r) => r['name'] == existing['name'])) {
      recipes.add({
        'name': existing['name'], 'unit': existing['unit'] ?? defaultUnit,
        'baseOutput': existing['quantity'], 'ingredients': existing['consumed'] ?? [],
      });
    }
    if (recipes.isEmpty) {
      msg('أنشئ وصفة تحتوي على مكونات أولاً');
      return;
    }

    Map<String, String>? recipeChoice;
    if (presetRecipeName == null) {
      recipeChoice = await form(
        title: 'اختيار وصفة التصنيع',
        fields: [
          FormInput('recipe', 'الوصفة',
              options: recipes.map((r) => r['name'].toString()).toList(),
              initial: existing?['name']?.toString()),
        ],
      );
      if (recipeChoice == null) return;
    } else if (!recipes.any((r) => r['name'] == presetRecipeName)) {
      msg('الوصفة المرتبطة بهذا القالب غير موجودة؛ عدّل ربط الوصفة أولاً');
      return;
    }

    final selectedRecipeName = presetRecipeName ?? recipeChoice!['recipe'];
    final recipe = recipes.firstWhere((r) => r['name'] == selectedRecipeName);
    final isRawCakeRecipe = recipe['isRawCake'] == true || recipe['name'] == 'كيك خام';
    final outputItem = findItem(recipe['name'].toString(), 'مصنّع');
    final outputBaseUnit = outputItem?['unit']?.toString() ?? recipe['unit']?.toString() ?? defaultUnit;
    final outputUnits = isRawCakeRecipe
        ? <Map<String, dynamic>>[]
        : itemUnits(outputItem).isNotEmpty
            ? itemUnits(outputItem)
            : <Map<String, dynamic>>[{'name': outputBaseUnit, 'factor': 1.0}];
    final existingOutputUnit = existing?['outputUnit']?.toString() ?? outputBaseUnit;
    final selected = await form(
      title: isRawCakeRecipe ? 'إنتاج الكيك الخام' : 'كمية وتفاصيل التصنيع',
      fields: [
        FormInput('quantity', isRawCakeRecipe ? 'عدد الصواني (60 × 40 سم)' : 'كمية الناتج الفعلية', numeric: true,
            initial: isRawCakeRecipe
                ? (n(existing?['quantity']) > 0 ? (n(existing?['quantity']) / 2400).toString() : '1')
                : n(existing?['outputQuantity'] ?? existing?['quantity'] ?? recipe['baseOutput']).toString()),
        if (!isRawCakeRecipe)
          FormInput('outputUnit', 'وحدة الناتج', options: outputUnits.map((entry) => entry['name'].toString()).toList(), initial: outputUnits.any((entry) => entry['name'] == existingOutputUnit) ? existingOutputUnit : outputBaseUnit),
        FormInput('note', 'ملاحظات', initial: existing?['note']?.toString() ?? '', required: false),
        FormInput('date', 'تاريخ التصنيع', initial: existing?['date']?.toString() ?? today(), isDate: true),
      ],
    );
    if (selected == null) return;

    final enteredOutput = n(selected['quantity']);
    final selectedOutputUnit = isRawCakeRecipe ? 'سم²' : (selected['outputUnit'] ?? outputBaseUnit);
    final configuredOutputFactor = isRawCakeRecipe ? 1.0 : (outputUnits.firstWhere((entry) => entry['name'] == selectedOutputUnit, orElse: () => {'factor': 1.0})['factor'] as num).toDouble();
    final savedOutputFactor = n(existing?['outputUnitFactor']);
    final selectedOutputFactor = !isRawCakeRecipe && existing != null && selectedOutputUnit == existing['outputUnit'] && savedOutputFactor > 0
        ? savedOutputFactor
        : configuredOutputFactor;
    final actualOutput = isRawCakeRecipe ? enteredOutput * 2400.0 : enteredOutput / (selectedOutputFactor > 0 ? selectedOutputFactor : 1.0);
    final baseOutput = n(recipe['baseOutput']);

    if (enteredOutput <= 0 || actualOutput <= 0 || baseOutput <= 0 ||
        (isRawCakeRecipe && enteredOutput != enteredOutput.roundToDouble())) {
      msg(isRawCakeRecipe ? 'أدخل عدداً صحيحاً من الصواني' : 'تحقق من كمية الناتج');
      return;
    }

    final factor = actualOutput / baseOutput;
    final available = stockItems
        .where((e) => e['type'] != 'تغليف')
        .toList();

    for (final ingredient in recipe['ingredients']) {
      if (!available.any((item) =>
          item['name'] == ingredient['name'] &&
          item['type'] == ingredient['type'])) {
        available.add({
          'name': ingredient['name'],
          'type': ingredient['type'],
          'unit': ingredient['unit'] ?? 'كغ',
        });
      }
    }

    String itemLabel(Map<String, dynamic> item) =>
        '${item['name']} — ${item['type']}';

    final rows = <Map<String, dynamic>>[];

    final startingIngredients = existing != null && existing['consumed'] is List
        ? (existing['consumed'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : (recipe['ingredients'] as List).whereType<Map>().map((ingredient) => <String, dynamic>{
            ...Map<String, dynamic>.from(ingredient),
            'quantity': n(ingredient['quantity']) * factor,
          }).toList();
    for (final ingredient in startingIngredients) {
      if (!available.any((item) => item['name'] == ingredient['name'] && normalizeType(item['type']) == normalizeType(ingredient['type']))) {
        available.add({
          'name': ingredient['name'],
          'type': normalizeType(ingredient['type']),
          'unit': ingredient['unit'] ?? 'كغ',
        });
      }
    }
    for (final ingredient in startingIngredients) {
      final index = available.indexWhere((item) =>
          item['name'] == ingredient['name'] &&
          normalizeType(item['type']) == normalizeType(ingredient['type']));
      if (index >= 0) {
        rows.add({
          'selected': index.toString(),
          'controller': TextEditingController(text: n(ingredient['quantity']).toString()),
          'unit': ingredient['unit'] ?? 'كغ',
          'unitFactor': n(ingredient['unitFactor']) > 0 ? n(ingredient['unitFactor']) : 1.0,
        });
      }
    }

    if (rows.isEmpty) {
      rows.add({
        'selected': '0',
        'controller': TextEditingController(),
        'unit': available.first['unit'] ?? 'كغ',
        'unitFactor': 1.0,
      });
    }

    final actualIngredients =
        await showDialog<List<Map<String, dynamic>>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('مكونات دفعة التصنيع'),
          content: SizedBox(
            width: 450,
            height: 480,
            child: Column(
              children: [
                const Text(
                  'عدّل الكميات حسب الاستهلاك الفعلي، '
                  'وأضف أو احذف أي مكوّن لهذه الدفعة.',
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ListView.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, index) {
                      final row = rows[index];
                      final selectedIndex =
                          int.tryParse(row['selected'].toString()) ?? 0;
                      final safeIndex = selectedIndex >= 0 &&
                              selectedIndex < available.length
                          ? selectedIndex
                          : 0;
                      final item = available[safeIndex];
                      final productionUnits = itemUnits(findItem(item['name'].toString(), normalizeType(item['type'])));
                      if (productionUnits.isEmpty) productionUnits.add({'name': item['unit']?.toString() ?? 'كغ', 'factor': 1.0});

                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: searchableDropdownField(
                                      value: safeIndex.toString(),
                                      options: List.generate(available.length, (i) => i.toString()),
                                      labels: {for (final entry in available.asMap().entries) entry.key.toString(): itemLabel(entry.value)},
                                      decoration: const InputDecoration(labelText: 'المادة', border: OutlineInputBorder()),
                                      onChanged: (value) {
                                        if (value != null) {
                                          refresh(() {
                                            row['selected'] = value;
                                            final nextIndex = int.tryParse(value) ?? 0;
                                            if (nextIndex >= 0 && nextIndex < available.length) {
                                              row['unit'] = available[nextIndex]['unit']?.toString() ?? 'كغ';
                                              row['unitFactor'] = 1.0;
                                            }
                                          });
                                        }
                                      },
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () {
                                      refresh(() => rows.removeAt(index));
                                    },
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      color: Colors.red,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: row['controller'],
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                decoration: InputDecoration(
                                  labelText: 'الكمية الفعلية (${row['unit'] ?? item['unit']})',
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 8),
                              searchableDropdownField(
                                value: productionUnits.any((u) => u['name'] == row['unit']) ? row['unit'] as String : (item['unit']?.toString() ?? productionUnits.first['name'].toString()),
                                options: productionUnits.map((u) => u['name'].toString()).toList(),
                                decoration: const InputDecoration(labelText: 'وحدة الكمية', border: OutlineInputBorder()),
                                onChanged: (value) {
                                  if (value == null) return;
                                  final definition = findItem(item['name'].toString(), normalizeType(item['type']));
                                  refresh(() {
                                    row['unit'] = value;
                                    row['unitFactor'] = unitFactor(definition, value);
                                  });
                                },
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      refresh(() {
                        rows.add({
                          'selected': '0',
                          'controller': TextEditingController(),
                          'unit': available.first['unit'] ?? 'كغ',
                          'unitFactor': 1.0,
                        });
                      });
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة مكوّن جديد'),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final result = <Map<String, dynamic>>[];

                for (final row in rows) {
                  final index = int.tryParse(row['selected'].toString());
                  if (index == null ||
                      index < 0 ||
                      index >= available.length) {
                    msg('اختر مادة صحيحة');
                    return;
                  }

                  final quantity = n(
                    (row['controller'] as TextEditingController).text,
                  );

                  if (quantity <= 0) {
                    msg('أدخل كمية صحيحة لكل مكوّن');
                    return;
                  }

                  final item = available[index];
                  final selectedUnit = row['unit']?.toString() ?? item['unit']?.toString() ?? 'كغ';
                  final itemDefinition = findItem(item['name'].toString(), normalizeType(item['type']));
                  final configuredUnit = itemUnits(itemDefinition).any((entry) => entry['name'] == selectedUnit);
                  final savedFactor = n(row['unitFactor']);
                  final conversion = configuredUnit && (savedFactor <= 0 || selectedUnit != row['unit'])
                      ? unitFactor(itemDefinition, selectedUnit)
                      : (savedFactor > 0 ? savedFactor : unitFactor(itemDefinition, selectedUnit));
                  result.add({
                    'name': item['name'],
                    'type': item['type'],
                    'unit': selectedUnit,
                    'unitFactor': conversion,
                    'quantity': quantity,
                    'baseQuantity': quantity / (conversion > 0 ? conversion : 1),
                  });
                }

                if (result.isEmpty) {
                  msg('أضف مكوناً واحداً على الأقل');
                  return;
                }

                Navigator.pop(dialogContext, result);
              },
              child: const Text('اعتماد المكونات'),
            ),
          ],
        ),
      ),
    );

    for (final row in rows) {
      (row['controller'] as TextEditingController).dispose();
    }

    if (actualIngredients == null) return;

    final requiredByItem = <String, double>{};
    final consumed = <Map<String, dynamic>>[];
    double totalCost = 0;

    for (final ingredient in actualIngredients) {
      final name = ingredient['name'].toString();
      final type = normalizeType(ingredient['type']);
      final unit = ingredient['unit']?.toString() ?? 'كغ';
      final savedFactor = n(ingredient['unitFactor']);
      final definition = findItem(name, type);
      final configuredUnit = itemUnits(definition).any((entry) => entry['name'] == unit);
      final factor = savedFactor > 0 ? savedFactor : (configuredUnit ? unitFactor(definition, unit) : 1.0);
      final enteredQuantity = n(ingredient['quantity']);
      final baseQuantity = n(ingredient['baseQuantity']) > 0
          ? n(ingredient['baseQuantity'])
          : enteredQuantity / (factor > 0 ? factor : 1.0);
      final key = '$name|||$type';
      requiredByItem[key] = (requiredByItem[key] ?? 0) + baseQuantity;
      final cost = unitCost(name, type);
      consumed.add({
        'name': name,
        'type': type,
        'quantity': enteredQuantity,
        'unit': unit,
        'unitFactor': factor,
        'baseUnit': definition?['unit'] ?? ingredient['baseUnit'] ?? unit,
        'baseQuantity': baseQuantity,
        'unitCost': cost,
        'totalCost': baseQuantity * cost,
      });
      totalCost += baseQuantity * cost;
    }

    for (final entry in requiredByItem.entries) {
      final parts = entry.key.split('|||');
      final name = parts[0];
      final type = parts.length > 1 ? parts[1] : 'خام';
      var availableQuantity = stock(name, type);
      if (existing != null && existing['consumed'] is List) {
        for (final old in (existing['consumed'] as List).whereType<Map>()) {
          if (old['name'] == name && normalizeType(old['type']) == type) {
            availableQuantity += n(old['baseQuantity'] ?? old['quantity']);
          }
        }
        if (type == 'مصنّع' && existing['name'] == name) {
          availableQuantity -= n(existing['quantity']);
        }
      }
      if (entry.value > availableQuantity + 0.0000001) {
        msg('المخزون غير كافٍ من $name. المتوفر: $availableQuantity');
        return;
      }
    }

    if (existing != null) {
      final oldProduct = existing['name']?.toString() ?? '';
      final oldOutput = n(existing['quantity']);
      final remainingAfterRemovingOldOutput = stock(oldProduct, 'مصنّع') - oldOutput;
      final resultingOldProductStock = oldProduct == recipe['name']
          ? remainingAfterRemovingOldOutput + actualOutput
          : remainingAfterRemovingOldOutput;
      if (resultingOldProductStock < -0.000001) {
        msg('لا يمكن تقليل أو تغيير هذه الدفعة لأن جزءاً من ناتجها استُهلك في عمليات لاحقة. المتبقي الحالي لا يسمح بهذا التعديل.');
        return;
      }
    }

    final updatedProduction = <String, dynamic>{
      'name': recipe['name'],
      'quantity': actualOutput,
      'unit': isRawCakeRecipe ? 'سم²' : outputBaseUnit,
      if (!isRawCakeRecipe) 'outputQuantity': enteredOutput,
      if (!isRawCakeRecipe) 'outputUnit': selectedOutputUnit,
      if (!isRawCakeRecipe) 'outputUnitFactor': selectedOutputFactor,
      if (isRawCakeRecipe) 'trayCount': enteredOutput,
      'totalCost': totalCost,
      'unitCost': totalCost / actualOutput,
      'consumed': consumed,
      'note': selected['note'] ?? '',
      'date': selected['date'],
    };
    if (existing == null) {
      await addRecord('productions', updatedProduction);
      msg('تم التصنيع بنجاح');
    } else {
      setState(() {
        existing
          ..clear()
          ..addAll(updatedProduction);
      });
      await saveData();
      msg('تم تعديل سجل التصنيع وتحديث المخزون والتكلفة');
    }
  }

  // ---------------- المصاريف ----------------

  // ---------------- سندات الصرف من المستودع ----------------

  Future<void> addStockIssue() async {
    final candidates = stockItems.where((item) =>
        stock(item['name'].toString(), normalizeType(item['type'])) > 0.000001).toList();
    if (candidates.isEmpty) {
      msg('لا توجد مواد ذات رصيد متاح للصرف');
      return;
    }
    final names = candidates.map((e) => '${e['name']} — ${e['type']}').toList();
    final chosen = await form(
      title: 'اختيار صنف لسند الصرف',
      fields: [FormInput('item', 'الصنف', options: names)],
    );
    if (chosen == null) return;
    final index = names.indexOf(chosen['item'] ?? '');
    if (index < 0) return;
    final item = candidates[index];
    final name = item['name'].toString();
    final type = normalizeType(item['type']);
    final definition = findItem(name, type);
    final availableUnits = itemUnits(definition);
    final selected = await form(
      title: 'تفاصيل سند صرف: $name',
      fields: [
        FormInput('reason', 'نوع الحركة', options: ['صرف تشغيلي', 'هدر/تالف'], initial: 'صرف تشغيلي'),
        FormInput('quantity', 'الكمية المصروفة', numeric: true),
        FormInput('unit', 'وحدة الصرف', options: availableUnits.map((u) => u['name'].toString()).toList(), initial: item['unit']?.toString() ?? 'كغ'),
        FormInput('note', 'بيان الصرف أو سبب الهدر', required: false),
        FormInput('date', 'تاريخ الصرف', initial: today(), isDate: true),
      ],
    );
    if (selected == null) return;
    final unit = selected['unit']?.toString() ?? item['unit']?.toString() ?? 'كغ';
    final quantity = n(selected['quantity']);
    final conversion = unitFactor(definition, unit);
    final baseQuantity = quantity / (conversion > 0 ? conversion : 1);
    if (quantity <= 0) {
      msg('أدخل كمية صرف صحيحة');
      return;
    }
    final available = stock(name, type);
    if (baseQuantity > available + 0.000001) {
      msg('الرصيد غير كافٍ من $name. المتوفر: ${available.toStringAsFixed(2)} ${item['unit']}');
      return;
    }
    final costPerUnit = unitCost(name, type);
    final totalCost = baseQuantity * costPerUnit;
    final issueId = newInvoiceId('ISS');
    final issue = <String, dynamic>{
      'issueId': issueId,
      'name': name,
      'type': type,
      'quantity': quantity,
      'baseQuantity': baseQuantity,
      'unit': unit,
      'unitFactor': conversion,
      'unitCost': costPerUnit,
      'totalCost': totalCost,
      'reason': selected['reason'] ?? 'صرف تشغيلي',
      'note': selected['note'] ?? '',
      'date': selected['date'] ?? today(),
    };
    setState(() {
      data['stockIssues']!.add(issue);
      // قيد داخلي غير نقدي: يخفض قيمة المخزون ويظهر ضمن مصاريف التشغيل دون لمس الصندوق.
      data['expenses']!.add({
        'expenseId': issueId,
        'name': '${selected['reason'] == 'هدر/تالف' ? 'هدر/تالف' : 'استهلاك مخزني'} - $name',
        'amount': totalCost,
        'payment': 'داخلي',
        'supplier': '',
        'note': 'سند صرف مخزني: ${selected['note'] ?? ''}',
        'date': selected['date'] ?? today(),
        'isStockIssue': true,
      });
    });
    await saveData();
    msg('تم تسجيل صرف $quantity $unit من $name بقيمة ${money(totalCost)}');
  }

  Future<void> deleteStockIssue(Map<String, dynamic> issue) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف سند الصرف'),
        content: Text('سيُعاد ${n(issue['quantity']).toStringAsFixed(2)} ${issue['unit'] ?? ''} إلى مخزون ${issue['name']}، وسيُحذف قيد المصروف المرتبط. هل تريد المتابعة؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true) return;
    final id = issue['issueId']?.toString();
    setState(() {
      data['stockIssues']!.remove(issue);
      data['expenses']!.removeWhere((e) => e['isStockIssue'] == true && e['expenseId']?.toString() == id);
    });
    await saveData();
    msg('تم حذف سند الصرف وإعادة الكمية إلى المخزون');
  }

  Widget stockIssuesPage() {
    final rows = data['stockIssues']!.where((row) => _isWithinListRange('stockIssues', row)).toList().reversed.toList();
    return Column(children: [
      heading('سندات الصرف', 'صرف أي مادة من المستودع مع تسجيل تكلفتها كمصروف تشغيل غير نقدي'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: SizedBox(width: double.infinity, child: FilledButton.icon(
          onPressed: addStockIssue,
          icon: const Icon(Icons.outbox),
          label: const Text('إنشاء سند صرف'),
        )),
      ),
      _listDateRangeBar('stockIssues'),
      Expanded(child: rows.isEmpty
          ? Center(child: Text(data['stockIssues']!.isEmpty ? 'لا توجد سندات صرف حتى الآن' : 'لا توجد سندات صرف ضمن الفترة المحددة'))
          : ListView.builder(
              itemCount: rows.length,
              itemBuilder: (ctx, index) {
                final row = rows[index];
                return Card(margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5), child: ListTile(
                  title: Text(row['name']?.toString() ?? ''),
                  subtitle: Text('${row['reason'] ?? 'صرف تشغيلي'} • ${n(row['quantity']).toStringAsFixed(2)} ${row['unit'] ?? ''} • ${row['date'] ?? ''}\n${row['note'] ?? ''}'),
                  isThreeLine: true,
                  trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(money(n(row['totalCost'])), style: const TextStyle(fontWeight: FontWeight.bold)),
                    IconButton(tooltip: 'حذف السند', onPressed: () => deleteStockIssue(row), icon: const Icon(Icons.delete_outline, color: Colors.red)),
                  ]),
                ));
              },
            )),
    ]);
  }

  Future<void> addExpense() async {
    const operatingExpenseCategories = <String>[
      'أجور ورواتب العمال',
      'إيجار المحل',
      'الكهرباء',
      'التغليف',
      'مصاريف تشغيل أخرى',
    ];
    final supplierNames = (data['suppliers'] ?? <Map<String, dynamic>>[])
        .map((e) => e['name']?.toString() ?? '')
        .where((name) => name.trim().isNotEmpty)
        .toSet()
        .toList();
    final v = await form(
      title: 'إضافة مصروف',
      fields: [
        FormInput('name', 'تصنيف المصروف', options: operatingExpenseCategories, initial: 'مصاريف تشغيل أخرى'),
        FormInput('amount', 'المبلغ', numeric: true),
        FormInput('payment', 'طريقة الدفع',
            options: const ['نقدي', 'آجل'], initial: 'نقدي'),
        FormInput('supplier', 'الجهة المستحقة (المورد)',
            options: supplierNames, required: false,
            visibleWhenKey: 'payment', visibleWhenValue: 'آجل',
            onAdd: () => createPartyInline('suppliers', 'إضافة مورد جديد')),
        FormInput('note', 'ملاحظات', required: false),
        FormInput('date', 'تاريخ المصروف', initial: today(), isDate: true),
      ],
    );

    if (v == null) return;
    final amount = n(v['amount']);
    if (amount <= 0) {
      msg('أدخل مبلغاً صحيحاً');
      return;
    }
    if (v['payment'] == 'آجل' && supplierNames.isEmpty) {
      msg('أضف المورد من صفحة الموردين أولاً لتسجيل المصروف الآجل');
      return;
    }
    if (v['payment'] == 'آجل' && (v['supplier'] ?? '').trim().isEmpty) {
      msg('اختر المورد المستحق للمصروف الآجل');
      return;
    }
    if (v['payment'] != 'آجل' && !ensureCashAvailable(amount)) return;

    final expenseId = newInvoiceId('EXP');
    final expense = <String, dynamic>{
      ...v,
      'amount': amount,
      'expenseId': expenseId,
      'supplier': v['payment'] == 'آجل' ? v['supplier'] : '',
    };
    await addRecord('expenses', expense);
    if (v['payment'] == 'آجل') {
      await addRecord('debts', {
        'direction': 'out',
        'party': v['supplier'],
        'amount': amount,
        'remaining': amount,
        'expenseId': expenseId,
        'note': 'مصروف آجل: ${v['name']}',
        'date': v['date'],
      });
    }
    msg('تم تسجيل المصروف');
  }

  Future<void> editExpense(Map<String, dynamic> expense) async {
    final expenseCategories = <String>[
      'أجور ورواتب العمال',
      'إيجار المحل',
      'الكهرباء',
      'التغليف',
      'مصاريف تشغيل أخرى',
    ];
    final oldCategory = expense['name']?.toString() ?? '';
    if (oldCategory.isNotEmpty && !expenseCategories.contains(oldCategory)) {
      expenseCategories.insert(0, oldCategory);
    }
    final suppliers = (data['suppliers'] ?? <Map<String, dynamic>>[])
        .map((e) => e['name']?.toString() ?? '')
        .where((e) => e.trim().isNotEmpty).toSet().toList();
    final currentSupplier = expense['supplier']?.toString() ?? '';
    if (currentSupplier.isNotEmpty && !suppliers.contains(currentSupplier)) suppliers.insert(0, currentSupplier);
    final oldId = expense['expenseId']?.toString() ?? '';
    Map<String, dynamic>? linkedDebt;
    if (oldId.isNotEmpty) {
      for (final debt in data['debts']!) {
        if (debt['expenseId']?.toString() == oldId) { linkedDebt = debt; break; }
      }
    }
    final debtToUpdate = linkedDebt;
    final paid = debtToUpdate == null ? 0.0 : n(debtToUpdate['amount']) - n(debtToUpdate['remaining']);
    final v = await form(
      title: 'تعديل المصروف',
      fields: [
        FormInput('name', 'تصنيف المصروف', options: expenseCategories, initial: oldCategory.isEmpty ? 'مصاريف تشغيل أخرى' : oldCategory),
        FormInput('amount', 'المبلغ', numeric: true, initial: n(expense['amount']).toString()),
        FormInput('payment', 'طريقة الدفع', options: const ['نقدي', 'آجل'], initial: expense['payment']?.toString() ?? 'نقدي'),
        FormInput('supplier', 'الجهة المستحقة (المورد)', options: suppliers, initial: expense['supplier']?.toString() ?? '', required: false, visibleWhenKey: 'payment', visibleWhenValue: 'آجل', onAdd: () => createPartyInline('suppliers', 'إضافة مورد جديد')),
        FormInput('note', 'ملاحظات', initial: expense['note']?.toString() ?? '', required: false),
        FormInput('date', 'تاريخ المصروف', initial: expense['date']?.toString() ?? today(), isDate: true),
      ],
    );
    if (v == null) return;
    final amount = n(v['amount']);
    if (amount <= 0 || amount + 0.000001 < paid) {
      msg('المبلغ يجب أن يكون صحيحاً ولا يقل عن المبلغ الذي تم تسديده');
      return;
    }
    final deferred = v['payment'] == 'آجل';
    final supplier = (v['supplier'] ?? '').trim();
    if (deferred && supplier.isEmpty) { msg('اختر المورد المستحق للمصروف الآجل'); return; }
    if (debtToUpdate != null && paid > 0.000001 && (!deferred || supplier != debtToUpdate['party'])) {
      msg('لا يمكن تغيير طريقة الدفع أو المورد بعد تسديد جزء من الدين');
      return;
    }
    if (!deferred) {
      final oldCashExpense = expense['payment'] == 'آجل' ? 0.0 : n(expense['amount']);
      if (!ensureCashAvailable(amount, available: cashBalance + oldCashExpense)) return;
    }
    setState(() {
      expense['name'] = v['name'];
      expense['amount'] = amount;
      expense['payment'] = deferred ? 'آجل' : 'نقدي';
      expense['supplier'] = deferred ? supplier : '';
      expense['note'] = v['note'] ?? '';
      expense['date'] = v['date'];
      if (deferred) {
        if (debtToUpdate != null) {
          debtToUpdate['party'] = supplier;
          debtToUpdate['amount'] = amount;
          debtToUpdate['remaining'] = amount - paid;
          debtToUpdate['note'] = 'مصروف آجل: ${v['name']}';
          debtToUpdate['date'] = v['date'];
        } else {
          data['debts']!.add({
            'direction': 'out', 'party': supplier, 'amount': amount,
            'remaining': amount, 'expenseId': oldId.isNotEmpty ? oldId : newInvoiceId('EXP'),
            'note': 'مصروف آجل: ${v['name']}', 'date': v['date'],
          });
          expense['expenseId'] ??= data['debts']!.last['expenseId'];
        }
      } else if (debtToUpdate != null) {
        data['debts']!.remove(debtToUpdate);
      }
    });
    await saveData();
    msg('تم تعديل المصروف وتحديث الحسابات المرتبطة');
  }

  // ---------------- العملاء والموردون ----------------

  Future<String?> createPartyInline(String key, String title) async {
    final v = await form(
      title: title,
      fields: [
        FormInput('name', 'الاسم'),
        FormInput('phone', 'الهاتف', required: false),
        FormInput('address', 'العنوان', required: false),
      ],
    );
    if (v == null) return null;
    final name = (v['name'] ?? '').trim();
    if (name.isEmpty) { msg('أدخل الاسم'); return null; }
    if (data[key]!.any((e) => e['name'] == name)) {
      msg('الاسم موجود مسبقاً');
      return null;
    }
    await addRecord(key, {...v, 'name': name, 'date': today()});
    return name;
  }

  Future<void> addParty(String key, String title) async {
    final v = await form(
      title: title,
      fields: [
        FormInput('name', 'الاسم'),
        FormInput('phone', 'الهاتف', required: false),
        FormInput('address', 'العنوان', required: false),
      ],
    );

    if (v == null) return;

    if (data[key]!.any((e) => e['name'] == v['name'])) {
      msg('الاسم موجود مسبقاً');
      return;
    }

    await addRecord(key, {...v, 'date': today()});
  }

  Future<void> editParty(String key, Map<String, dynamic> row) async {
    final v = await form(
      title: 'تعديل البيانات',
      fields: [
        FormInput('name', 'الاسم', initial: row['name']?.toString() ?? ''),
        FormInput('phone', 'الهاتف', initial: row['phone']?.toString() ?? '', required: false),
        FormInput('address', 'العنوان', initial: row['address']?.toString() ?? '', required: false),
      ],
    );
    if (v == null) return;
    final oldName = row['name']?.toString() ?? '';
    final newName = (v['name'] ?? '').trim();
    if (newName.isEmpty) { msg('أدخل الاسم'); return; }
    if (data[key]!.any((e) => !identical(e, row) && e['name'] == newName)) {
      msg('الاسم موجود مسبقاً'); return;
    }
    setState(() {
      row['name'] = newName;
      row['phone'] = v['phone'];
      row['address'] = v['address'];
      final relatedKeys = key == 'customers'
          ? <String>['sales', 'debts', 'debtPayments']
          : <String>['purchases', 'debts', 'debtPayments'];
      for (final relatedKey in relatedKeys) {
        for (final record in data[relatedKey]!) {
          if (record['party'] == oldName) record['party'] = newName;
        }
      }
    });
    await saveData();
    msg('تم تعديل بيانات $oldName');
  }

  Future<void> removeParty(String key, Map<String, dynamic> row) async {
    final name = row['name']?.toString() ?? '';
    final isCustomer = key == 'customers';
    final linkedInvoices = (data[isCustomer ? 'sales' : 'purchases'] ?? [])
        .any((entry) => entry['party'] == name);
    final linkedDebts = data['debts']!.any((entry) => entry['party'] == name) ||
        data['debtPayments']!.any((entry) => entry['party'] == name);
    if (linkedInvoices || linkedDebts) {
      msg('لا يمكن حذف هذا السجل لارتباطه بفواتير أو ديون. يمكنك تعديل بياناته فقط.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تأكيد الحذف'),
        content: Text('هل تريد حذف "$name"؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حذف')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => data[key]!.remove(row));
    await saveData();
    msg('تم حذف السجل');
  }

  double partyBalance(String name, String direction) {
    return data['debts']!
        .where((d) =>
            d['party'] == name && d['direction'] == direction)
        .fold<double>(
          0,
          (total, d) => total + n(d['remaining']),
        );
  }

  Future<void> addDebtPayment() async {
    final first = await form(
      title: 'تسديد دين',
      fields: [
        FormInput('direction', 'نوع التسديد', options: const ['لنا', 'علينا'], initial: 'لنا'),
      ],
    );
    if (first == null) return;
    final isCustomer = first['direction'] == 'لنا';
    final names = (data[isCustomer ? 'customers' : 'suppliers'] ?? [])
        .map((e) => e['name']?.toString() ?? '')
        .where((e) => e.trim().isNotEmpty)
        .toSet().toList();
    if (!isCustomer) {
      // اسم المورد الافتراضي المستخدم في فواتير الشراء يجب أن يكون قابلاً للاختيار هنا.
      if (!names.contains('مورد عام')) names.insert(0, 'مورد عام');
      for (final debt in data['debts']!) {
        final party = debt['party']?.toString() ?? '';
        if (debt['direction'] == 'out' && party.trim().isNotEmpty && !names.contains(party)) {
          names.add(party);
        }
      }
    }
    if (names.isEmpty) { msg(isCustomer ? 'لا يوجد عملاء مسجلون' : 'لا يوجد موردون مسجلون'); return; }
    final partyForm = await form(
      title: isCustomer ? 'اختر العميل' : 'اختر المورد',
      fields: [FormInput('party', isCustomer ? 'اسم العميل' : 'اسم المورد', options: names)],
    );
    if (partyForm == null) return;
    final details = await form(
      title: 'بيانات التسديد',
      fields: [
        FormInput('amount', 'المبلغ', numeric: true),
        FormInput('date', 'تاريخ التسديد', initial: today(), isDate: true),
      ],
    );
    if (details == null) return;
    final amount = n(details['amount']);
    if (amount <= 0) { msg('أدخل مبلغاً صحيحاً'); return; }
    final direction = isCustomer ? 'in' : 'out';
    final party = partyForm['party']!;
    if (direction == 'out' && !ensureCashAvailable(amount)) return;
    double remaining = amount;
    for (final debt in data['debts']!) {
      if (debt['party'] == party && debt['direction'] == direction && remaining > 0) {
        final old = n(debt['remaining']);
        if (old <= 0) continue;
        final paid = old < remaining ? old : remaining;
        debt['remaining'] = old - paid;
        remaining -= paid;
      }
    }
    await addRecord('debtPayments', {
      'direction': direction, 'party': party, 'amount': amount, 'date': details['date'],
    });
    msg('تم تسجيل التسديد');
  }

  Future<void> addDebtPaymentForParty(String direction, String party) async {
    final outstanding = partyBalance(party, direction);
    if (outstanding <= 0.000001) {
      msg('لا يوجد رصيد مستحق لهذا الطرف');
      return;
    }
    final details = await form(
      title: 'تسديد دفعة — $party',
      fields: [
        FormInput('amount', 'مبلغ الدفعة (المتبقي ${money(outstanding)})', numeric: true),
        FormInput('date', 'تاريخ التسديد', initial: today(), isDate: true),
      ],
    );
    if (details == null) return;
    final amount = n(details['amount']);
    if (amount <= 0) { msg('أدخل مبلغاً صحيحاً'); return; }
    if (amount > outstanding + 0.000001) {
      msg('مبلغ الدفعة أكبر من إجمالي الدين المتبقي: ${money(outstanding)}');
      return;
    }
    if (direction == 'out' && !ensureCashAvailable(amount)) return;

    var remainingToApply = amount;
    final debts = data['debts']!
        .where((d) => d['party'] == party && d['direction'] == direction && n(d['remaining']) > 0.000001)
        .toList()
      ..sort((a, b) => (rowDate(a) ?? DateTime(2100)).compareTo(rowDate(b) ?? DateTime(2100)));
    setState(() {
      for (final debt in debts) {
        if (remainingToApply <= 0.000001) break;
        final balance = n(debt['remaining']);
        final applied = balance < remainingToApply ? balance : remainingToApply;
        debt['remaining'] = balance - applied;
        remainingToApply -= applied;
      }
      data['debtPayments']!.add({
        'direction': direction,
        'party': party,
        'amount': amount,
        'date': details['date'],
      });
    });
    await saveData();
    msg('تم تسجيل الدفعة وتحديث رصيد $party');
  }

  Future<void> showPartyDebtReport(String party, String direction) async {
    final debts = data['debts']!
        .where((d) => d['party'] == party && d['direction'] == direction)
        .toList()
      ..sort((a, b) => (rowDate(a) ?? DateTime(2000)).compareTo(rowDate(b) ?? DateTime(2000)));
    final payments = data['debtPayments']!
        .where((p) => p['party'] == party && p['direction'] == direction)
        .toList()
      ..sort((a, b) => (rowDate(a) ?? DateTime(2000)).compareTo(rowDate(b) ?? DateTime(2000)));
    final originalTotal = debts.fold<double>(0, (sum, d) => sum + n(d['amount']));
    final remainingTotal = debts.fold<double>(0, (sum, d) => sum + n(d['remaining']));
    final paidTotal = debts.fold<double>(0, (sum, d) => sum + (n(d['amount']) - n(d['remaining'])));
    final title = direction == 'in' ? 'كشف ديون العميل: $party' : 'كشف ديون المورد: $party';
    final lines = <String>[
      'اسم الطرف: $party',
      'نوع الحساب: ${direction == 'in' ? 'مبالغ مستحقة لنا' : 'مبالغ مستحقة علينا'}',
      'إجمالي أصل الديون: ${money(originalTotal)}',
      'إجمالي المسدد حسب أرصدة الديون: ${money(paidTotal)}',
      'إجمالي الرصيد المتبقي: ${money(remainingTotal)}',
      'تفاصيل الديون والفواتير:',
      ...debts.map((d) => '${d['date'] ?? 'غير محدد'} — ${d['note'] ?? (d['invoiceId'] != null ? 'فاتورة مرتبطة' : 'دين')}: الأصل ${money(n(d['amount']))}، المسدد ${money(n(d['amount']) - n(d['remaining']))}، المتبقي ${money(n(d['remaining']))}'),
      'حركات التسديد المسجلة:',
      if (payments.isEmpty) 'لا توجد حركات تسديد مستقلة مسجلة.',
      ...payments.map((p) => '${p['date'] ?? 'غير محدد'} — دفعة ${money(n(p['amount']))}'),
    ];
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Scaffold(
      appBar: AppBar(title: Text(title), actions: [
        IconButton(tooltip: 'طباعة / PDF', icon: const Icon(Icons.picture_as_pdf_outlined), onPressed: () => printPdfReport(title, lines, debts.isEmpty ? dateOnly(DateTime.now()) : (rowDate(debts.first) ?? dateOnly(DateTime.now())), dateOnly(DateTime.now()))),
      ]),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        Card(child: Table(
          border: TableBorder.all(color: Colors.black12),
          columnWidths: const {0: FlexColumnWidth(1.3), 1: FlexColumnWidth(2)},
          children: [
            const TableRow(decoration: BoxDecoration(color: Color(0xFFF0EBDD)), children: [
              Padding(padding: EdgeInsets.all(8), child: Text('البيان', style: TextStyle(fontWeight: FontWeight.bold))),
              Padding(padding: EdgeInsets.all(8), child: Text('المبلغ', style: TextStyle(fontWeight: FontWeight.bold))),
            ]),
            ...[
              ('إجمالي أصل الديون', money(originalTotal)),
              ('إجمالي المسدد', money(paidTotal)),
              ('الرصيد المتبقي', money(remainingTotal)),
            ].map((r) => TableRow(children: [
              Padding(padding: const EdgeInsets.all(8), child: Text(r.$1)),
              Padding(padding: const EdgeInsets.all(8), child: Text(r.$2, style: const TextStyle(fontWeight: FontWeight.w600))),
            ])),
          ],
        )),
        const SizedBox(height: 14),
        heading('تفاصيل الديون والفواتير', 'جميع الديون المسجلة لهذا الطرف'),
        if (debts.isEmpty) const Text('لا توجد ديون مسجلة.') else ...debts.map((d) => Card(child: ListTile(
          title: Text('${d['note'] ?? 'دين'} • ${d['date'] ?? 'غير محدد'}'),
          subtitle: Text('الأصل ${money(n(d['amount']))} • المسدد ${money(n(d['amount']) - n(d['remaining']))}'),
          trailing: Text(money(n(d['remaining'])), style: const TextStyle(fontWeight: FontWeight.bold)),
        ))),
        const Divider(),
        heading('حركات التسديد', 'الدفعات المسجلة لهذا الطرف'),
        if (payments.isEmpty) const Text('لا توجد حركات تسديد مستقلة مسجلة.') else ...payments.map((p) => Card(child: ListTile(
          title: Text('دفعة • ${p['date'] ?? 'غير محدد'}'),
          trailing: Text(money(n(p['amount']))),
        ))),
      ]),
    )));
  }

  Map<String, double> _debtTotalsByParty(String direction) {
    final totals = <String, double>{};
    for (final debt in data['debts']!.where((d) => d['direction'] == direction && n(d['remaining']) > 0.000001)) {
      final party = debt['party']?.toString().trim() ?? '';
      if (party.isEmpty) continue;
      totals[party] = (totals[party] ?? 0) + n(debt['remaining']);
    }
    return totals;
  }

  Future<void> _showDebtPartyTable(String direction) async {
    final isCustomer = direction == 'in';
    final title = isCustomer ? 'ديون الزبائن' : 'ديون الموردين';
    final totals = <String, double>{};
    for (final debt in data['debts']!) {
      final invoiceId = debt['invoiceId']?.toString() ?? '';
      final party = debt['party']?.toString().trim() ?? '';
      final remaining = n(debt['remaining']);
      if (debt['direction'] != direction || invoiceId.isEmpty || party.isEmpty || remaining <= 0.000001) continue;
      totals[party] = (totals[party] ?? 0) + remaining;
    }
    final rows = totals.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final search = TextEditingController();
    String sortKey = 'name';
    bool sortAscending = true;
    final List<Map<String, dynamic>> sortRules = [{'key': 'name', 'ascending': true}];
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (pageContext) => StatefulBuilder(
      builder: (pageContext, refresh) {
        final filtered = rows.where((row) => row.key.toLowerCase().contains(search.text.trim().toLowerCase())).toList();
        filtered.sort((a, b) {
          for (final rule in sortRules) {
            final result = rule['key'] == 'balance'
                ? a.value.compareTo(b.value)
                : a.key.toLowerCase().compareTo(b.key.toLowerCase());
            if (result != 0) return (rule['ascending'] as bool) ? result : -result;
          }
          return 0;
        });
        void changeDebtSort(String key) {
          refresh(() {
            final index = sortRules.indexWhere((rule) => rule['key'] == key);
            if (index >= 0) {
              sortRules[index]['ascending'] = !(sortRules[index]['ascending'] as bool);
            } else {
              sortRules.add({'key': key, 'ascending': true});
            }
            sortKey = sortRules.first['key'] as String;
            sortAscending = sortRules.first['ascending'] as bool;
          });
        }
        final lines = <String>[title, ...filtered.map((row) => '${row.key}: ${money(row.value)}')];
        return Scaffold(
          appBar: AppBar(title: Text(title), actions: [
            IconButton(tooltip: 'طباعة / PDF', icon: const Icon(Icons.picture_as_pdf_outlined), onPressed: () => printPdfReport(title, lines, dateOnly(DateTime.now()), dateOnly(DateTime.now()))),
          ]),
          body: Column(children: [
            Padding(padding: const EdgeInsets.all(12), child: TextField(
              controller: search,
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: isCustomer ? 'ابحث عن اسم الزبون' : 'ابحث عن اسم المورد', border: const OutlineInputBorder()),
              onChanged: (_) => refresh(() {}),
            )),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Wrap(spacing: 6, runSpacing: 4, children: [
              const Text('لإضافة معيار فرعي اضغط عنوان العمود الآخر:'),
              ...sortRules.asMap().entries.map((entry) => Chip(label: Text('${entry.key + 1}. ${entry.value['key'] == 'name' ? 'اسم الطرف' : 'إجمالي الدين'} ${entry.value['ascending'] == true ? '↑' : '↓'}'))),
              TextButton(onPressed: () => refresh(() { sortRules..clear()..add({'key':'name','ascending':true}); sortKey='name'; sortAscending=true; }), child: const Text('إعادة الترتيب الافتراضي')),
            ])),
            Expanded(child: filtered.isEmpty
              ? const Center(child: Text('لا توجد فواتير آجلة متبقية مطابقة للبحث.'))
              : SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  scrollDirection: Axis.horizontal,
                  child: SingleChildScrollView(
                    child: ResponsiveDataTable(
                      sortColumnIndex: sortKey == 'name' ? 0 : 1,
                      sortAscending: sortAscending,
                      columns: [
                        DataColumn(label: const Text('اسم الطرف'), onSort: (_, __) => changeDebtSort('name')),
                        DataColumn(numeric: true, label: const Text('إجمالي الدين المتبقي'), onSort: (_, __) => changeDebtSort('balance')),
                      ],
                      rows: filtered.map((row) => DataRow(
                        onSelectChanged: (_) => _showPartyInvoiceDebts(row.key, direction),
                        cells: [DataCell(Text(row.key), onTap: () => _showPartyInvoiceDebts(row.key, direction)), DataCell(Text(money(row.value)), onTap: () => _showPartyInvoiceDebts(row.key, direction))],
                      )).toList(),
                    ),
                  ),
                )),
          ]),
        );
      },
    )));
    search.dispose();
  }

  Future<void> _showPartyInvoiceDebts(String party, String direction) async {
    final debts = data['debts']!.where((debt) =>
      debt['direction'] == direction && debt['party'] == party &&
      (debt['invoiceId']?.toString().isNotEmpty ?? false) && n(debt['remaining']) > 0.000001
    ).toList()..sort((a, b) => (rowDate(b) ?? DateTime(2000)).compareTo(rowDate(a) ?? DateTime(2000)));
    final title = direction == 'in' ? 'الفواتير الآجلة للزبون: $party' : 'الفواتير الآجلة للمورد: $party';
    final original = debts.fold<double>(0, (sum, debt) => sum + n(debt['amount']));
    final remaining = debts.fold<double>(0, (sum, debt) => sum + n(debt['remaining']));
    final lines = <String>[
      'الطرف: $party',
      'إجمالي أصل الفواتير: ${money(original)}',
      'إجمالي المتبقي: ${money(remaining)}',
      ...debts.map((debt) => '${debt['date'] ?? 'غير محدد'} — رقم الفاتورة ${debt['invoiceId']} — الأصل ${money(n(debt['amount']))} — المسدد ${money(n(debt['amount']) - n(debt['remaining']))} — المتبقي ${money(n(debt['remaining']))}'),
    ];
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Scaffold(
      appBar: AppBar(title: Text(title), actions: [
        IconButton(tooltip: 'طباعة / PDF', icon: const Icon(Icons.picture_as_pdf_outlined), onPressed: () => printPdfReport(title, lines, debts.isEmpty ? dateOnly(DateTime.now()) : (rowDate(debts.last) ?? dateOnly(DateTime.now())), dateOnly(DateTime.now()))),
      ]),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(child: ListTile(title: const Text('إجمالي أصل الفواتير الآجلة'), trailing: Text(money(original)))),
        Card(child: ListTile(title: const Text('إجمالي المتبقي'), trailing: Text(money(remaining), style: const TextStyle(fontWeight: FontWeight.bold)))),
        if (debts.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('لا توجد فواتير آجلة متبقية لهذا الطرف.')),
        ...debts.map((debt) => Card(child: ListTile(
          title: Text('فاتورة ${debt['invoiceId']} • ${debt['date'] ?? 'غير محدد'}'),
          subtitle: Text('الأصل: ${money(n(debt['amount']))} • المسدد: ${money(n(debt['amount']) - n(debt['remaining']))}'),
          trailing: Text(money(n(debt['remaining'])), style: const TextStyle(fontWeight: FontWeight.bold)),
        ))),
      ]),
    )));
  }

  Future<String?> _chooseDebtParty(String direction) async {
    final isCustomer = direction == 'in';
    final key = isCustomer ? 'customers' : 'suppliers';
    final names = <String>{
      if (isCustomer) 'زبون نقدي' else 'مورد عام',
      ...data[key]!.map((e) => e['name']?.toString() ?? ''),
      ...data['debts']!.where((d) => d['direction'] == direction).map((d) => d['party']?.toString() ?? ''),
    }..removeWhere((name) => name.trim().isEmpty);
    final sortedNames = names.toList()..sort();
    if (sortedNames.isEmpty) {
      msg(isCustomer ? 'لا يوجد زبائن مسجلون لاختيار كشف حسابهم' : 'لا يوجد موردون مسجلون لاختيار كشف حسابهم');
      return null;
    }
    final search = TextEditingController();
    final selected = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, refresh) {
        final filtered = sortedNames.where((name) => name.toLowerCase().contains(search.text.trim().toLowerCase())).toList();
        return AlertDialog(
          title: Text(isCustomer ? 'اختر الزبون' : 'اختر المورد'),
          content: SizedBox(
            width: 480,
            height: 420,
            child: Column(children: [
              TextField(controller: search, decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: isCustomer ? 'ابحث عن اسم الزبون' : 'ابحث عن اسم المورد', border: const OutlineInputBorder()), onChanged: (_) => refresh(() {})),
              const SizedBox(height: 10),
              Expanded(child: filtered.isEmpty ? const Center(child: Text('لا توجد نتائج')) : ListView.builder(
                itemCount: filtered.length,
                itemBuilder: (_, i) => ListTile(title: Text(filtered[i]), onTap: () => Navigator.pop(ctx, filtered[i])),
              )),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء'))],
        );
      }),
    );
    search.dispose();
    return selected;
  }

  Future<void> _openDebtStatement(String direction) async {
    final party = await _chooseDebtParty(direction);
    if (party != null) await showPartyDebtReport(party, direction);
  }

  Future<void> showDebtsSummaryReport(String title) async {
    final customerTotals = _debtTotalsByParty('in');
    final supplierTotals = _debtTotalsByParty('out');
    final receivables = customerTotals.values.fold<double>(0, (a, b) => a + b);
    final payables = supplierTotals.values.fold<double>(0, (a, b) => a + b);
    final lines = <String>[
      'مجموع الديون لنا: ${money(receivables)}',
      'مجموع الديون علينا: ${money(payables)}',
    ];
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Scaffold(
      appBar: AppBar(title: Text(title), actions: [
        IconButton(tooltip: 'طباعة / PDF', icon: const Icon(Icons.picture_as_pdf_outlined), onPressed: () => printPdfReport(title, lines, dateOnly(DateTime.now()), dateOnly(DateTime.now()))),
      ]),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        Card(child: ListTile(title: const Text('إجمالي الديون لنا'), subtitle: const Text('المبالغ المستحقة عند الزبائن'), trailing: Text(money(receivables), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green, fontSize: 17)))),
        Card(child: ListTile(title: const Text('إجمالي الديون علينا'), subtitle: const Text('المبالغ المستحقة للموردين'), trailing: Text(money(payables), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.redAccent, fontSize: 17)))),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: () => _showDebtPartyTable('in'), icon: const Icon(Icons.people), label: const Text('ديون الزبائن')),
        const SizedBox(height: 8),
        FilledButton.icon(onPressed: () => _showDebtPartyTable('out'), icon: const Icon(Icons.local_shipping), label: const Text('ديون الموردين')),
        const Divider(height: 28),
        OutlinedButton.icon(onPressed: () => _openDebtStatement('in'), icon: const Icon(Icons.person_search), label: const Text('كشف حساب زبون')),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: () => _openDebtStatement('out'), icon: const Icon(Icons.manage_search), label: const Text('كشف حساب مورد')),
      ]),
    )));
  }

  // ---------------- الأصناف ----------------

  Future<void> addItem() async {
    final v = await form(
      title: 'إضافة صنف',
      fields: [
        FormInput('name', 'اسم الصنف'),
        FormInput('type', 'التصنيف',
            options: types, initial: 'خام'),
        FormInput('unit', 'الوحدة الأساسية',
            options: units, initial: defaultUnit),
        FormInput('extraUnits', 'الوحدات الفرعية: عددها في الوحدة الأساسية (مثال: غرام=1000 إذا الأساسي كغ)', required: false),
        FormInput('purchasePrice', 'سعر الشراء الافتراضي',
            numeric: true),
        FormInput('salePrice', 'سعر البيع الافتراضي',
            numeric: true),
        FormInput('minStock', 'الحد الأدنى للمخزون', numeric: true, initial: '0'),
      ],
    );

    if (v == null) return;
    if (n(v['minStock']) < 0) { msg('الحد الأدنى للمخزون لا يمكن أن يكون سالباً'); return; }

    final extraUnits = <Map<String, dynamic>>[];
    final rawUnits = (v['extraUnits'] ?? '').trim();
    if (rawUnits.isNotEmpty) {
      for (final part in rawUnits.split(RegExp(r'[,،]'))) {
        final pair = part.split('=');
        if (pair.length != 2 || pair[0].trim().isEmpty || n(pair[1]) <= 0) {
          msg('صيغة الوحدات الإضافية غير صحيحة. استخدم: قطعة=12، علبة=6');
          return;
        }
        extraUnits.add({'name': pair[0].trim(), 'factor': n(pair[1])});
      }
    }
    await addRecord('items', {
      ...v,
      'units': extraUnits,
      'purchasePrice': n(v['purchasePrice']),
      'salePrice': n(v['salePrice']),
      'minStock': n(v['minStock']),
      'date': today(),
    });

    msg('تمت إضافة الصنف');
  }

  Future<void> editItem(Map<String, dynamic> item) async {
    final oldName = item['name']?.toString() ?? '';
    final oldType = normalizeType(item['type']);
    final itemTypes = [...types];
    if (!itemTypes.contains(oldType)) itemTypes.insert(0, oldType);
    final itemUnitOptions = [...units];
    final oldUnit = item['unit']?.toString() ?? defaultUnit;
    if (!itemUnitOptions.contains(oldUnit)) itemUnitOptions.insert(0, oldUnit);
    final extraUnits = item['units'] is List
        ? (item['units'] as List).whereType<Map>().map((e) => '${e['name']}=${e['factor']}').join('، ')
        : '';
    final v = await form(
      title: 'تعديل بيانات الصنف',
      fields: [
        FormInput('name', 'اسم الصنف', initial: oldName),
        FormInput('type', 'التصنيف', options: itemTypes, initial: oldType),
        FormInput('unit', 'الوحدة الأساسية', options: itemUnitOptions, initial: oldUnit),
        FormInput('extraUnits', 'الوحدات الفرعية: غرام=1000 إذا الأساسي كغ', initial: extraUnits, required: false),
        FormInput('purchasePrice', 'سعر الشراء الافتراضي', numeric: true, initial: n(item['purchasePrice']).toString()),
        FormInput('salePrice', 'سعر البيع الافتراضي', numeric: true, initial: n(item['salePrice']).toString()),
        FormInput('minStock', 'الحد الأدنى للمخزون', numeric: true, initial: n(item['minStock']).toString()),
      ],
    );
    if (v == null) return;
    if (n(v['minStock']) < 0) { msg('الحد الأدنى للمخزون لا يمكن أن يكون سالباً'); return; }
    final newName = (v['name'] ?? '').trim();
    if (newName.isEmpty) { msg('أدخل اسم الصنف'); return; }
    final newType = normalizeType(v['type']);
    if (v['unit'] != oldUnit) {
      var hasUnitHistory = <String>['purchases', 'sales', 'stockIssues'].any((key) =>
          data[key]!.any((row) => row['name'] == oldName && normalizeType(row['type']) == oldType));
      for (final production in data['productions']!) {
        final consumed = production['consumed'];
        if (consumed is List && consumed.whereType<Map>().any((row) => row['name'] == oldName && normalizeType(row['type']) == oldType)) {
          hasUnitHistory = true;
        }
      }
      final hasRecipeHistory = data['recipes']!.any((recipe) => recipe['ingredients'] is List &&
          (recipe['ingredients'] as List).whereType<Map>().any((row) => row['name'] == oldName && normalizeType(row['type']) == oldType));
      if (hasUnitHistory || hasRecipeHistory) {
        msg('لا يمكن تغيير الوحدة الأساسية بعد وجود حركات أو وصفات مرتبطة بالصنف؛ يمكنك تعديل الوحدات الفرعية ومعاملاتها مع بقاء الوحدة الأساسية ثابتة.');
        return;
      }
    }
    if (newType != oldType) {
      var hasHistory = false;
      for (final key in ['purchases', 'sales', 'stockIssues']) {
        if (data[key]!.any((row) => row['name'] == oldName && normalizeType(row['type']) == oldType)) hasHistory = true;
      }
      for (final production in data['productions']!) {
        if (oldType == 'مصنّع' && production['name'] == oldName) hasHistory = true;
        final consumed = production['consumed'];
        if (consumed is List && consumed.whereType<Map>().any((row) => row['name'] == oldName && normalizeType(row['type']) == oldType)) hasHistory = true;
      }
      for (final recipe in data['recipes']!) {
        final ingredients = recipe['ingredients'];
        if (ingredients is List && ingredients.whereType<Map>().any((row) => row['name'] == oldName && normalizeType(row['type']) == oldType)) hasHistory = true;
      }
      if (hasHistory) {
        msg('لا يمكن تغيير تصنيف صنف مرتبط بحركات سابقة؛ يمكنك تعديل الاسم والأسعار والوحدات مع الحفاظ على سجلاته.');
        return;
      }
    }
    if (data['items']!.any((e) => !identical(e, item) && e['name'] == newName && normalizeType(e['type']) == newType)) {
      msg('يوجد صنف آخر بالاسم والتصنيف نفسيهما'); return;
    }
    final parsedUnits = <Map<String, dynamic>>[];
    final rawUnits = (v['extraUnits'] ?? '').trim();
    if (rawUnits.isNotEmpty) {
      for (final part in rawUnits.split(RegExp(r'[,،]'))) {
        final pair = part.split('=');
        if (pair.length != 2 || pair[0].trim().isEmpty || n(pair[1]) <= 0) {
          msg('صيغة الوحدات الإضافية غير صحيحة. استخدم: قطعة=12، علبة=6'); return;
        }
        parsedUnits.add({'name': pair[0].trim(), 'factor': n(pair[1])});
      }
    }
    setState(() {
      item['name'] = newName;
      item['type'] = newType;
      item['unit'] = v['unit'];
      item['units'] = parsedUnits;
      item['purchasePrice'] = n(v['purchasePrice']);
      item['salePrice'] = n(v['salePrice']);
      item['minStock'] = n(v['minStock']);
      if (oldName != newName || oldType != newType) {
        for (final key in ['purchases', 'sales', 'stockIssues']) {
          for (final row in data[key]!) {
            if (row['name'] == oldName && normalizeType(row['type']) == oldType) {
              row['name'] = newName;
              row['type'] = newType;
            }
          }
        }
        for (final production in data['productions']!) {
          if (oldType == 'مصنّع' && production['name'] == oldName) production['name'] = newName;
          final consumed = production['consumed'];
          if (consumed is List) for (final ingredient in consumed.whereType<Map>()) {
            if (ingredient['name'] == oldName && normalizeType(ingredient['type']) == oldType) {
              ingredient['name'] = newName;
              ingredient['type'] = newType;
            }
          }
        }
        for (final recipe in data['recipes']!) {
          final ingredients = recipe['ingredients'];
          if (ingredients is List) for (final ingredient in ingredients.whereType<Map>()) {
            if (ingredient['name'] == oldName && normalizeType(ingredient['type']) == oldType) {
              ingredient['name'] = newName;
              ingredient['type'] = newType;
            }
          }
          if (recipe['name'] == oldName && oldType == 'مصنّع') recipe['name'] = newName;
        }
      }
    });
    await saveData();
    msg('تم تعديل الصنف وتحديث ارتباطاته');
  }

  // ---------------- الصندوق ----------------

  double get totalSales => data['sales']!
      .fold(0, (a, b) => a + n(b['total']));

  double get totalPurchases => data['purchases']!
      .fold(0, (a, b) => a + n(b['total']));

  double get totalExpenses => data['expenses']!
      .fold(0, (a, b) => a + n(b['amount']));

  double get cashBalance {
    double balance = 0;
    for (final invoice in invoiceGroups('sales')) {
      final rows = (invoice['rows'] as List).cast<Map<String,dynamic>>();
      if (rows.isEmpty) continue;
      final first = rows.first;
      if (first.containsKey('paidAmount')) balance += n(first['paidAmount']);
      else if (first['payment'] != 'آجل') balance += rows.fold<double>(0,(a,r)=>a+n(r['total']));
    }
    for (final invoice in invoiceGroups('purchases')) {
      final rows = (invoice['rows'] as List).cast<Map<String,dynamic>>();
      if (rows.isEmpty) continue;
      final first = rows.first;
      if (first.containsKey('paidAmount')) balance -= n(first['paidAmount']);
      else if (first['payment'] != 'آجل') balance -= rows.fold<double>(0,(a,r)=>a+n(r['total']));
    }
    for (final e in data['expenses']!) { if (e['payment'] != 'آجل' && e['payment'] != 'داخلي') balance -= n(e['amount']); }
    for (final p in data['debtPayments']!) { if (p['direction']=='in') balance += n(p['amount']); if (p['direction']=='out') balance -= n(p['amount']); }
    for (final m in data['cashMovements']!) { if (m['type']=='إيداع') balance += n(m['amount']); if (m['type']=='سحب شخصي') balance -= n(m['amount']); }
    return balance;
  }

  bool ensureCashAvailable(double required, {double? available}) {
    final currentAvailable = available ?? cashBalance;
    if (required > currentAvailable + 0.000001) {
      msg('رصيد الصندوق غير كافٍ. المتاح: ${money(currentAvailable)}، والمطلوب: ${money(required)}');
      return false;
    }
    return true;
  }

  Future<String?> _promptCashPassword(String title) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'كلمة المرور', border: OutlineInputBorder()),
          onSubmitted: (value) => Navigator.pop(ctx, value),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('تأكيد')),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<bool> _authorizeCashAction() async {
    final saved = settings['cashPassword']?.toString() ?? '';
    if (saved.isEmpty) {
      msg('يجب تعيين كلمة مرور الصندوق من الإعدادات أولاً');
      return false;
    }
    final entered = await _promptCashPassword('تأكيد صلاحية عملية الصندوق');
    if (entered == null) return false;
    if (entered != saved) {
      msg('كلمة المرور غير صحيحة، لم يتم تنفيذ العملية');
      return false;
    }
    return true;
  }

  Future<void> setCashPassword() async {
    final oldPassword = settings['cashPassword']?.toString() ?? '';
    if (oldPassword.isNotEmpty) {
      final current = await _promptCashPassword('أدخل كلمة المرور الحالية');
      if (current == null) return;
      if (current != oldPassword) { msg('كلمة المرور الحالية غير صحيحة'); return; }
    }
    final first = TextEditingController();
    final second = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(oldPassword.isEmpty ? 'تعيين كلمة مرور الصندوق' : 'تغيير كلمة مرور الصندوق'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: first, obscureText: true, autofocus: true, decoration: const InputDecoration(labelText: 'كلمة المرور الجديدة', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: second, obscureText: true, decoration: const InputDecoration(labelText: 'تأكيد كلمة المرور', border: OutlineInputBorder())),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, first.text == second.text && first.text.trim().isNotEmpty ? first.text : ''), child: const Text('حفظ')),
        ],
      ),
    );
    first.dispose();
    second.dispose();
    if (value == null) return;
    if (value.isEmpty) { msg('كلمتا المرور غير متطابقتين أو كلمة المرور فارغة'); return; }
    setState(() => settings['cashPassword'] = value);
    await saveData();
    msg('تم حفظ كلمة مرور الصندوق');
  }

  Future<void> addCashMovement() async {
    if (!await _authorizeCashAction()) return;
    final v = await form(
      title: 'حركة الصندوق',
      fields: [
        FormInput('type', 'نوع الحركة',
            options: const ['إيداع', 'سحب شخصي'], initial: 'إيداع'),
        FormInput('amount', 'المبلغ', numeric: true),
        FormInput('note', 'البيان', required: false),
        FormInput('date', 'التاريخ',
            initial: today(), isDate: true),
      ],
    );

    if (v == null) return;

    final amount = n(v['amount']);
    if (amount <= 0) {
      msg('أدخل مبلغاً صحيحاً');
      return;
    }

    if (v['type'] == 'سحب شخصي' && !ensureCashAvailable(amount)) return;

    await addRecord('cashMovements', {
      ...v,
      'amount': amount,
    });
  }

  Future<void> editCashMovement(Map<String, dynamic> movement) async {
    if (!await _authorizeCashAction()) return;
    final oldType = movement['type']?.toString() ?? 'إيداع';
    final oldAmount = n(movement['amount']);
    final balanceWithoutThisMovement = cashBalance + (oldType == 'إيداع' ? -oldAmount : oldAmount);
    final v = await form(
      title: 'تعديل حركة الصندوق',
      fields: [
        FormInput('type', 'نوع الحركة', options: const ['إيداع', 'سحب شخصي'], initial: oldType),
        FormInput('amount', 'المبلغ', numeric: true, initial: oldAmount.toString()),
        FormInput('note', 'البيان', initial: movement['note']?.toString() ?? '', required: false),
        FormInput('date', 'التاريخ', initial: movement['date']?.toString() ?? today(), isDate: true),
      ],
    );
    if (v == null) return;
    final amount = n(v['amount']);
    if (amount <= 0) { msg('أدخل مبلغاً صحيحاً'); return; }
    final newEffect = v['type'] == 'إيداع' ? amount : -amount;
    if (balanceWithoutThisMovement + newEffect < -0.000001) {
      msg('لا يمكن تعديل الحركة لأن ذلك سيجعل رصيد الصندوق سالباً'); return;
    }
    setState(() {
      movement['type'] = v['type'];
      movement['amount'] = amount;
      movement['note'] = v['note'] ?? '';
      movement['date'] = v['date'];
    });
    await saveData();
    msg('تم تعديل حركة الصندوق وتحديث الرصيد');
  }

  Future<void> deleteCashMovement(Map<String, dynamic> movement) async {
    if (!await _authorizeCashAction()) return;
    final amount = n(movement['amount']);
    final type = movement['type']?.toString() ?? '';
    final effect = type == 'إيداع' ? amount : -amount;
    final resultingBalance = cashBalance - effect;
    if (resultingBalance < -0.000001) {
      msg('لا يمكن حذف هذا الإيداع لأن رصيد الصندوق سيصبح سالباً. راجع الحركات اللاحقة أولاً.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد حذف حركة الصندوق'),
        content: Text('سيتم حذف حركة "$type" بمبلغ ${money(amount)} وتحديث رصيد الصندوق. هل تريد المتابعة؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف الحركة')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => data['cashMovements']!.remove(movement));
    await saveData();
    msg('تم حذف حركة الصندوق وتحديث الرصيد');
  }

  // ---------------- النسخ الاحتياطي والاستعادة ----------------

  Future<void> backupData() async {
    try {
      final backup = {
        'app': 'ammar_sweets_accounting',
        'version': 5,
        'createdAt': DateTime.now().toIso8601String(),
        'data': data,
        'settings': settings,
      };

      final bytes = Uint8List.fromList(
        utf8.encode(
          const JsonEncoder.withIndent('  ').convert(backup),
        ),
      );

      final directory = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'اختر مجلد حفظ النسخة الاحتياطية',
      );
      if (directory == null || directory.trim().isEmpty) return;

      const baseName = 'ammar_sweets_backup';
      var fileName = '$baseName.json';
      var file = File('$directory/$fileName');
      var suffix = 1;
      while (await file.exists()) {
        fileName = '${baseName}$suffix.json';
        file = File('$directory/$fileName');
        suffix++;
      }
      await file.writeAsBytes(bytes, flush: true);
      msg('تم حفظ النسخة الاحتياطية باسم $fileName');
    } catch (e) {
      msg('تعذر إنشاء النسخة الاحتياطية: $e');
    }
  }

  Future<void> restoreData() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );

      if (result == null || result.files.single.bytes == null) return;

      final decoded = jsonDecode(
        utf8.decode(result.files.single.bytes!),
      );

      if (decoded is! Map ||
          decoded['app'] != 'ammar_sweets_accounting' ||
          decoded['data'] is! Map) {
        msg('الملف ليس نسخة احتياطية صالحة');
        return;
      }

      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('تأكيد الاستعادة'),
          content: const Text(
            'سيتم استبدال البيانات الحالية بالبيانات الموجودة في الملف. '
            'هل تريد المتابعة؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('استعادة'),
            ),
          ],
        ),
      );

      if (confirm != true) return;

      final restored = Map<String, dynamic>.from(decoded['data']);
      final restoredSettings = decoded['settings'];
      settings = restoredSettings is Map
          ? {...defaultSettings(), ...Map<String, dynamic>.from(restoredSettings)}
          : defaultSettings();

      for (final key in data.keys) {
        final value = restored[key];
        if (value is List) {
          data[key] = value
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        } else {
          data[key] = [];
        }
      }

      await saveData();
      setState(() {});
      msg('تمت استعادة البيانات');
    } catch (e) {
      msg('تعذرت الاستعادة: $e');
    }
  }

  // ---------------- واجهات مساعدة ----------------

  Widget heading(String title, String subtitle) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget summary(String title, String value, IconData icon) {
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: const Color(0xFFB89550).withOpacity(.15),
          child: Icon(icon, color: const Color(0xFF947333)),
        ),
        title: Text(title),
        subtitle: Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 19),
        ),
      ),
    );
  }

  Widget smallCashSummary() {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
        dense: true,
        leading: const CircleAvatar(
          radius: 19,
          child: Icon(Icons.account_balance, size: 20),
        ),
        title: const Text('رصيد الصندوق'),
        trailing: Text(
          money(cashBalance),
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
        ),
      ),
    );
  }

  Widget homePage() {
    final todayDate = dateOnly(DateTime.now());
    final salesToday = periodSum('sales', 'total', todayDate, todayDate);
    final purchasesToday = periodSum('purchases', 'total', todayDate, todayDate);
    final expensesToday = periodSum('expenses', 'amount', todayDate, todayDate);
    final receivedToday = invoicePaidSum('sales', todayDate, todayDate);
    final paidPurchasesToday = invoicePaidSum('purchases', todayDate, todayDate);
    final paidExpensesToday = data['expenses']!.where((row) {
      final d = rowDate(row);
      return d != null && dateOnly(d) == todayDate && row['payment'] != 'آجل' && row['payment'] != 'داخلي';
    }).fold<double>(0, (sum, row) => sum + n(row['amount']));

    Widget metric(String title, double value, IconData icon) => Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: const Color(0xFFB89550)),
              const SizedBox(height: 7),
              Text(title, textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 7),
              Text(money(value), textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            ],
          ),
        ),
      ),
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 20),
      children: [
        Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: const Color(0xFF171717),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text((settings['storeName'] ?? 'حلويات عمار').toString(),
                style: const TextStyle(color: Color(0xFFD8BC7B), fontSize: 25, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              const Text('إدارة المحل والمخزون والتصنيع', style: TextStyle(color: Colors.white70)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: SizedBox(width: double.infinity,
            child: FilledButton.icon(onPressed: addSale,
              icon: const Icon(Icons.add_shopping_cart), label: const Text('إنشاء فاتورة بيع'))),
        ),
        const SizedBox(height: 8),
        Row(children: [
          metric('مجموع مبيعات اليوم', salesToday, Icons.point_of_sale),
          metric('المقبوض فعلياً', receivedToday, Icons.payments),
        ]),
        Row(children: [
          metric('مجموع مشتريات اليوم', purchasesToday, Icons.shopping_cart),
          metric('المدفوع فعلياً', paidPurchasesToday, Icons.price_check),
        ]),
        Row(children: [
          metric('مجموع مصاريف اليوم', expensesToday, Icons.money_off),
          metric('المدفوع فعلياً', paidExpensesToday, Icons.account_balance_wallet),
        ]),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
            child: Column(children: [
              const Text('رصيد الصندوق', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text(money(cashBalance), style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold, color: Color(0xFFB89550))),
            ]),
          ),
        ),
        summary('عدد أصناف المخزن', '${stockItems.length}', Icons.inventory_2),
      ],
    );
  }

  // ---------------- تفاصيل السجلات ----------------

  String fieldLabel(String key) {
    const labels = <String, String>{
      'type': 'التصنيف', 'quantity': 'الكمية', 'unit': 'الوحدة',
      'price': 'سعر الوحدة', 'total': 'الإجمالي', 'payment': 'طريقة الدفع',
      'date': 'التاريخ', 'amount': 'المبلغ', 'note': 'ملاحظات',
      'totalCost': 'تكلفة التصنيع', 'unitCost': 'تكلفة الوحدة',
      'purchasePrice': 'سعر الشراء الافتراضي', 'salePrice': 'سعر البيع الافتراضي', 'minStock': 'الحد الأدنى للمخزون',
      'baseOutput': 'كمية الناتج المرجعية', 'name': 'الاسم', 'supplier': 'المورد',
    };
    return labels[key] ?? key;
  }

  String displayValue(String key, dynamic value) {
    if (value == null) return '';
    if (key == 'direction') {
      return value == 'in' ? 'لنا' : 'علينا';
    }
    if (key == 'type') return normalizeType(value);
    if (key == 'price' ||
        key == 'total' ||
        key == 'amount' ||
        key == 'totalCost' ||
        key == 'unitCost' ||
        key == 'purchasePrice' ||
        key == 'salePrice') {
      return money(n(value));
    }
    return value.toString();
  }

  Future<void> showRecordDetails(
    String key,
    Map<String, dynamic> row,
  ) async {
    final details = <Widget>[];

    void addLine(String label, dynamic value, [String field = '']) {
      if (value == null || value.toString().isEmpty) return;
      details.add(
        ListTile(
          dense: true,
          title: Text(label),
          trailing: Text(
            displayValue(field, value),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      );
    }

    addLine('الصنف / المنتج', row['name']);
    addLine('التصنيف', row['type'], 'type');
    addLine('الكمية', row['quantity']);
    addLine('الوحدة', row['unit']);
    addLine('سعر الوحدة', row['price'], 'price');
    addLine('الإجمالي', row['total'], 'total');
    addLine('تكلفة التصنيع', row['totalCost'], 'totalCost');
    addLine('تكلفة الوحدة', row['unitCost'], 'unitCost');
    addLine('طريقة الدفع', row['payment']);
    addLine('التاريخ', row['date']);
    addLine('المورد / العميل', row['party']);
    addLine('الملاحظات', row['note']);

    final consumed = row['consumed'];
    if (consumed is List && consumed.isNotEmpty) {
      details.add(const Divider());
      details.add(const ListTile(
        title: Text(
          'المواد المستهلكة',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ));

      for (final item in consumed) {
        if (item is! Map) continue;
        details.add(ListTile(
          dense: true,
          title: Text('${item['name']} (${item['type']})'),
          subtitle: Text(
            '${item['quantity']} ${item['unit'] ?? ''}',
          ),
          trailing: Text(money(n(item['totalCost']))),
        ));
      }
    }

    final ingredients = row['ingredients'];
    if (ingredients is List && ingredients.isNotEmpty) {
      details.add(const Divider());
      details.add(const ListTile(
        title: Text('مكونات الوصفة',
            style: TextStyle(fontWeight: FontWeight.bold)),
      ));

      for (final item in ingredients) {
        if (item is! Map) continue;
        details.add(ListTile(
          dense: true,
          title: Text('${item['name']} (${item['type']})'),
          trailing: Text(
            '${item['quantity']} ${item['unit'] ?? ''}',
          ),
        ));
      }
    }

    final packaging = row['packaging'];
    if (packaging is List && packaging.isNotEmpty) {
      details.add(const Divider());
      details.add(const ListTile(
        title: Text('مواد التغليف',
            style: TextStyle(fontWeight: FontWeight.bold)),
      ));

      for (final item in packaging) {
        if (item is! Map) continue;
        details.add(ListTile(
          dense: true,
          title: Text(item['name'].toString()),
          trailing: Text('${item['quantity']} ${item['unit'] ?? ''}'),
        ));
      }
    }

    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تفاصيل السجل'),
        content: SizedBox(
          width: 450,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: details,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  List<Map<String, dynamic>> invoiceGroups(String keyName) {
    final grouped = <String, Map<String, dynamic>>{};
    final rows = data[keyName]!;
    for (var index = 0; index < rows.length; index++) {
      final row = rows[index];
      final id = row['invoiceId']?.toString();
      final groupKey = (id != null && id.isNotEmpty) ? id : 'legacy-$index';
      grouped.putIfAbsent(groupKey, () => {
            'invoiceId': id,
            'invoiceNumber': row['invoiceNumber'],
            'party': row['party'],
            'payment': row['payment'],
            'paidAmount': row['paidAmount'],
            'balance': row['balance'],
            'previousBalance': row['previousBalance'],
            'date': row['date'],
            'createdAt': row['createdAt'],
            'rows': <Map<String, dynamic>>[],
            'firstIndex': index,
          });
      (grouped[groupKey]!['rows'] as List<Map<String, dynamic>>).add(row);
    }
    return grouped.values.toList().reversed.toList();
  }

  Future<void> showInvoiceDetails(
    String keyName,
    Map<String, dynamic> invoice,
  ) async {
    final lines = invoice['rows'] as List<Map<String, dynamic>>;
    final total = lines.fold<double>(
      0,
      (sum, row) => sum + n(row['total']),
    );
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          '${keyName == 'sales' ? 'فاتورة مبيعات' : 'فاتورة مشتريات'}'
          '${invoice['invoiceNumber'] == null ? '' : ' رقم ${invoice['invoiceNumber']}'}',
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('الطرف: ${invoice['party'] ?? '-'}'),
                Text('التاريخ: ${invoice['date'] ?? '-'}'),
                Text('طريقة الدفع: ${invoice['payment'] ?? '-'}'),
                const Divider(),
                ...lines.map((row) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${row['name']} (${normalizeType(row['type'])})'),
                      subtitle: Text(
                        '${row['quantity']} ${row['unit'] ?? ''} × '
                        '${money(n(row['price']))}',
                      ),
                      trailing: Text(money(n(row['total']))),
                    )),
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'إجمالي الفاتورة',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  trailing: Text(
                    money(total),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (keyName == 'sales')
            FilledButton.icon(
              onPressed: () => printSalesInvoice(
                invoice,
                a4Pdf: settings['invoiceDefaultPrintFormat'] == 'a4',
              ),
              icon: const Icon(Icons.print),
              label: const Text('طباعة الفاتورة'),
            ),
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إغلاق')),
        ],
      ),
    );
  }

  Future<void> printSalesInvoice(Map<String, dynamic> invoice, {bool a4Pdf = false}) async {
    final rows = (invoice['rows'] as List).whereType<Map>().toList();
    final total = rows.fold<double>(0.0, (sum, row) => sum + n(row['total']));
    final id = invoice['invoiceId']?.toString();
    final debt = data['debts']!.where((entry) => id != null && entry['invoiceId']?.toString() == id && entry['direction'] == 'in')
        .fold<double>(0.0, (sum, entry) => sum + n(entry['remaining']));
    final previous = invoice['previousBalance'] != null
        ? n(invoice['previousBalance'])
        : (partyBalance(invoice['party']?.toString() ?? '', 'in') - debt).clamp(0.0, double.infinity).toDouble();
    final hasInvoiceDebt = id != null && data['debts']!.any((entry) => entry['invoiceId']?.toString() == id && entry['direction'] == 'in');
    final currentBalance = hasInvoiceDebt ? debt : (rows.isNotEmpty && rows.first['balance'] != null
        ? n(rows.first['balance']) : (invoice['payment'] == 'آجل' ? total : 0.0));
    final paid = (total - currentBalance).clamp(0.0, double.infinity).toDouble();
    final fontData = await rootBundle.load('assets/fonts/NotoSansArabic-Regular.ttf');
    final font = pw.Font.ttf(fontData);
    final doc = pw.Document();
    // PDF A4 has its own readable layout; thermal-roll dimensions remain unchanged.
    final paperWidthMm = (int.tryParse(settings['invoicePaperWidth']?.toString() ?? '') ?? 80) == 58 ? 58.0 : 80.0;
    final paperWidth = paperWidthMm * PdfPageFormat.mm;
    final compact = !a4Pdf && paperWidthMm == 58;
    final a4FontSize = ((settings['invoiceA4FontSize'] as num?)?.toDouble() ?? 11.0).clamp(9.0, 13.0).toDouble();
    final a4Style = settings['invoiceA4Style'] is Map
        ? Map<String, dynamic>.from(settings['invoiceA4Style'] as Map)
        : <String, dynamic>{};
    final a4Alignment = (a4Style['alignment'] ?? 'يمين').toString();
    final a4TextAlign = a4Alignment == 'يسار' ? pw.TextAlign.left
        : a4Alignment == 'وسط' ? pw.TextAlign.center : pw.TextAlign.right;
    final a4CrossAlignment = a4Alignment == 'وسط'
        ? pw.CrossAxisAlignment.center : pw.CrossAxisAlignment.stretch;
    final a4LineSpacing = ((a4Style['lineSpacing'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 6.0).toDouble();
    final a4Bold = a4Style['bold'] == true;
    final a4ColorHex = (a4Style['color'] ?? '#222222').toString().replaceFirst('#', '');
    final a4TextColor = PdfColor.fromInt(int.parse('FF$a4ColorHex', radix: 16));
    final a4Weight = a4Bold ? pw.FontWeight.bold : pw.FontWeight.normal;
    final margin = a4Pdf ? 24.0 : (compact ? 4.0 : 6.0);
    final bodySize = a4Pdf ? a4FontSize : (compact ? 7.0 : 8.5);
    final smallSize = a4Pdf ? (a4FontSize - 1.0).clamp(9.0, 12.0).toDouble() : (compact ? 6.2 : 7.5);
    final storeTitleSize = a4Pdf ? (a4FontSize + 5.0) : (compact ? 12.0 : 15.0);
    final created = parseDate(invoice['createdAt']) ?? parseDate(invoice['date']) ?? DateTime.now();
    final dateText = '${created.year.toString().padLeft(4, '0')}-${created.month.toString().padLeft(2, '0')}-${created.day.toString().padLeft(2, '0')}';
    final timeText = invoice['createdAt'] == null
        ? '--:--'
        : '${created.hour.toString().padLeft(2, '0')}:${created.minute.toString().padLeft(2, '0')}';
    final ending = settings['invoicePrintEnding'] is Map
        ? Map<String, dynamic>.from(settings['invoicePrintEnding'] as Map) : <String, dynamic>{};
    final endingText = (ending['content'] ?? 'شكراً لثقتكم بـ{اسم المحل}').toString()
        .replaceAll('{اسم المحل}', (settings['storeName'] ?? 'حلويات عمار').toString())
        .replaceAll('{الهاتف}', (settings['storePhone'] ?? '').toString())
        .replaceAll('{العنوان}', (settings['storeAddress'] ?? '').toString());
    final endingSize = a4Pdf
        ? a4FontSize
        : ((ending['fontSize'] as num?)?.toDouble() ?? 10.0).clamp(7.0, 16.0).toDouble();
    doc.addPage(pw.MultiPage(
      pageFormat: a4Pdf
          ? PdfPageFormat.a4
          : PdfPageFormat(paperWidth, 2000 * PdfPageFormat.mm, marginAll: margin),
      theme: pw.ThemeData.withFont(base: font, bold: font),
      maxPages: a4Pdf ? 20 : 1,
      build: (ctx) => [
        pw.Center(child: pw.Container(
          width: a4Pdf ? 420 : paperWidth - (margin * 2),
          child: pw.Directionality(textDirection: pw.TextDirection.rtl, child: pw.Column(
          crossAxisAlignment: a4Pdf ? a4CrossAlignment : pw.CrossAxisAlignment.stretch,
          children: [
            pw.Center(child: pw.Text((settings['storeName'] ?? 'حلويات عمار').toString(), textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: font, fontSize: storeTitleSize, fontWeight: pw.FontWeight.bold))),
            if ((settings['storePhone'] ?? '').toString().trim().isNotEmpty)
              pw.Center(child: pw.Text('الهاتف: ${settings['storePhone']}', style: pw.TextStyle(font: font, fontSize: smallSize))),
            if ((settings['storeAddress'] ?? '').toString().trim().isNotEmpty)
              pw.Center(child: pw.Text('العنوان: ${settings['storeAddress']}', textAlign: pw.TextAlign.center, style: pw.TextStyle(font: font, fontSize: smallSize))),
            pw.Divider(thickness: .7),
            pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
              pw.Expanded(child: pw.Text('رقم الفاتورة: ${invoice['invoiceNumber'] ?? '-'}', style: pw.TextStyle(font: font, fontSize: bodySize, fontWeight: pw.FontWeight.bold))),
              pw.Text('$dateText  $timeText', textDirection: pw.TextDirection.ltr, style: pw.TextStyle(font: font, fontSize: smallSize)),
            ]),
            pw.SizedBox(height: 3),
            pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
              pw.Expanded(child: pw.Text('الزبون: ${invoice['party'] ?? '-'}', style: pw.TextStyle(font: font, fontSize: bodySize))),
              pw.Text('النوع: ${invoice['payment'] ?? 'نقدي'}', style: pw.TextStyle(font: font, fontSize: bodySize, fontWeight: pw.FontWeight.bold)),
            ]),
            pw.Divider(thickness: .7),
            for (var i = 0; i < rows.length; i++) ...[
              pw.Container(padding: pw.EdgeInsets.symmetric(vertical: a4Pdf ? a4LineSpacing : 1), child: pw.Column(crossAxisAlignment: a4Pdf ? a4CrossAlignment : pw.CrossAxisAlignment.stretch, children: [
                pw.Text('${i + 1}. ${rows[i]['name'] ?? 'صنف'}', textAlign: a4Pdf ? a4TextAlign : pw.TextAlign.right, style: pw.TextStyle(font: font, fontSize: bodySize, fontWeight: a4Pdf ? a4Weight : pw.FontWeight.bold, color: a4Pdf ? a4TextColor : null)),
                pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                  pw.Expanded(child: pw.Text('${rows[i]['quantity'] ?? ''} ${rows[i]['unit'] ?? ''} × ${money(n(rows[i]['price']))}', textAlign: a4Pdf ? a4TextAlign : pw.TextAlign.right, style: pw.TextStyle(font: font, fontSize: smallSize, fontWeight: a4Pdf ? a4Weight : pw.FontWeight.normal, color: a4Pdf ? a4TextColor : null))),
                  pw.Text(money(n(rows[i]['total'])), style: pw.TextStyle(font: font, fontSize: bodySize, fontWeight: a4Pdf ? a4Weight : pw.FontWeight.normal, color: a4Pdf ? a4TextColor : null)),
                ]),
              ])),
              pw.Divider(color: PdfColors.grey400, thickness: .35),
            ],
            pw.SizedBox(height: a4Pdf ? a4LineSpacing : 3),
            _receiptTotalLine(font, 'إجمالي الفاتورة', money(total), bodySize, bold: true),
            _receiptTotalLine(font, 'رصيد سابق', money(previous), smallSize),
            _receiptTotalLine(font, 'إجمالي المستحق', money(previous + total), bodySize, bold: true),
            _receiptTotalLine(font, 'المدفوع', money(paid), smallSize),
            _receiptTotalLine(font, 'الباقي من الفاتورة', money(currentBalance), smallSize),
            _receiptTotalLine(font, 'إجمالي المتبقي', money(previous + currentBalance), bodySize, bold: true),
            pw.Divider(thickness: .7),
            pw.SizedBox(height: 5),
            pw.Center(child: pw.Text(endingText, textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: font, fontSize: endingSize, color: PdfColors.grey900))),
          ],
        )),
        )),
      ],
    ));
    await Printing.layoutPdf(onLayout: (_) async => doc.save(), name: 'invoice_${invoice['invoiceNumber'] ?? ''}.pdf');
  }

  pw.Widget _receiptTotalLine(pw.Font font, String label, String value, double size, {bool bold = false}) =>
      pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 1), child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(child: pw.Text(label, style: pw.TextStyle(font: font, fontSize: size, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal))),
          pw.Text(value, style: pw.TextStyle(font: font, fontSize: size, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        ],
      ));

  Future<void> editInvoiceGroup(
    String keyName,
    Map<String, dynamic> invoice,
  ) async {
    final sale = keyName == 'sales';
    final invoiceId = invoice['invoiceId']?.toString();
    if (invoiceId == null || invoiceId.isEmpty) {
      msg('هذه فاتورة قديمة لا تملك رقم ربط داخلياً، لذلك لا يمكن تعديلها بأمان.');
      return;
    }

    final oldRows = (invoice['rows'] as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final items = availableItemsForInvoice(sale: sale);
    for (final row in oldRows) {
      final exists = items.any((item) => item['name'] == row['name'] && normalizeType(item['type']) == normalizeType(row['type']));
      if (!exists) {
        items.add({'name': row['name'], 'type': normalizeType(row['type']), 'unit': row['baseUnit'] ?? row['unit'] ?? 'كغ'});
      }
    }

    final edited = await invoiceEditor(
      items: items,
      sale: sale,
      initialInvoice: invoice,
    );
    if (edited == null) return;
    final lines = (edited['lines'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    if (lines.isEmpty) {
      msg('يجب أن تحتوي الفاتورة على صنف واحد على الأقل');
      return;
    }

    // في فواتير الشراء، اطلب معامل التحويل فقط للأكياس الجديدة التي لا تملكه.
    if (!sale) {
      for (final line in lines) {
        if (normalizeType(line['type']) == 'تغليف' && n(line['conversionFactor']) <= 0) {
          final conversion = await form(
            title: 'إعداد تحويل مادة التغليف: ${line['name']}',
            fields: [
              FormInput('usageUnit', 'وحدة الاستهلاك', options: const ['قطعة', 'علبة', 'كرتونة'], initial: 'قطعة'),
              FormInput('conversionFactor', 'كم وحدة استهلاك في وحدة الشراء؟', numeric: true),
            ],
          );
          if (conversion == null) return;
          final factor = n(conversion['conversionFactor']);
          if (factor <= 0) { msg('أدخل معامل تحويل صحيحاً'); return; }
          line['usageUnit'] = conversion['usageUnit'];
          line['conversionFactor'] = factor;
        }
      }
    }

    final oldPackaging = <Map<String, dynamic>>[];
    for (final row in oldRows) {
      final used = row['packaging'];
      if (used is List) {
        for (final package in used) {
          if (package is Map) oldPackaging.add(Map<String, dynamic>.from(package));
        }
      }
    }
    if (sale && oldPackaging.isNotEmpty && !lines.any((line) => line['packaging'] is List && (line['packaging'] as List).isNotEmpty)) {
      lines.first['packaging'] = oldPackaging;
    }

    if (!sale) {
      final oldPurchased = <String, double>{};
      final newPurchased = <String, double>{};
      for (final row in oldRows) {
        final type = normalizeType(row['type']);
        final key = '${row['name']}|$type';
        final quantity = type == 'تغليف'
            ? n(row['quantity']) * packagingFactor(row)
            : (row.containsKey('baseQuantity') ? n(row['baseQuantity']) : n(row['quantity']));
        oldPurchased[key] = (oldPurchased[key] ?? 0) + quantity;
      }
      for (final line in lines) {
        final type = normalizeType(line['type']);
        final key = '${line['name']}|$type';
        final quantity = type == 'تغليف'
            ? n(line['quantity']) * packagingFactor(line)
            : (line.containsKey('baseQuantity') ? n(line['baseQuantity']) : n(line['quantity']));
        newPurchased[key] = (newPurchased[key] ?? 0) + quantity;
      }
      for (final key in {...oldPurchased.keys, ...newPurchased.keys}) {
        final parts = key.split('|');
        final resultingStock = stock(parts[0], parts[1]) - (oldPurchased[key] ?? 0) + (newPurchased[key] ?? 0);
        if (resultingStock < -0.0000001) {
          msg('لا يمكن تقليل مشتريات ${parts[0]} إلى هذه الكمية؛ فذلك يجعل المخزون أقل من الكمية المستخدمة حالياً.');
          return;
        }
      }
    }

    if (sale) {
      final oldSold = <String, double>{};
      for (final row in oldRows) {
        final key = '${row['name']}|${normalizeType(row['type'])}';
        oldSold[key] = (oldSold[key] ?? 0) + (row.containsKey('baseQuantity') ? n(row['baseQuantity']) : n(row['quantity']));
      }
      final newSold = <String, double>{};
      for (final line in lines) {
        final key = '${line['name']}|${normalizeType(line['type'])}';
        newSold[key] = (newSold[key] ?? 0) + (line.containsKey('baseQuantity') ? n(line['baseQuantity']) : n(line['quantity']));
      }
      for (final entry in newSold.entries) {
        final parts = entry.key.split('|');
        final available = stock(parts[0], parts[1]) + (oldSold[entry.key] ?? 0);
        if (entry.value > available + 0.0000001) {
          msg('الكمية غير كافية من ${parts[0]}. المتوفر بعد احتساب الفاتورة الحالية: ${available.toStringAsFixed(2)}');
          return;
        }
      }
      final oldPackageTotals = <String, double>{};
      for (final package in oldPackaging) {
        final name = package['name'].toString();
        oldPackageTotals[name] = (oldPackageTotals[name] ?? 0) + n(package['quantity']);
      }
      final newPackageTotals = <String, double>{};
      for (final line in lines) {
        final used = line['packaging'];
        if (used is List) {
          for (final package in used) {
            if (package is Map) {
              final name = package['name'].toString();
              newPackageTotals[name] = (newPackageTotals[name] ?? 0) + n(package['quantity']);
            }
          }
        }
      }
      for (final entry in newPackageTotals.entries) {
        final available = stock(entry.key, 'تغليف') + (oldPackageTotals[entry.key] ?? 0);
        if (entry.value > available + 0.0000001) {
          msg('مخزون التغليف غير كافٍ من ${entry.key}');
          return;
        }
      }
    }

    final party = (edited['party'] ?? '').toString().trim().isEmpty
        ? (sale ? 'زبون نقدي' : 'مورد عام')
        : edited['party'].toString().trim();
    final total = lines.fold<double>(0, (sum, row) => sum + n(row['total']));
    final paidAmount = (sale && party == 'زبون نقدي') ? total : n(edited['paidAmount']).clamp(0.0, total).toDouble();
    final payment = paidAmount >= total - 0.000001 ? 'نقدي' : 'آجل';
    final oldDebtIndex = data['debts']!.indexWhere((debt) => debt['invoiceId']?.toString() == invoiceId);
    final oldDebt = oldDebtIndex >= 0 ? data['debts']![oldDebtIndex] : null;
    final oldDebtAmount = oldDebt == null ? 0.0 : n(oldDebt['amount']);
    final oldDebtRemaining = oldDebt == null ? 0.0 : n(oldDebt['remaining']);
    final oldInvoiceTotal = oldRows.fold<double>(
      0, (sum, row) => sum + n(row['total']),
    );
    final storedOldPaid = invoice['paidAmount'];
    final oldRecordedPaid = oldRows.isEmpty
        ? 0.0
        : (storedOldPaid != null && n(storedOldPaid) > 0
            ? n(storedOldPaid)
            : (invoice['payment'] == 'آجل' ? 0.0 : oldInvoiceTotal));
    if (!sale && paidAmount > oldRecordedPaid + cashBalance + 0.000001) {
      msg('رصيد الصندوق غير كافٍ. المتاح بعد عكس دفعة الفاتورة السابقة: ${money(cashBalance + oldRecordedPaid)}، والمطلوب: ${money(paidAmount)}');
      return;
    }
    final priorDebtPayments = oldDebt == null ? 0.0 : (oldDebtAmount - oldDebtRemaining - oldRecordedPaid).clamp(0.0, double.infinity);
    final alreadyPaid = priorDebtPayments + paidAmount;
    final oldParty = invoice['party']?.toString() ?? '';
    final oldPayment = invoice['payment']?.toString() ?? 'نقدي';

    // لا ننقل ديناً سُدد جزء منه إلى عميل/مورد آخر أو إلى فاتورة نقدية؛
    // فدفعات الديون القديمة لا ترتبط بسطر فاتورة مستقل في بنية التخزين الحالية.
    if (oldDebt != null && alreadyPaid > 0.000001 &&
        (party != oldParty || payment != oldPayment || payment != 'آجل')) {
      msg('لا يمكن تغيير العميل/المورد أو طريقة الدفع لهذه الفاتورة لأن جزءاً من دينها تم تسديده.');
      return;
    }
    if (oldDebt != null && alreadyPaid > total + 0.000001) {
      msg('إجمالي الفاتورة الجديد أقل من المبلغ الذي تم تسديده من دينها.');
      return;
    }

    final invoiceNumber = invoice['invoiceNumber'];
    final updatedRows = lines.map((line) => <String, dynamic>{
      ...line,
      'payment': payment,
      'paidAmount': paidAmount,
      'balance': oldDebt != null ? (total - alreadyPaid).clamp(0.0,double.infinity) : total - paidAmount,
      'previousBalance': invoice['previousBalance'] ?? (sale ? partyBalance(party, 'in') : 0),
      'party': party,
      'date': edited['date'],
      'createdAt': invoice['createdAt'] ?? DateTime.now().toIso8601String(),
      'invoiceId': invoiceId,
      'invoiceNumber': invoiceNumber,
      'invoiceTotal': total,
    }).toList();

    setState(() {
      data[keyName]!.removeWhere((row) => row['invoiceId']?.toString() == invoiceId);
      data[keyName]!.addAll(updatedRows);

      if (paidAmount < total - 0.000001) {
        if (oldDebt != null) {
          oldDebt['party'] = party;
          oldDebt['direction'] = sale ? 'in' : 'out';
          oldDebt['amount'] = total;
          oldDebt['remaining'] = (total - alreadyPaid).clamp(0.0, double.infinity);
          oldDebt['date'] = edited['date'];
          oldDebt['invoiceNumber'] = invoiceNumber;
          oldDebt['note'] = '${sale ? 'فاتورة مبيعات' : 'فاتورة مشتريات'} رقم $invoiceNumber';
        } else {
          data['debts']!.add({
            'direction': sale ? 'in' : 'out',
            'party': party,
            'amount': total,
            'remaining': total - paidAmount,
            'invoiceId': invoiceId,
            'invoiceNumber': invoiceNumber,
            'note': '${sale ? 'فاتورة مبيعات' : 'فاتورة مشتريات'} رقم $invoiceNumber',
            'date': edited['date'],
          });
        }
      } else if (oldDebt != null) {
        data['debts']!.removeWhere((debt) => debt['invoiceId']?.toString() == invoiceId);
      }
    });
    await saveData();
    msg('تم تعديل فاتورة ${sale ? 'المبيعات' : 'المشتريات'} رقم $invoiceNumber');
  }

  Future<void> deleteInvoiceGroup(
    String keyName,
    Map<String, dynamic> invoice,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تأكيد حذف الفاتورة'),
        content: const Text(
          'سيتم حذف جميع أصناف هذه الفاتورة والدين المرتبط بها إن وجد. هل تريد المتابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final id = invoice['invoiceId']?.toString();
    if (id == null || id.isEmpty) {
      final index = invoice['firstIndex'] as int;
      if (index >= 0 && index < data[keyName]!.length) {
        data[keyName]!.removeAt(index);
      }
    } else {
      data[keyName]!.removeWhere((row) => row['invoiceId']?.toString() == id);
      data['debts']!.removeWhere((row) => row['invoiceId']?.toString() == id);
    }
    await saveData();
    if (mounted) setState(() {});
  }

  Widget recordsPage({
    required String title,
    required String subtitle,
    required String keyName,
    required List<String> fields,
    required VoidCallback onAdd,
  }) {
    final allRows = keyName == 'expenses'
        ? data[keyName]!.where((row) => row['isStockIssue'] != true).toList()
        : data[keyName]!;
    final hasDateFilter = ['purchases', 'sales', 'expenses', 'productions'].contains(keyName);
    final rows = hasDateFilter
        ? allRows.where((row) => _isWithinListRange(keyName, row)).toList()
        : allRows;

    return Column(
      children: [
        heading(title, subtitle),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('إضافة جديد'),
            ),
          ),
        ),
        if (hasDateFilter) _listDateRangeBar(keyName),
        Expanded(
          child: rows.isEmpty
              ? Center(child: Text(hasDateFilter && allRows.isNotEmpty ? 'لا توجد سجلات ضمن الفترة المحددة' : 'لا توجد سجلات حتى الآن'))
              : keyName == 'purchases' || keyName == 'sales'
                  ? ListView(
                      children: invoiceGroups(keyName).where((invoice) => _isWithinListRange(keyName, {'date': invoice['date']})).map((invoice) {
                        final lines =
                            invoice['rows'] as List<Map<String, dynamic>>;
                        final total = lines.fold<double>(
                          0,
                          (sum, row) => sum + n(row['total']),
                        );
                        final number = invoice['invoiceNumber'];
                        final count = lines.length;
                        return Card(
                          margin: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          child: ListTile(
                            onTap: () => showInvoiceDetails(keyName, invoice),
                            title: Text(
                              '${keyName == 'sales' ? 'فاتورة مبيعات' : 'فاتورة مشتريات'}'
                              '${number == null ? '' : ' رقم $number'}',
                            ),
                            subtitle: Text(
                              '${invoice['party'] ?? '-'} • ${invoice['date'] ?? '-'}\n'
                              '$count أصناف • ${invoice['payment'] ?? '-'}',
                            ),
                            isThreeLine: true,
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  money(total),
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                                Row(mainAxisSize: MainAxisSize.min, children: [
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: 'تعديل الفاتورة',
                                    icon: const Icon(Icons.edit_outlined, color: Color(0xFFB89550), size: 20),
                                    onPressed: () => editInvoiceGroup(keyName, invoice),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: 'حذف الفاتورة',
                                    icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                                    onPressed: () => deleteInvoiceGroup(keyName, invoice),
                                  ),
                                ]),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    )
                  : ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (context, index) {
                        final row = rows[index];
                        final name = row['name'] ??
                            row['party'] ??
                            row['type'] ??
                            'سجل ${index + 1}';
                        final details = fields
                            .where((f) => row[f] != null)
                            .map((f) => '${fieldLabel(f)}: ${displayValue(f, row[f])}')
                            .join('  •  ');
                        return Card(
                          margin: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          child: ListTile(
                            onTap: () => showRecordDetails(keyName, row),
                            title: Text(name.toString()),
                            subtitle: Text(details),
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              if (keyName == 'recipes' || keyName == 'items' || keyName == 'productions' || keyName == 'expenses')
                                IconButton(
                                  tooltip: 'تعديل',
                                  icon: const Icon(Icons.edit_outlined, color: Color(0xFFB89550)),
                                  onPressed: () {
                                    if (keyName == 'recipes') editRecipe(row);
                                    else if (keyName == 'items') editItem(row);
                                    else if (keyName == 'productions') addProduction(existing: row);
                                    else if (keyName == 'expenses') editExpense(row);
                                  },
                                ),
                              IconButton(
                                tooltip: 'حذف',
                                icon: const Icon(Icons.delete_outline, color: Colors.red),
                                onPressed: () => deleteRecord(keyName, data[keyName]!.indexOf(row)),
                              ),
                            ]),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  // ---------------- المخزون ----------------

  Future<void> addStockAdjustment() async {
    final candidates = stockItems;
    if (candidates.isEmpty) {
      msg('لا توجد أصناف أو مواد مسجلة لتسوية جردها');
      return;
    }
    final labels = candidates.map((item) => '${item['name']} — ${normalizeType(item['type'])}').toList();
    final chosen = await form(
      title: 'اختيار صنف لتسوية الجرد',
      fields: [FormInput('item', 'الصنف / المادة', options: labels)],
    );
    if (chosen == null) return;
    final index = labels.indexOf(chosen['item'] ?? '');
    if (index < 0) return;
    final item = candidates[index];
    final name = item['name'].toString();
    final type = normalizeType(item['type']);
    final definition = findItem(name, type);
    final availableUnits = itemUnits(definition);
    final baseUnit = item['unit']?.toString() ?? 'وحدة';
    final current = stock(name, type);
    final selected = await form(
      title: 'جرد فعلي: $name',
      fields: [
        FormInput('current', 'الرصيد الدفتري الحالي ($baseUnit)', initial: current.toStringAsFixed(3)),
        FormInput('counted', 'الكمية الفعلية بعد العد', numeric: true),
        FormInput('unit', 'وحدة العد', options: availableUnits.map((u) => u['name'].toString()).toList(), initial: baseUnit),
        FormInput('reason', 'سبب التسوية', options: ['جرد فعلي', 'تصحيح خطأ سابق', 'تلف غير مسجل', 'سبب آخر'], initial: 'جرد فعلي'),
        FormInput('note', 'ملاحظات', required: false),
        FormInput('date', 'تاريخ الجرد', initial: today(), isDate: true),
      ],
    );
    if (selected == null) return;
    final entered = n(selected['counted']);
    final unit = selected['unit'] ?? baseUnit;
    final factor = unitFactor(definition, unit);
    final countedBase = factor > 0 ? entered / factor : entered;
    if (entered < 0 || countedBase < 0) {
      msg('الكمية الفعلية لا يمكن أن تكون سالبة');
      return;
    }
    final delta = countedBase - current;
    if (delta.abs() < 0.0000001) {
      msg('لا يوجد فرق بين الرصيد الدفتري والكمية الفعلية؛ لم تُسجل تسوية');
      return;
    }
    final cost = unitCost(name, type);
    final record = <String, dynamic>{
      'adjustmentId': newInvoiceId('ADJ'),
      'name': name,
      'type': type,
      'previousBaseQuantity': current,
      'countedBaseQuantity': countedBase,
      'deltaBaseQuantity': delta,
      'enteredQuantity': entered,
      'unit': unit,
      'unitFactor': factor,
      'baseUnit': baseUnit,
      'unitCost': cost,
      'valueDifference': delta * cost,
      'reason': selected['reason'] ?? 'جرد فعلي',
      'note': selected['note'] ?? '',
      'date': selected['date'] ?? today(),
    };
    setState(() {
      data['stockAdjustments']!.add(record);
      // النقص الناتج عن تلف غير مسجل يعالج كمصروف داخلي غير نقدي، دون التأثير على الصندوق.
      if (delta < 0 && selected['reason'] == 'تلف غير مسجل') {
        data['expenses']!.add({
          'expenseId': record['adjustmentId'],
          'name': 'هدر وتالف - $name',
          'amount': -delta * cost,
          'payment': 'داخلي',
          'supplier': '',
          'note': 'تسوية جرد: ${selected['note'] ?? ''}',
          'date': selected['date'] ?? today(),
          'isStockAdjustment': true,
        });
      }
    });
    await saveData();
    msg('تم تسجيل تسوية الجرد. الرصيد الجديد: ${countedBase.toStringAsFixed(3)} $baseUnit');
  }

  Widget inventoryPage() {
    final allRows = stockItems;
    final totalItems = allRows.length;
    final outOfStockItems = allRows.where((row) =>
        stock(row['name'].toString(), normalizeType(row['type'])) <= 0.000001).length;
    final filteredRows = allRows.where((row) {
      if (inventoryTypeFilter == 'الكل') return true;
      final normalized = normalizeType(row['type']);
      if (inventoryTypeFilter == 'مصنع') return normalized == 'مصنّع';
      return normalized == inventoryTypeFilter;
    }).toList()
      ..sort((a, b) => a['name'].toString().compareTo(b['name'].toString()));
    final filteredStockValue = filteredRows.fold<double>(0, (sum, row) {
      final name = row['name'].toString();
      final type = normalizeType(row['type']);
      final quantity = stock(name, type);
      final lastPrice = type == 'مصنّع'
          ? manufacturedUnitCost(name)
          : latestPurchasePrice(name, type);
      return sum + quantity * lastPrice;
    });

    Widget metricCard({
      required String title,
      required String value,
      required IconData icon,
      required Color color,
    }) {
      final contentFlex = (value.length + (title.length / 4).ceil()).clamp(4, 24).toInt();
      Future<void> copyMetricText(String text) async {
        await Clipboard.setData(ClipboardData(text: text));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تم نسخ النص'), duration: Duration(seconds: 1)),
          );
        }
      }
      return Flexible(
        flex: contentFlex,
        fit: FlexFit.tight,
        child: Card(
          margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
          elevation: 1,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            child: Column(
              children: [
                CircleAvatar(
                  radius: 19,
                  backgroundColor: color.withOpacity(.12),
                  child: Icon(icon, color: color, size: 20),
                ),
                const SizedBox(height: 7),
                GestureDetector(
                  onLongPress: () => copyMetricText(value),
                  child: Text(
                    value,
                    textAlign: TextAlign.center,
                    softWrap: true,
                    style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 3),
                GestureDetector(
                  onLongPress: () => copyMetricText(title),
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    softWrap: true,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    const filterOptions = ['الكل', 'خام', 'جاهز', 'مصنع', 'تغليف'];

    return Column(
      children: [
        heading('المخزون', 'متابعة الكميات والقيمة وآخر أسعار الشراء'),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: addStockAdjustment,
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('تسوية المخزون'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => openReport('inventory', 'تقرير المخزون'),
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('طباعة التقرير'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              metricCard(
                title: 'عدد مواد المخزن',
                value: totalItems.toString(),
                icon: Icons.inventory_2_outlined,
                color: const Color(0xFF947333),
              ),
              metricCard(
                title: 'قيمة مواد المخزن',
                value: money(currentStockValue),
                icon: Icons.payments_outlined,
                color: const Color(0xFF287A55),
              ),
              metricCard(
                title: 'المواد النافذة',
                value: outOfStockItems.toString(),
                icon: Icons.warning_amber_rounded,
                color: Colors.red,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Align(
            alignment: Alignment.centerRight,
            child: Text('تصفية حسب نوع المادة', style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.bold,
            )),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: filterOptions.map((option) {
              final selected = inventoryTypeFilter == option;
              return Padding(
                padding: const EdgeInsetsDirectional.only(end: 7),
                child: ChoiceChip(
                  label: Text(option),
                  selected: selected,
                  onSelected: (_) => setState(() => inventoryTypeFilter = option),
                  selectedColor: const Color(0xFF947333).withOpacity(.20),
                  labelStyle: TextStyle(
                    color: selected ? const Color(0xFF947333) : null,
                    fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  ),
                  side: BorderSide(
                    color: selected ? const Color(0xFF947333) : Theme.of(context).dividerColor,
                  ),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              );
            }).toList(),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Card(
            elevation: 1,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  const Icon(Icons.filter_alt_outlined, color: Color(0xFF287A55)),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      inventoryTypeFilter == 'الكل'
                          ? 'إجمالي قيمة المخزون'
                          : 'إجمالي قيمة المواد بعد التصفية (${inventoryTypeFilter == 'مصنع' ? 'مصنع' : inventoryTypeFilter})',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    money(filteredStockValue),
                    style: const TextStyle(
                      color: Color(0xFF287A55),
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: filteredRows.isEmpty
              ? Center(
                  child: Text(allRows.isEmpty
                      ? 'لا توجد مواد مسجلة في المخزن'
                      : 'لا توجد مواد ضمن هذا التصنيف'),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 16),
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    elevation: 1,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ResponsiveDataTable(
                        headingRowColor: MaterialStateProperty.all(
                          Theme.of(context).colorScheme.surfaceVariant,
                        ),
                        columnSpacing: 22,
                        columns: const [
                          DataColumn(label: Text('المادة')),
                          DataColumn(label: Text('النوع')),
                          DataColumn(label: Text('الكمية')),
                          DataColumn(label: Text('آخر سعر شراء / تصنيع')),
                          DataColumn(label: Text('قيمة المادة')),
                          DataColumn(label: Text('الحالة')),
                        ],
                        rows: filteredRows.map((row) {
                          final name = row['name'].toString();
                          final type = normalizeType(row['type']);
                          final quantity = stock(name, type);
                          final unit = row['unit']?.toString() ?? 'وحدة';
                          final lastPrice = type == 'مصنّع' ? manufacturedUnitCost(name) : latestPurchasePrice(name, type);
                          final available = quantity > 0.000001;
                          return DataRow(cells: [
                            DataCell(Text(name, style: const TextStyle(fontWeight: FontWeight.w600))),
                            DataCell(Text(type == 'مصنّع' ? 'مصنع' : type)),
                            DataCell(Text('${quantity.toStringAsFixed(2)} $unit')),
                            DataCell(Text(money(lastPrice))),
                            DataCell(Text(money(quantity * lastPrice))),
                            DataCell(Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                              decoration: BoxDecoration(
                                color: (available ? Colors.green : Colors.red).withOpacity(.10),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                available ? 'متوفر' : 'نافد',
                                style: TextStyle(
                                  color: available ? Colors.green.shade700 : Colors.red.shade700,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            )),
                          ]);
                        }).toList(),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  // ---------------- البضاعة الناتجة ----------------

  Widget finishedGoodsPage() {
    final grouped = <String, Map<String, dynamic>>{};
    final filteredProductions = data['productions']!.where((row) => _isWithinListRange('finishedGoods', row)).toList();

    for (final production in filteredProductions) {
      final name = production['name'].toString();
      final unit = production['unit'] ?? 'كغ';

      grouped.putIfAbsent(name, () => {
            'name': name,
            'unit': unit,
            'produced': 0.0,
            'cost': 0.0,
          });

      grouped[name]!['produced'] =
          n(grouped[name]!['produced']) + n(production['quantity']);
      grouped[name]!['cost'] =
          n(grouped[name]!['cost']) + n(production['totalCost']);
    }

    return Column(
      children: [
        heading(
          'البضاعة الناتجة',
          'إجمالي الإنتاج للدفعات ضمن الفترة المحددة',
        ),
        _listDateRangeBar('finishedGoods'),
        Expanded(
          child: grouped.isEmpty
              ? const Center(child: Text('لا توجد منتجات مصنعة'))
              : ListView(
                  children: grouped.values.map((item) {
                    final name = item['name'].toString();
                    final quantity = n(item['produced']);
                    final remaining = stock(name, 'مصنّع');

                    return Card(
                      margin: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 5),
                      child: ListTile(
                        title: Text(name),
                        subtitle: Text(
                          'إجمالي الإنتاج: ${quantity.toStringAsFixed(2)} ${item['unit']}\n'
                          'المتبقي الحالي بعد المبيعات: ${remaining.toStringAsFixed(2)} ${item['unit']}',
                        ),
                        isThreeLine: true,
                        trailing: const Icon(Icons.inventory_2),
                        onTap: () {
                          final batches = filteredProductions
                              .where((p) => p['name'] == name)
                              .toList();

                          showDialog<void>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: Text('دفعات $name'),
                              content: SizedBox(
                                width: 420,
                                child: ListView(
                                  shrinkWrap: true,
                                  children: batches.map((batch) {
                                    return ListTile(
                                      title: Text(
                                        '${batch['quantity']} ${batch['unit']}',
                                      ),
                                      subtitle: Text(
                                        'التاريخ: ${batch['date']}\n'
                                        'التكلفة: ${money(n(batch['totalCost']))}',
                                      ),
                                      onTap: () {
                                        Navigator.pop(context);
                                        showRecordDetails(
                                          'productions',
                                          batch,
                                        );
                                      },
                                    );
                                  }).toList(),
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: const Text('إغلاق'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  // ---------------- العملاء والموردون ----------------

  Widget partiesPage(String key, String title) {
    final isCustomer = key == 'customers';
    final rows = data[key]!;

    return Column(
      children: [
        heading(title, 'بيانات الأطراف وأرصدتهم'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => addParty(key, 'إضافة $title'),
              icon: const Icon(Icons.person_add),
              label: Text('إضافة $title'),
            ),
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('لا توجد أسماء مسجلة'))
              : ListView(
                  children: rows.map((row) {
                    final name = row['name'].toString();
                    final balance = partyBalance(
                      name,
                      isCustomer ? 'in' : 'out',
                    );

                    return Card(
                      child: ListTile(
                        title: Text(name),
                        subtitle: Text(
                          'الهاتف: ${row['phone'] ?? '-'}\n'
                          'العنوان: ${row['address'] ?? '-'}',
                        ),
                        isThreeLine: true,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(money(balance), style: const TextStyle(fontWeight: FontWeight.bold)),
                            PopupMenuButton<String>(
                              onSelected: (action) {
                                if (action == 'edit') editParty(key, row);
                                if (action == 'delete') removeParty(key, row);
                              },
                              itemBuilder: (context) => const [
                                PopupMenuItem(value: 'edit', child: Text('تعديل')),
                                PopupMenuItem(value: 'delete', child: Text('حذف')),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  // ---------------- الديون ----------------

  Future<void> editDebt(Map<String, dynamic> debt) async {
    final invoiceId = debt['invoiceId']?.toString();
    final expenseId = debt['expenseId']?.toString();
    final linked = (invoiceId != null && invoiceId.isNotEmpty) ||
        (expenseId != null && expenseId.isNotEmpty);

    if (linked) {
      // السجلات المرتبطة بفاتورة أو مصروف لها أثر محاسبي؛ نسمح بتعديل
      // البيان والتاريخ فقط حتى لا ينفصل الدين عن الحركة الأصلية أو التسديدات.
      final v = await form(
        title: 'تعديل بيانات الدين',
        fields: [
          FormInput('note', 'البيان', initial: debt['note']?.toString() ?? '', required: false),
          FormInput('date', 'التاريخ', initial: debt['date']?.toString() ?? today(), isDate: true),
        ],
      );
      if (v == null) return;
      setState(() {
        debt['note'] = v['note'] ?? '';
        debt['date'] = v['date'];
        if (invoiceId != null && invoiceId.isNotEmpty) {
          final key = debt['direction'] == 'in' ? 'sales' : 'purchases';
          for (final row in data[key]!) {
            if (row['invoiceId']?.toString() == invoiceId) row['date'] = v['date'];
          }
        }
        if (expenseId != null && expenseId.isNotEmpty) {
          for (final expense in data['expenses']!) {
            if (expense['expenseId']?.toString() == expenseId) {
              expense['date'] = v['date'];
            }
          }
        }
      });
      await saveData();
      msg('تم تعديل بيانات الدين المرتبط');
      return;
    }

    final isIn = debt['direction'] == 'in';
    final v = await form(
      title: 'تعديل الدين',
      fields: [
        FormInput('direction', 'نوع الدين', options: const ['لنا', 'علينا'], initial: isIn ? 'لنا' : 'علينا'),
        FormInput('party', 'اسم الطرف', initial: debt['party']?.toString() ?? ''),
        FormInput('amount', 'قيمة الدين', initial: n(debt['amount']).toString(), numeric: true),
        FormInput('remaining', 'المبلغ المتبقي', initial: n(debt['remaining']).toString(), numeric: true),
        FormInput('note', 'البيان', initial: debt['note']?.toString() ?? '', required: false),
        FormInput('date', 'التاريخ', initial: debt['date']?.toString() ?? today(), isDate: true),
      ],
    );
    if (v == null) return;
    final amount = n(v['amount']);
    final remaining = n(v['remaining']);
    if (amount <= 0 || remaining < 0 || remaining > amount) {
      msg('تحقق من قيمة الدين والمبلغ المتبقي');
      return;
    }
    final party = (v['party'] ?? '').trim();
    if (party.isEmpty) { msg('أدخل اسم الطرف'); return; }
    final newDirection = v['direction'] == 'لنا' ? 'in' : 'out';
    final oldParty = debt['party']?.toString() ?? '';
    final oldDirection = debt['direction']?.toString() ?? '';
    if ((oldParty != party || oldDirection != newDirection) &&
        data['debtPayments']!.any((p) => p['party'] == oldParty && p['direction'] == oldDirection)) {
      msg('لا يمكن تغيير الطرف أو نوع الدين لوجود تسديدات سابقة مرتبطة به');
      return;
    }
    setState(() {
      debt['party'] = party;
      debt['direction'] = newDirection;
      debt['amount'] = amount;
      debt['remaining'] = remaining;
      debt['note'] = v['note'] ?? '';
      debt['date'] = v['date'];
    });
    await saveData();
    msg('تم تعديل الدين');
  }

  Future<void> deleteDebt(Map<String, dynamic> debt) async {
    final invoiceId = debt['invoiceId']?.toString();
    final expenseId = debt['expenseId']?.toString();
    final party = debt['party']?.toString() ?? '';
    final direction = debt['direction']?.toString() ?? '';
    final linkedInvoice = invoiceId != null && invoiceId.isNotEmpty;
    final linkedExpense = expenseId != null && expenseId.isNotEmpty;

    if (linkedInvoice) {
      final key = direction == 'in' ? 'sales' : 'purchases';
      final group = invoiceGroups(key).where((g) => g['invoiceId']?.toString() == invoiceId).toList();
      if (group.isEmpty) { msg('تعذر العثور على الفاتورة المرتبطة بهذا الدين'); return; }
      final rows = (group.first['rows'] as List).cast<Map<String, dynamic>>();
      final initialPaid = rows.isEmpty ? 0.0 : (rows.first.containsKey('paidAmount') ? n(rows.first['paidAmount']) : (rows.first['payment'] == 'آجل' ? 0.0 : n(rows.first['total'])));
      final paidAfterInvoice = (n(debt['amount']) - n(debt['remaining']) - initialPaid).clamp(0.0, double.infinity);
      if (paidAfterInvoice > 0.000001) {
        msg('لا يمكن حذف هذا الدين لأن جزءاً منه سُدد لاحقاً. احذف أو عالج التسديدات المرتبطة أولاً.');
        return;
      }
      final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('حذف الدين والفاتورة المرتبطة'),
        content: const Text('هذا الدين ناتج عن فاتورة. حذف الدين سيحذف الفاتورة المرتبطة أيضاً حتى لا تبقى الفاتورة دون دينها. هل تريد المتابعة؟'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف الفاتورة والدين'))],
      ));
      if (ok == true) await deleteInvoiceGroup(key, group.first);
      return;
    }

    if (linkedExpense) {
      final paidAfterInvoice = n(debt['amount']) - n(debt['remaining']);
      if (paidAfterInvoice > 0.000001) {
        msg('لا يمكن حذف هذا الدين لأن جزءاً منه سُدد لاحقاً.');
        return;
      }
    } else if (data['debtPayments']!.any((p) => p['party'] == party && p['direction'] == direction)) {
      msg('لا يمكن حذف الدين لوجود تسديدات لهذا الطرف لا يمكن ربطها بدين محدد بأمان.');
      return;
    }

    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('تأكيد حذف الدين'),
      content: Text(linkedExpense ? 'سيتم حذف المصروف الآجل والدين المرتبط به. هل تريد المتابعة؟' : 'هل تريد حذف هذا الدين؟'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف'))],
    ));
    if (ok != true) return;
    setState(() {
      data['debts']!.remove(debt);
      if (linkedExpense) data['expenses']!.removeWhere((e) => e['expenseId']?.toString() == expenseId);
    });
    await saveData();
    msg('تم حذف الدين');
  }

  Widget debtsPage() {
    final customerTotals = _debtTotalsByParty('in');
    final supplierTotals = _debtTotalsByParty('out');
    final receivables = customerTotals.values.fold<double>(0, (a, b) => a + b);
    final payables = supplierTotals.values.fold<double>(0, (a, b) => a + b);

    return Column(
      children: [
        heading('الديون', 'ملخص الديون المستحقة لنا والديون المستحقة علينا'),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        title: const Text('إجمالي الديون لنا', style: TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: const Text('المبالغ المستحقة عند الزبائن'),
                        trailing: Text(money(receivables), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green, fontSize: 18)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        title: const Text('إجمالي الديون علينا', style: TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: const Text('المبالغ المستحقة للموردين'),
                        trailing: Text(money(payables), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.redAccent, fontSize: 18)),
                      ),
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: addDebtPayment,
                      icon: const Icon(Icons.payments_outlined),
                      label: const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('تسديد دفعة')),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => showDebtsSummaryReport('تقارير الديون'),
                      icon: const Icon(Icons.assessment_outlined),
                      label: const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('تقارير الديون')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ---------------- الصندوق ----------------

  Widget cashPage() {
    final movements = data['cashMovements']!.where((row) => _isWithinListRange('cashMovements', row)).toList();
    return Column(
      children: [
        heading('الصندوق', 'حركة النقدية والإيداعات والسحوبات الشخصية'),
        smallCashSummary(),
        Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: addCashMovement,
              child: const Text('إضافة حركة صندوق'),
            ),
          ),
        ),
        _listDateRangeBar('cashMovements'),
        Expanded(
          child: ListView(
            children: movements.map((row) {
              return ListTile(
                title: Text(row['type'].toString()),
                subtitle: Text(row['date'].toString()),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(money(n(row['amount']))),
                  IconButton(
                    tooltip: 'تعديل الحركة',
                    icon: const Icon(Icons.edit_outlined, color: Color(0xFFB89550)),
                    onPressed: () => editCashMovement(row),
                  ),
                  IconButton(
                    tooltip: 'حذف الحركة',
                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                    onPressed: () => deleteCashMovement(row),
                  ),
                ]),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  // ---------------- الجرد والتقارير ----------------

  double periodSum(
    String key,
    String field,
    DateTime start,
    DateTime end,
  ) {
    return data[key]!.where((row) {
      final date = rowDate(row);
      if (date == null) return false;

      final day = dateOnly(date);
      return !day.isBefore(dateOnly(start)) &&
          !day.isAfter(dateOnly(end));
    }).fold<double>(0, (a, b) => a + n(b[field]));
  }

  double salesType(
    String type,
    DateTime start,
    DateTime end,
  ) {
    return data['sales']!
        .where((row) {
          final date = rowDate(row);
          if (date == null) return false;
          final day = dateOnly(date);
          return normalizeType(row['type']) == type &&
              !day.isBefore(dateOnly(start)) &&
              !day.isAfter(dateOnly(end));
        })
        .fold<double>(0, (a, b) => a + n(b['total']));
  }

  Widget reportCategory(String title, double value) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
        title: Text(title),
        trailing: Text(
          money(value),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Widget salesBreakdown(
    String title,
    DateTime start,
    DateTime end,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(title, 'حسب تصنيف البضاعة المباعة'),
        reportCategory('مبيعات خام', salesType('خام', start, end)),
        reportCategory('مبيعات جاهز', salesType('جاهز', start, end)),
        reportCategory('مبيعات مصنّع', salesType('مصنّع', start, end)),
        ...types
            .where((type) => !['خام', 'جاهز', 'مصنّع', 'تغليف'].contains(type))
            .map((type) => reportCategory('مبيعات $type', salesType(type, start, end))),
        reportCategory(
          'إجمالي المبيعات',
          periodSum('sales', 'total', start, end),
        ),
      ],
    );
  }

  double purchaseTypeSum(String type, DateTime start, DateTime end) {
    return data['purchases']!.where((row) {
      final date = rowDate(row);
      if (date == null) return false;
      final day = dateOnly(date);
      return normalizeType(row['type']) == type &&
          !day.isBefore(dateOnly(start)) && !day.isAfter(dateOnly(end));
    }).fold<double>(0, (sum, row) => sum + n(row['total']));
  }

  List<MapEntry<String, List<Map<String, dynamic>>>> _groupedExpenses(DateTime start, DateTime end) {
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final expense in data['expenses']!) {
      final date = rowDate(expense);
      if (date == null) continue;
      final day = dateOnly(date);
      if (day.isBefore(dateOnly(start)) || day.isAfter(dateOnly(end))) continue;
      final name = (expense['name'] ?? '').toString().trim();
      final category = name.isEmpty ? 'مصروف غير مصنف' : name;
      grouped.putIfAbsent(category, () => <Map<String, dynamic>>[]).add(expense);
    }
    final entries = grouped.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return entries;
  }

  Future<void> _showExpenseCategoryDetails(String category, List<Map<String, dynamic>> rows) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('تفاصيل: $category'),
        content: SizedBox(
          width: 520,
          child: rows.isEmpty
              ? const Text('لا توجد عمليات ضمن الفترة المحددة.')
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: rows.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, index) {
                    final row = rows[index];
                    final date = rowDate(row);
                    final dateLabel = date == null ? 'تاريخ غير محدد' : dateOnly(date).toIso8601String().substring(0, 10);
                    final note = (row['note'] ?? '').toString().trim();
                    return ListTile(
                      title: Text(money(n(row['amount']))),
                      subtitle: Text('$dateLabel • ${row['payment'] ?? 'غير محدد'}${note.isEmpty ? '' : '\n$note'}'),
                    );
                  },
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إغلاق'))],
      ),
    );
  }

  List<Widget> _expenseBreakdown(DateTime start, DateTime end) {
    final groups = _groupedExpenses(start, end);
    return groups.map((entry) {
      final total = entry.value.fold<double>(0, (sum, row) => sum + n(row['amount']));
      return Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        child: ListTile(
          title: Text(entry.key),
          subtitle: Text('${entry.value.length} عملية • اضغط لعرض التفاصيل'),
          trailing: Text(money(total), style: const TextStyle(fontWeight: FontWeight.bold)),
          onTap: () => _showExpenseCategoryDetails(entry.key, entry.value),
        ),
      );
    }).toList();
  }

  Widget purchasesExpensesBreakdown(String title, DateTime start, DateTime end) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(title, 'تفصيل المشتريات والمصاريف حسب الفترة'),
        reportCategory('مشتريات جاهز', purchaseTypeSum('جاهز', start, end)),
        reportCategory('مشتريات خام', purchaseTypeSum('خام', start, end)),
        ...types
            .where((type) => !['خام', 'جاهز', 'تغليف'].contains(type))
            .map((type) => reportCategory('مشتريات $type', purchaseTypeSum(type, start, end))),
        heading('تفصيل المصاريف', 'اضغط على أي نوع مصروف لعرض عملياته'),
        ..._expenseBreakdown(start, end),
        reportCategory('إجمالي المصاريف', periodSum('expenses', 'amount', start, end)),
        reportCategory('إجمالي المشتريات والمصاريف',
            purchaseTypeSum('جاهز', start, end) +
            purchaseTypeSum('خام', start, end) +
            periodSum('expenses', 'amount', start, end)),
      ],
    );
  }

  double estimatedProfit(DateTime start, DateTime end) {
    double revenue = 0;
    double estimatedCost = 0;
    for (final row in data['sales']!) {
      final date = rowDate(row);
      if (date == null) continue;
      final day = dateOnly(date);
      if (day.isBefore(dateOnly(start)) || day.isAfter(dateOnly(end))) continue;
      revenue += n(row['total']);
      estimatedCost += n(row['quantity']) *
          unitCost(row['name'].toString(), normalizeType(row['type']));
    }
    return revenue - estimatedCost - periodSum('expenses', 'amount', start, end);
  }

  Widget profitLossBreakdown(DateTime start, DateTime end, String label) {
    final revenue = periodSum('sales', 'total', start, end);
    final expenses = periodSum('expenses', 'amount', start, end);
    final estimated = estimatedProfit(start, end);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading('الأرباح والخسائر – $label', 'تقدير مبني على المبيعات والتكلفة الحالية'),
        reportCategory('إجمالي المبيعات', revenue),
        heading('تفصيل المصاريف', 'اضغط على أي نوع مصروف لعرض عملياته'),
        ..._expenseBreakdown(start, end),
        reportCategory('إجمالي المصاريف', expenses),
        reportCategory('الربح التقديري بعد التكلفة والمصاريف', estimated),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Text(
            'تنبيه: تكلفة الصنف هنا تعتمد على آخر تكلفة شراء أو تصنيع مسجلة حالياً، وليست التكلفة التاريخية وقت البيع؛ لذلك الرقم تقديري وليس صافي ربح محاسبياً مؤكداً.',
            style: TextStyle(color: Colors.deepOrange),
          ),
        ),
      ],
    );
  }

  double get currentStockValue {
    double value = 0;
    for (final item in stockItems) {
      final type = normalizeType(item['type']);
      value += stock(item['name'].toString(), type) * unitCost(item['name'].toString(), type);
    }
    return value;
  }

  double get receivables => data['debts']!.where((d) => d['direction'] == 'in').fold<double>(0, (a, d) => a + n(d['remaining']));
  double get payables => data['debts']!.where((d) => d['direction'] == 'out').fold<double>(0, (a, d) => a + n(d['remaining']));
  double get operatingCapital => cashBalance + currentStockValue + receivables - payables;

  double invoicePaidSum(String key, DateTime start, DateTime end) {
    double result = 0;
    for (final invoice in invoiceGroups(key)) {
      final rows = (invoice['rows'] as List).cast<Map<String,dynamic>>();
      if (rows.isEmpty || !rows.any((r) { final d=rowDate(r); if(d==null)return false; final day=dateOnly(d); return !day.isBefore(dateOnly(start)) && !day.isAfter(dateOnly(end)); })) continue;
      final first=rows.first;
      result += first.containsKey('paidAmount') ? n(first['paidAmount']) : (first['payment']=='آجل' ? 0 : rows.fold<double>(0,(a,r)=>a+n(r['total'])));
    }
    return result;
  }

  double invoiceBalanceSum(String key, DateTime start, DateTime end) {
    double result=0;
    for(final invoice in invoiceGroups(key)) {
      final rows=(invoice['rows'] as List).cast<Map<String,dynamic>>();
      if(rows.isEmpty || !rows.any((r){final d=rowDate(r);if(d==null)return false;final day=dateOnly(d);return !day.isBefore(dateOnly(start))&&!day.isAfter(dateOnly(end));}))continue;
      final first=rows.first;
      result += first.containsKey('balance') ? n(first['balance']) : (first['payment']=='آجل' ? rows.fold<double>(0,(a,r)=>a+n(r['total'])) : 0);
    }
    return result;
  }

  List<Map<String, dynamic>> _cashLedgerEvents() {
    final events = <Map<String, dynamic>>[];
    void add(Map<String, dynamic> row, String type, String note, String party,
        double incoming, double outgoing, {String? invoiceKey, Map<String, dynamic>? invoice}) {
      final date = rowDate(row);
      if (date == null || (incoming <= 0 && outgoing <= 0)) return;
      events.add({
        'date': date, 'type': type, 'note': note, 'party': party,
        'incoming': incoming, 'outgoing': outgoing,
        'invoiceKey': invoiceKey, 'invoice': invoice,
      });
    }
    for (final key in ['sales', 'purchases']) {
      for (final invoice in invoiceGroups(key)) {
        final rows = (invoice['rows'] as List).cast<Map<String, dynamic>>();
        if (rows.isEmpty) continue;
        final first = rows.first;
        final paid = first.containsKey('paidAmount')
            ? n(first['paidAmount'])
            : (first['payment'] == 'آجل' ? 0.0 : rows.fold<double>(0, (a, r) => a + n(r['total'])));
        final number = invoice['invoiceNumber']?.toString();
        final label = '${key == 'sales' ? 'فاتورة بيع' : 'فاتورة شراء'}${number == null || number.isEmpty ? '' : ' رقم $number'}';
        add(first, key == 'sales' ? 'قبض مبيعات' : 'دفع مشتريات', label,
            (invoice['party'] ?? first['customer'] ?? first['supplier'] ?? '—').toString(),
            key == 'sales' ? paid : 0, key == 'purchases' ? paid : 0,
            invoiceKey: key, invoice: invoice);
      }
    }
    for (final row in data['expenses']!) {
      if (row['payment'] == 'آجل' || row['payment'] == 'داخلي') continue;
      add(row, 'مصروف', (row['name'] ?? row['note'] ?? 'مصروف').toString(),
          (row['supplier'] ?? row['party'] ?? '—').toString(), 0, n(row['amount']));
    }
    for (final row in data['debtPayments']!) {
      if (row['direction'] == 'in') {
        add(row, 'قبض دين', 'تسديد دين', (row['party'] ?? '').toString(), n(row['amount']), 0);
      } else {
        add(row, 'تسديد دين', 'دفعة لمورد', (row['party'] ?? '').toString(), 0, n(row['amount']));
      }
    }
    for (final row in data['cashMovements']!) {
      if (row['type'] == 'إيداع') {
        add(row, 'إيداع', (row['note'] ?? 'إيداع').toString(), '—', n(row['amount']), 0);
      } else {
        add(row, 'سحب شخصي', (row['note'] ?? 'سحب شخصي').toString(), 'صاحب المحل', 0, n(row['amount']));
      }
    }
    events.sort((a, b) => (a['date'] as DateTime).compareTo(b['date'] as DateTime));
    return events;
  }

  List<Map<String, dynamic>> _cashLedgerRows(DateTime start, DateTime end) {
    final events = _cashLedgerEvents();
    final netAfterStart = events.where((e) => !dateOnly(e['date'] as DateTime).isBefore(dateOnly(start)))
        .fold<double>(0, (sum, e) => sum + n(e['incoming']) - n(e['outgoing']));
    final opening = cashBalance - netAfterStart;
    var running = opening;
    final result = <Map<String, dynamic>>[];
    for (final event in events) {
      final day = dateOnly(event['date'] as DateTime);
      if (day.isBefore(dateOnly(start)) || day.isAfter(dateOnly(end))) continue;
      running += n(event['incoming']) - n(event['outgoing']);
      result.add({...event, 'balance': running,
        'dateText': (event['date'] as DateTime).toIso8601String().substring(0, 10)});
    }
    return result;
  }

  List<String> reportLines(String id, DateTime start, DateTime end) {
    final lines = <String>[];
    double sumPaid(List<Map<String, dynamic>> rows) => rows.fold<double>(0, (a, r) => a + (r.containsKey('paidAmount') ? n(r['paidAmount']) : (r['payment'] == 'آجل' ? 0 : n(r['total']))));
    bool inRange(Map<String, dynamic> row) {
      final d = rowDate(row); if (d == null) return false;
      final day = dateOnly(d); return !day.isBefore(dateOnly(start)) && !day.isAfter(dateOnly(end));
    }
    if (id == 'sales') {
      final rows = data['sales']!.where(inRange).toList();
      lines.add('عدد فواتير البيع: ${invoiceGroups('sales').where((g) => (g['rows'] as List).any((r) => inRange(r))).length}');
      lines.add('إجمالي المبيعات: ${money(rows.fold<double>(0, (a, r) => a + n(r['total'])))}');
      lines.add('المقبوض فعلياً: ${money(invoicePaidSum('sales', start, end))}');
      lines.add('المتبقي من فواتير الفترة: ${money(invoiceBalanceSum('sales', start, end))}');
    } else if (id == 'purchases' || id == 'purchaseItems') {
      final rows = data['purchases']!.where(inRange).toList();
      lines.add('عدد بنود المشتريات: ${rows.length}');
      lines.add('إجمالي المشتريات: ${money(rows.fold<double>(0, (a, r) => a + n(r['total'])))}');
      lines.add('المدفوع للموردين: ${money(invoicePaidSum('purchases', start, end))}');
      lines.add('المتبقي للموردين من فواتير الفترة: ${money(invoiceBalanceSum('purchases', start, end))}');
      for (final row in rows) { lines.add('${rowDate(row)?.toIso8601String().substring(0, 10) ?? 'غير محدد'} — ${row['name'] ?? 'صنف'} — ${row['type'] ?? ''} — ${n(row['quantity']).toStringAsFixed(2)} ${row['unit'] ?? ''} — ${money(n(row['total']))} — ${row['payment'] ?? ''}'); }
    } else if (id == 'expensesOnly') {
      final expenses = data['expenses']!.where(inRange).toList();
      lines.add('عدد عمليات المصاريف: ${expenses.length}');
      lines.add('إجمالي المصاريف: ${money(expenses.fold<double>(0, (sum, row) => sum + n(row['amount'])))}');
      for (final row in expenses) {
        lines.add('${rowDate(row)?.toIso8601String().substring(0, 10) ?? 'غير محدد'} — ${row['name'] ?? 'مصروف'} — ${money(n(row['amount']))} — ${row['note'] ?? ''}');
      }
    } else if (id == 'capital') {
      lines.add('الصندوق: ${money(cashBalance)}');
      lines.add('قيمة المخزون: ${money(currentStockValue)}');
      lines.add('ديون الزبائن: ${money(receivables)}');
      lines.add('ديون الموردين والالتزامات: ${money(payables)}');
      lines.add('رأس المال التشغيلي الصافي: ${money(operatingCapital)}');
      lines.add('لا تشمل المعادلة الأفران أو المعدات أو الأصول الثابتة.');
    } else if (id == 'cash') {
      final events = _cashLedgerEvents();
      final netAfterStart = events.where((event) => !dateOnly(event['date'] as DateTime).isBefore(dateOnly(start)))
          .fold<double>(0, (sum, event) => sum + n(event['incoming']) - n(event['outgoing']));
      final opening = cashBalance - netAfterStart;
      final periodEvents = events.where((event) {
        final day = dateOnly(event['date'] as DateTime);
        return !day.isBefore(dateOnly(start)) && !day.isAfter(dateOnly(end));
      }).toList();
      final incoming = periodEvents.fold<double>(0, (sum, event) => sum + n(event['incoming']));
      final outgoing = periodEvents.fold<double>(0, (sum, event) => sum + n(event['outgoing']));
      lines.add('رصيد بداية الفترة: ${money(opening)}');
      lines.add('إجمالي المقبوضات النقدية الفعلية: ${money(incoming)}');
      lines.add('إجمالي المدفوعات النقدية الفعلية: ${money(outgoing)}');
      lines.add('رصيد نهاية الفترة: ${money(opening + incoming - outgoing)}');
      lines.add('تفاصيل حركة الصندوق حسب الفواتير والعمليات:');
      var running = opening;
      if (periodEvents.isEmpty) lines.add('لا توجد حركات نقدية خلال الفترة.');
      for (final event in periodEvents) {
        running += n(event['incoming']) - n(event['outgoing']);
        final date = (event['date'] as DateTime).toIso8601String().substring(0, 10);
        lines.add('$date — ${event['type']} — ${event['note']} — ${event['party']} — مقبوض: ${money(n(event['incoming']))} — مدفوع: ${money(n(event['outgoing']))} — الرصيد: ${money(running)}');
      }
      lines.add('تنبيه: لا تُحتسب قيمة الفواتير الآجلة أو الجزء غير المقبوض/المدفوع ضمن حركة النقدية الفعلية.');
    } else if (id == 'withdrawals') {
      final rows = data['cashMovements']!
          .where((r) => r['type'] == 'سحب شخصي' && inRange(r))
          .toList()
        ..sort((a, b) => (rowDate(b) ?? DateTime(2000)).compareTo(rowDate(a) ?? DateTime(2000)));
      final total = rows.fold<double>(0, (sum, row) => sum + n(row['amount']));
      lines.add('عدد عمليات السحب الشخصي: ${rows.length}');
      lines.add('إجمالي السحب الشخصي خلال الفترة: ${money(total)}');
      lines.add('تفاصيل السحوبات:');
      if (rows.isEmpty) {
        lines.add('لا توجد سحوبات شخصية خلال الفترة المحددة.');
      } else {
        for (final row in rows) {
          final date = rowDate(row);
          final dateText = date == null ? 'تاريخ غير محدد' : date.toIso8601String().substring(0, 10);
          final note = (row['note'] ?? '').toString().trim();
          lines.add('$dateText — ${money(n(row['amount']))}${note.isEmpty ? '' : ' — $note'}');
        }
      }
    } else if (id == 'debts') {
      lines.add('إجمالي ديون الزبائن: ${money(receivables)}'); lines.add('إجمالي ديون الموردين: ${money(payables)}');
      for (final d in data['debts']!.where((r)=>n(r['remaining'])>0)) { lines.add('${d['party']} — ${d['direction']=='in'?'لنا':'علينا'}: ${money(n(d['remaining']))}'); }
    } else if (id == 'inventory') {
      var emptyCount = 0;
      for (final item in stockItems) {
        final name = item['name'].toString();
        final type = normalizeType(item['type']);
        final qty = stock(name, type);
        final status = qty <= 0.000001 ? 'نافد' : 'متوفر';
        if (status == 'نافد') emptyCount++;
        lines.add('$name ($type): ${qty.toStringAsFixed(2)} ${item['unit'] ?? ''} — القيمة: ${money(qty*unitCost(name, type))} — الحالة: $status');
      }
      lines.add('عدد الأصناف والمواد: ${stockItems.length}');
      lines.add('الأصناف النافدة: $emptyCount');
      lines.add('إجمالي قيمة المخزون: ${money(currentStockValue)}');
    } else if (id == 'production') {
      final rows = data['productions']!.where(inRange).toList()
        ..sort((a, b) => (rowDate(b) ?? DateTime(2000)).compareTo(rowDate(a) ?? DateTime(2000)));
      final quantityTotal = rows.fold<double>(0, (sum, row) => sum + n(row['quantity']));
      final costTotal = rows.fold<double>(0, (sum, row) => sum + n(row['totalCost']));
      lines.add('إجمالي كميات الإنتاج: ${quantityTotal.toStringAsFixed(2)}');
      lines.add('عدد عمليات التصنيع: ${rows.length}');
      lines.add('إجمالي تكلفة الإنتاج: ${money(costTotal)}');
      lines.add('تفاصيل عمليات التصنيع:');
      for (final row in rows) {
        final date = rowDate(row)?.toIso8601String().substring(0, 10) ?? 'غير محدد';
        lines.add('$date — ${row['name'] ?? row['product'] ?? 'إنتاج'} — الكمية: ${n(row['quantity']).toStringAsFixed(2)} ${row['unit'] ?? ''} — تكلفة الإنتاج: ${money(n(row['totalCost']))} — تكلفة الوحدة: ${money(n(row['unitCost']))}');
        final consumed = row['consumed'];
        if (consumed is List) {
          for (final material in consumed.whereType<Map>()) {
            lines.add('  مادة: ${material['name'] ?? ''} — كمية: ${n(material['quantity']).toStringAsFixed(3)} ${material['unit'] ?? ''} — تكلفة الوحدة: ${money(n(material['unitCost']))} — إجمالي التكلفة: ${money(n(material['totalCost']))}');
          }
        }
      }
    } else if (id == 'profit') {
      final salesRows = data['sales']!.where(inRange).toList();
      final revenue = salesRows.fold<double>(0, (sum, row) => sum + n(row['total']));
      double goodsCost = 0;
      lines.add('إجمالي المبيعات: ${money(revenue)}');
      lines.add('تكلفة المواد المباعة وفق آخر تكلفة شراء/تصنيع مسجلة (دون التغليف):');
      for (final row in salesRows) {
        final cost = n(row['quantity']) * unitCost(row['name'].toString(), normalizeType(row['type']));
        goodsCost += cost;
        lines.add('${row['name'] ?? 'صنف'} — كمية ${n(row['quantity']).toStringAsFixed(2)} — تكلفة الوحدة الحالية ${money(unitCost(row['name'].toString(), normalizeType(row['type'])))} — تكلفة البضاعة ${money(cost)}');
      }
      final expensesTotal = periodSum('expenses', 'amount', start, end);
      lines.add('إجمالي تكلفة المواد المباعة: ${money(goodsCost)}');
      lines.add('تفصيل المصاريف حسب النوع:');
      for (final entry in _groupedExpenses(start, end)) {
        lines.add('${entry.key}: ${money(entry.value.fold<double>(0, (sum, row) => sum + n(row['amount'])))}');
      }
      lines.add('إجمالي المصاريف: ${money(expensesTotal)}');
      lines.add('الربح التقديري بعد خصم تكلفة المواد ومصاريف التشغيل: ${money(revenue - goodsCost - expensesTotal)}');
      lines.add('تنبيه: هذا تقدير يعتمد على آخر تكلفة شراء/تصنيع مسجلة حالياً، وليس ربحاً محاسبياً نهائياً أو تكلفة تاريخية وقت البيع.');
    } else if (id == 'best') {
      final totals=<String,double>{}; final revenues=<String,double>{};
      for(final r in data['sales']!.where(inRange)){final name=r['name'].toString(); totals[name]=(totals[name]??0)+n(r['quantity']); revenues[name]=(revenues[name]??0)+n(r['total']);}
      final names=totals.keys.toList()..sort((a,b)=>(totals[b]??0).compareTo(totals[a]??0));
      for(final name in names) lines.add('$name: ${(totals[name]??0).toStringAsFixed(2)} — ${money(revenues[name]??0)}');
      if(names.isEmpty) lines.add('لا توجد مبيعات خلال الفترة.');
    }
    return lines;
  }

  Future<void> exportReportExcel(String title, List<String> lines) async {
    try {
      String cell(String value) => '<Cell><Data ss:Type="String">${const HtmlEscape().convert(value)}</Data></Cell>';
      // Preserve report detail while distributing compound movement rows into
      // separate spreadsheet columns instead of placing every line in column A.
      final parsedRows = <List<String>>[];
      for (final line in lines) {
        final parts = line.contains(' — ')
            ? line.split(' — ')
            : (line.contains(':') ? [line.substring(0, line.indexOf(':')).trim(), line.substring(line.indexOf(':') + 1).trim()] : [line]);
        parsedRows.add(parts);
      }
      final columnCount = parsedRows.fold<int>(1, (m, row) => row.length > m ? row.length : m);
      final header = List<String>.generate(columnCount, (i) => i == 0 ? 'البيان' : 'التفصيل ${i + 1}');
      final allRows = <List<String>>[[title], ['تاريخ التصدير', DateTime.now().toIso8601String()], header, ...parsedRows];
      final rows = allRows.map((row) => '<Row>${List<String>.generate(columnCount, (i) => cell(i < row.length ? row[i] : '')).join()}</Row>').join();
      final xml = '<?xml version="1.0" encoding="UTF-8"?><?mso-application progid="Excel.Sheet"?><Workbook xmlns="urn:schemas-microsoft-com:office:spreadsheet" xmlns:ss="urn:schemas-microsoft-com:office:spreadsheet"><Worksheet ss:Name="Report"><Table>$rows</Table></Worksheet></Workbook>';
      final directory = await FilePicker.platform.getDirectoryPath(dialogTitle: 'اختر مجلد حفظ تقرير Excel');
      if (directory == null || directory.trim().isEmpty) return;
      final safeName = title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      var file = File('$directory/$safeName.xls');
      var suffix = 1;
      while (await file.exists()) { file = File('$directory/${safeName}_$suffix.xls'); suffix++; }
      await file.writeAsString(xml, encoding: utf8, flush: true);
      msg('تم تصدير التقرير إلى ملف Excel: ${file.uri.pathSegments.last}');
    } catch (e) { msg('تعذر تصدير ملف Excel: $e'); }
  }

  Future<void> _showCashMovementDetails(Map<String, dynamic> movement) async {
    final date = (movement['date'] ?? 'غير محدد').toString();
    final type = (movement['type'] ?? 'حركة نقدية').toString();
    final note = (movement['note'] ?? '—').toString();
    final party = (movement['party'] ?? '—').toString();
    final incoming = n(movement['incoming']);
    final outgoing = n(movement['outgoing']);
    final balance = n(movement['balance']);
    final lines = <String>[
      'التاريخ: $date',
      'نوع الحركة: $type',
      'الجهة: $party',
      'البيان: $note',
      'المقبوض: ${money(incoming)}',
      'المدفوع: ${money(outgoing)}',
      'الرصيد بعد الحركة: ${money(balance)}',
    ];
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Scaffold(
      appBar: AppBar(title: const Text('تفاصيل حركة الصندوق'), actions: [
        IconButton(tooltip: 'طباعة / PDF', icon: const Icon(Icons.picture_as_pdf_outlined), onPressed: () => printPdfReport('تفاصيل حركة الصندوق', lines, dateOnly(DateTime.tryParse(date) ?? DateTime.now()), dateOnly(DateTime.tryParse(date) ?? DateTime.now()))),
      ]),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        Card(child: ListTile(leading: const Icon(Icons.event), title: const Text('التاريخ'), subtitle: Text(date))),
        Card(child: ListTile(leading: const Icon(Icons.swap_horiz), title: const Text('نوع الحركة'), subtitle: Text(type))),
        Card(child: ListTile(leading: const Icon(Icons.person_outline), title: const Text('الجهة'), subtitle: Text(party))),
        Card(child: ListTile(leading: const Icon(Icons.description_outlined), title: const Text('البيان'), subtitle: Text(note))),
        Card(child: ListTile(title: const Text('المقبوض'), trailing: Text(money(incoming), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green)))),
        Card(child: ListTile(title: const Text('المدفوع'), trailing: Text(money(outgoing), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.redAccent)))),
        Card(child: ListTile(title: const Text('الرصيد بعد الحركة'), trailing: Text(money(balance), style: const TextStyle(fontWeight: FontWeight.bold)))),
      ]),
    )));
  }

  Future<void> _showProductionDetails(Map<String, dynamic> row) async {
    final consumed = row['consumed'] is List ? (row['consumed'] as List).whereType<Map>().toList() : <Map>[];
    final title = 'تفاصيل تصنيع ${row['name'] ?? row['product'] ?? ''}';
    final lines = <String>['التاريخ: ${rowDate(row)?.toIso8601String().substring(0, 16) ?? 'غير محدد'}', 'رقم سند التصنيع: ${row['productionId'] ?? row['invoiceId'] ?? '—'}', 'المنتج: ${row['name'] ?? row['product'] ?? ''}', 'كمية الإنتاج: ${n(row['quantity']).toStringAsFixed(3)} ${row['unit'] ?? ''}', 'إجمالي تكلفة الإنتاج: ${money(n(row['totalCost']))}', 'تكلفة وحدة المنتج: ${money(n(row['unitCost']))}', ...consumed.map((m) => '${m['name'] ?? 'مادة'} — ${n(m['quantity']).toStringAsFixed(3)} ${m['unit'] ?? ''} — تكلفة الوحدة ${money(n(m['unitCost']))} — الإجمالي ${money(n(m['totalCost']))}')];
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Scaffold(
      appBar: AppBar(title: Text(title), actions: [IconButton(tooltip: 'طباعة / PDF', icon: const Icon(Icons.picture_as_pdf_outlined), onPressed: () => printPdfReport(title, lines, rowDate(row) ?? dateOnly(DateTime.now()), rowDate(row) ?? dateOnly(DateTime.now())))]),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        Card(child: ListTile(title: Text((row['name'] ?? row['product'] ?? '').toString()), subtitle: Text('رقم السند: ${row['productionId'] ?? row['invoiceId'] ?? '—'}'), trailing: Text('${n(row['quantity']).toStringAsFixed(2)} ${row['unit'] ?? ''}'))),
        Card(child: ListTile(title: const Text('إجمالي تكلفة التصنيع'), trailing: Text(money(n(row['totalCost']))))),
        Card(child: ListTile(title: const Text('تكلفة وحدة المنتج'), trailing: Text(money(n(row['unitCost']))))),
        heading('المواد المستهلكة', 'الكميات والتكاليف المسجلة لكل مادة'),
        if (consumed.isEmpty) const Text('لا توجد تفاصيل مواد محفوظة لهذه العملية.'),
        ...consumed.map((m) => Card(
          child: ListTile(
            title: Text((m['name'] ?? 'مادة').toString()),
            subtitle: Text('الكمية: ${n(m['quantity']).toStringAsFixed(3)} ${m['unit'] ?? ''} • تكلفة الوحدة: ${money(n(m['unitCost']))}'),
            trailing: Text(money(n(m['totalCost']))),
          ),
        )),
      ]),
    )));
  }

  Future<void> printPdfReport(String title, List<String> lines, DateTime start, DateTime end) async {
    final fontData = await rootBundle.load('assets/fonts/NotoSansArabic-Regular.ttf');
    final arabicFont = pw.Font.ttf(fontData);
    final doc = pw.Document();
    final rows = <List<String>>[];
    for (final line in lines) {
      final separator = line.indexOf(':');
      if (separator > 0 && separator < line.length - 1) {
        rows.add([line.substring(0, separator).trim(), line.substring(separator + 1).trim()]);
      } else {
        rows.add([line.trim(), '']);
      }
    }

    final headerConfig = Map<String, dynamic>.from(
      settings['reportPrintHeader'] is Map
          ? settings['reportPrintHeader'] as Map
          : <String, dynamic>{},
    );
    final footerConfig = Map<String, dynamic>.from(
      settings['reportPrintFooter'] is Map
          ? settings['reportPrintFooter'] as Map
          : <String, dynamic>{},
    );
    final headerTemplate = (headerConfig['content'] ??
        '{اسم المحل}\nالهاتف: {الهاتف}\nالعنوان: {العنوان}').toString();
    final footerTemplate = (footerConfig['content'] ??
        'صفحة {صفحة} من {عدد الصفحات}').toString();
    final headerFontSize = (headerConfig['fontSize'] as num?)?.toDouble() ?? 9.0;
    final footerFontSize = (footerConfig['fontSize'] as num?)?.toDouble() ?? 8.0;
    final headerLineSpacing = (headerConfig['lineSpacing'] as num?)?.toDouble() ?? 3.0;
    final footerLineSpacing = (footerConfig['lineSpacing'] as num?)?.toDouble() ?? 2.0;
    final headerLineCount = headerTemplate.split('\n').length;
    final footerLineCount = footerTemplate.split('\n').length;
    final headerMargin = (headerLineCount * headerFontSize +
            (headerLineCount - 1) * headerLineSpacing + 24)
        .clamp(72.0, 190.0).toDouble();
    final footerMargin = (footerLineCount * footerFontSize +
            (footerLineCount - 1) * footerLineSpacing + 24)
        .clamp(62.0, 150.0).toDouble();

    String replacePrintTokens(String template, {int? pageNumber, int? pagesCount}) {
      final printedAt = DateTime.now().toIso8601String().substring(0, 16).replaceFirst('T', ' ');
      return template
          .replaceAll('{اسم المحل}', (settings['storeName'] ?? 'حلويات عمار').toString())
          .replaceAll('{الهاتف}', (settings['storePhone'] ?? '').toString())
          .replaceAll('{العنوان}', (settings['storeAddress'] ?? '').toString())
          .replaceAll('{عنوان التقرير}', title)
          .replaceAll('{الفترة}', '${start.toIso8601String().substring(0, 10)} إلى ${end.toIso8601String().substring(0, 10)}')
          .replaceAll('{تاريخ الطباعة}', printedAt)
          .replaceAll('{صفحة}', pageNumber?.toString() ?? '')
          .replaceAll('{عدد الصفحات}', pagesCount?.toString() ?? '');
    }

    PdfColor pdfColor(String value) {
      try {
        final hex = value.replaceAll('#', '').trim();
        final parsed = int.parse(hex, radix: 16);
        return PdfColor(
          ((parsed >> 16) & 255) / 255,
          ((parsed >> 8) & 255) / 255,
          (parsed & 255) / 255,
        );
      } catch (_) {
        return PdfColors.grey700;
      }
    }

    pw.Widget printDecoration(
      String template,
      Map<String, dynamic> config, {
      int? pageNumber,
      int? pagesCount,
    }) {
      final fontSize = (config['fontSize'] as num?)?.toDouble() ?? 9.0;
      final lineSpacing = (config['lineSpacing'] as num?)?.toDouble() ?? 2.0;
      final alignment = (config['alignment'] ?? 'وسط').toString();
      final color = pdfColor((config['color'] ?? '#666666').toString());
      final boxAlignment = alignment == 'يمين'
          ? pw.Alignment.centerRight
          : alignment == 'يسار'
              ? pw.Alignment.centerLeft
              : pw.Alignment.center;
      final textAlign = alignment == 'يمين'
          ? pw.TextAlign.right
          : alignment == 'يسار'
              ? pw.TextAlign.left
              : pw.TextAlign.center;
      final text = replacePrintTokens(
        template,
        pageNumber: pageNumber,
        pagesCount: pagesCount,
      );
      final parts = text.split('\n');
      final children = <pw.Widget>[];
      for (var i = 0; i < parts.length; i++) {
        if (i > 0) children.add(pw.SizedBox(height: lineSpacing));
        children.add(pw.Align(
          alignment: boxAlignment,
          child: pw.Text(
            parts[i],
            textDirection: pw.TextDirection.rtl,
            textAlign: textAlign,
            style: pw.TextStyle(font: arabicFont, fontSize: fontSize, color: color),
          ),
        ));
      }
      return pw.Container(
        alignment: boxAlignment,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          mainAxisSize: pw.MainAxisSize.min,
          children: children,
        ),
      );
    }

    pw.Widget pdfCell(String value, {bool header = false}) => pw.Container(
      alignment: pw.Alignment.centerRight,
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      child: pw.Text(value, textDirection: pw.TextDirection.rtl, style: pw.TextStyle(
        font: arabicFont,
        fontSize: header ? 10 : 9,
        fontWeight: header ? pw.FontWeight.bold : pw.FontWeight.normal,
      )),
    );

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: pw.EdgeInsets.fromLTRB(28, headerMargin, 28, footerMargin),
      theme: pw.ThemeData.withFont(base: arabicFont, bold: arabicFont),
      header: (context) => printDecoration(headerTemplate, headerConfig),
      footer: (context) => printDecoration(
        footerTemplate,
        footerConfig,
        pageNumber: context.pageNumber,
        pagesCount: context.pagesCount,
      ),
      build: (context) => [
        pw.Directionality(textDirection: pw.TextDirection.rtl, child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Center(child: pw.Text(title, style: pw.TextStyle(font: arabicFont, fontSize: 15, fontWeight: pw.FontWeight.bold))),
            pw.SizedBox(height: 4),
            pw.Center(child: pw.Text('الفترة: ${start.toIso8601String().substring(0,10)} إلى ${end.toIso8601String().substring(0,10)}', style: pw.TextStyle(font: arabicFont, fontSize: 9))),
            pw.Center(child: pw.Text('تاريخ الطباعة: ${DateTime.now().toIso8601String().substring(0,16).replaceFirst('T', ' ')}', style: pw.TextStyle(font: arabicFont, fontSize: 8, color: PdfColors.grey700))),
            pw.SizedBox(height: 14),
          ],
        )),
        pw.Directionality(textDirection: pw.TextDirection.rtl, child: pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400, width: .6),
          columnWidths: {0: const pw.FlexColumnWidth(2), 1: const pw.FlexColumnWidth(1.25)},
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: PdfColor(.94, .92, .87)),
              children: [pdfCell('القيمة / التفاصيل', header: true), pdfCell('البيان', header: true)],
            ),
            ...rows.map((row) => pw.TableRow(children: [pdfCell(row[1]), pdfCell(row[0])])),
          ],
        )),
      ],
    ));
    await Printing.layoutPdf(onLayout: (_) async => doc.save());
  }

  Future<void> showWithdrawalsReport(String title) async {
    final now = dateOnly(DateTime.now());
    final weekStart = weekStartFor(now);
    final monthStart = DateTime(now.year, now.month, 1);
    DateTime? customStart;
    DateTime? customEnd;
    String dateText(DateTime? date) => date == null
        ? 'غير محدد' : date.toIso8601String().substring(0, 10);
    List<Map<String, dynamic>> rowsFor(DateTime? start, DateTime? end) =>
      data['cashMovements']!.where((row) {
        final d = rowDate(row);
        if (row['type'] != 'سحب شخصي' || d == null) return false;
        final day = dateOnly(d);
        if (start != null && day.isBefore(start)) return false;
        if (end != null && day.isAfter(end)) return false;
        return true;
      }).toList()..sort((a, b) =>
        (rowDate(b) ?? DateTime(2000)).compareTo(rowDate(a) ?? DateTime(2000)));
    double totalOf(List<Map<String, dynamic>> rows) =>
      rows.fold<double>(0, (sum, row) => sum + n(row['amount']));
    final todayRows = rowsFor(now, now);
    final weekRows = rowsFor(weekStart, now);
    final monthRows = rowsFor(monthStart, now);

    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (pageContext) => StatefulBuilder(
        builder: (pageContext, refresh) {
          final rows = rowsFor(customStart, customEnd);
          final lines = <String>[
            'ملخص السحوبات الشخصية',
            'اليوم: ${money(totalOf(todayRows))} — ${todayRows.length} عملية',
            'الأسبوع (${dateText(weekStart)} إلى ${dateText(now)}): ${money(totalOf(weekRows))} — ${weekRows.length} عملية',
            'الشهر: ${money(totalOf(monthRows))} — ${monthRows.length} عملية',
            'تفاصيل السحوبات:',
            if (rows.isEmpty) 'لا توجد سحوبات ضمن النطاق المحدد.',
            ...rows.map((row) {
              final note = (row['note'] ?? '').toString().trim();
              return '${dateText(rowDate(row))} — ${money(n(row['amount']))}${note.isEmpty ? '' : ' — $note'}';
            }),
          ];
          return Scaffold(
            appBar: AppBar(title: Text(title), actions: [
              IconButton(
                tooltip: 'طباعة / PDF',
                icon: const Icon(Icons.picture_as_pdf_outlined),
                onPressed: () => printPdfReport(title, lines,
                  customStart ?? (rows.isEmpty ? now : dateOnly(rowDate(rows.last) ?? now)),
                  customEnd ?? now),
              ),
            ]),
            body: ListView(padding: const EdgeInsets.all(14), children: [
              heading('ملخص السحوبات الشخصية', 'عرض كامل الشاشة مع تفاصيل العمليات'),
              Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('ملخص الفترات', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  SingleChildScrollView(scrollDirection: Axis.horizontal, child: ResponsiveDataTable(
                    columns: const [
                      DataColumn(label: Text('الفترة')),
                      DataColumn(label: Text('إجمالي السحب')),
                      DataColumn(label: Text('عدد العمليات')),
                    ],
                    rows: [
                      DataRow(cells: [const DataCell(Text('اليوم')), DataCell(Text(money(totalOf(todayRows)))), DataCell(Text('${todayRows.length}'))]),
                      DataRow(cells: [const DataCell(Text('الأسبوع')), DataCell(Text(money(totalOf(weekRows)))), DataCell(Text('${weekRows.length}'))]),
                      DataRow(cells: [const DataCell(Text('الشهر')), DataCell(Text(money(totalOf(monthRows)))), DataCell(Text('${monthRows.length}'))]),
                    ],
                  )),
                ],
              ))),
              const SizedBox(height: 12),
              heading('تفاصيل السحوبات', 'حدد فترة زمنية لعرض العمليات'),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    final a = await showDatePicker(context: pageContext,
                      initialDate: customStart ?? now, firstDate: DateTime(2000),
                      lastDate: DateTime(2100), helpText: 'تاريخ البداية');
                    if (a == null || !pageContext.mounted) return;
                    final b = await showDatePicker(context: pageContext,
                      initialDate: customEnd ?? (now.isBefore(a) ? a : now),
                      firstDate: a, lastDate: DateTime(2100), helpText: 'تاريخ النهاية');
                    if (b == null) return;
                    refresh(() { customStart = dateOnly(a); customEnd = dateOnly(b); });
                  },
                  icon: const Icon(Icons.date_range), label: const Text('فترة مخصصة')),
                if (customStart != null)
                  TextButton(onPressed: () => refresh(() {
                    customStart = null; customEnd = null;
                  }), child: const Text('عرض كل السحوبات')),
              ]),
              if (customStart != null)
                Text('الفترة: ${dateText(customStart)} إلى ${dateText(customEnd)}'),
              const SizedBox(height: 8),
              if (rows.isEmpty)
                const Card(child: Padding(padding: EdgeInsets.all(18),
                  child: Text('لا توجد عمليات ضمن الفترة المحددة.')))
              else Card(child: SingleChildScrollView(scrollDirection: Axis.horizontal,
                child: ResponsiveDataTable(
                  columns: const [
                    DataColumn(label: Text('التاريخ')),
                    DataColumn(label: Text('المبلغ')),
                    DataColumn(label: Text('البيان')),
                  ],
                  rows: rows.map((row) => DataRow(cells: [
                    DataCell(Text(dateText(rowDate(row)))),
                    DataCell(Text(money(n(row['amount'])))),
                    DataCell(Text((row['note'] ?? '').toString())),
                  ])).toList(),
                ))),
            ]),
          );
        },
      ),
    ));
  }

  Future<void> showCapitalComparisonReport(String title) async {
    await saveData();
    String periodType = 'أسبوعية';
    DateTime referenceDate = dateOnly(DateTime.now());
    final chosen = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              searchableDropdownField(
                value: periodType,
                options: const ['أسبوعية', 'شهرية'],
                labels: const {'أسبوعية': 'مقارنة أسبوعية', 'شهرية': 'مقارنة شهرية'},
                decoration: const InputDecoration(labelText: 'نوع المقارنة', border: OutlineInputBorder()),
                onChanged: (value) { if (value != null) refresh(() => periodType = value); },
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('اختر تاريخاً من الفترة المطلوبة'),
                subtitle: Text(referenceDate.toIso8601String().substring(0, 10)),
                trailing: const Icon(Icons.calendar_month),
                onTap: () async {
                  final value = await showDatePicker(context: ctx, initialDate: referenceDate, firstDate: DateTime(2000), lastDate: DateTime(2100));
                  if (value != null) refresh(() => referenceDate = dateOnly(value));
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, {'type': periodType, 'date': referenceDate}), child: const Text('عرض المقارنة')),
          ],
        ),
      ),
    );
    if (chosen == null) return;
    final type = chosen['type'] as String;
    final anchor = chosen['date'] as DateTime;
    final start = type == 'أسبوعية'
        ? weekStartFor(anchor)
        : DateTime(anchor.year, anchor.month, 1);
    final end = type == 'أسبوعية'
        ? start.add(const Duration(days: 6))
        : DateTime(anchor.year, anchor.month + 1, 0);
    final snapshots = data['capitalSnapshots']!
        .where((row) => rowDate(row) != null)
        .toList()
      ..sort((a, b) => rowDate(a)!.compareTo(rowDate(b)!));
    Map<String, dynamic>? opening;
    for (final snapshot in snapshots) {
      final day = dateOnly(rowDate(snapshot)!);
      if (day.isBefore(start)) opening = snapshot;
    }
    final withdrawals = data['cashMovements']!.where((row) {
      final d = rowDate(row);
      if (row['type'] != 'سحب شخصي' || d == null) return false;
      final day = dateOnly(d);
      return !day.isBefore(start) && !day.isAfter(end);
    }).toList();
    final withdrawalTotal = withdrawals.fold<double>(0, (sum, row) => sum + n(row['amount']));
    final periodExpenses = data['expenses']!.where((row) {
      final d = rowDate(row);
      if (d == null) return false;
      final day = dateOnly(d);
      return !day.isBefore(start) && !day.isAfter(end);
    }).toList();
    final damagedExpenses = periodExpenses.where((row) =>
      row['isStockIssue'] == true &&
      '${row['name'] ?? ''} ${row['note'] ?? ''}'.contains('تالف'))
      .fold<double>(0, (sum, row) => sum + n(row['amount']));
    final operatingExpenses = periodExpenses.where((row) =>
      row['isStockIssue'] != true)
      .fold<double>(0, (sum, row) => sum + n(row['amount']));
    final hasOpening = opening != null;
    final openingCapital = hasOpening ? n(opening!['capital']) : 0.0;
    final currentCapital = operatingCapital;
    final currentInventory = currentStockValue;
    final currentCash = cashBalance;
    final currentReceivables = receivables;
    final currentPayables = payables;
    final capitalChange = hasOpening ? currentCapital - openingCapital : null;
    final periodLabel = type == 'أسبوعية' ? 'الأسبوع' : 'الشهر';
    final lines = <String>[
      'تقرير مقارنة رأس المال — $periodLabel',
      'الفترة: ${start.toIso8601String().substring(0, 10)} إلى ${end.toIso8601String().substring(0, 10)}',
      'رصيد المخزون: ${money(currentInventory)}',
      'قيمة الكاش (رصيد الصندوق): ${money(currentCash)}',
      'الديون لنا: ${money(currentReceivables)}',
      'الديون علينا: ${money(currentPayables)}',
      'رأس المال الحالي: ${money(currentCapital)}',
      'رأس المال السابق (بداية الفترة): ${hasOpening ? money(openingCapital) + ' — لقطة ' + dateOnly(rowDate(opening!)!).toIso8601String().substring(0, 10) : 'غير متوفر'}',
      'مقدار التغير: ${capitalChange == null ? 'غير متوفر' : money(capitalChange)}',
      'السحب الشخصي خلال الفترة: ${money(withdrawalTotal)}',
      'المصاريف التشغيلية خلال الفترة: ${money(operatingExpenses)}',
      'مصاريف التالف خلال الفترة: ${money(damagedExpenses)}',
      if (!hasOpening) 'لا يوجد رصيد محفوظ قبل بداية الفترة؛ ستتوفر المقارنة بعد توفر سجل يومي سابق.',
      'ملاحظة: السحب الشخصي بند توضيحي ولا يُخصم مرة ثانية من رأس المال.',
    ];
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('$periodLabel: ${start.toIso8601String().substring(0, 10)} إلى ${end.toIso8601String().substring(0, 10)}'),
                if (hasOpening)
                  Text('تاريخ رأس المال السابق: ${dateOnly(rowDate(opening!)!).toIso8601String().substring(0, 10)}'),
                const SizedBox(height: 12),
                Table(
                  textDirection: TextDirection.rtl,
                  border: TableBorder.all(color: Colors.black12),
                  columnWidths: const {0: FlexColumnWidth(2), 1: FlexColumnWidth(1.5)},
                  children: [
                    const TableRow(children: [Padding(padding: EdgeInsets.all(8), child: Text('البيان', style: TextStyle(fontWeight: FontWeight.bold))), Padding(padding: EdgeInsets.all(8), child: Text('المبلغ', style: TextStyle(fontWeight: FontWeight.bold)))]),
                    TableRow(children: [const Padding(padding: EdgeInsets.all(8), child: Text('رصيد المخزون')), Padding(padding: EdgeInsets.all(8), child: Text(money(currentInventory)))]),
                    TableRow(children: [const Padding(padding: EdgeInsets.all(8), child: Text('قيمة الكاش (رصيد الصندوق)')), Padding(padding: EdgeInsets.all(8), child: Text(money(currentCash)))]),
                    TableRow(children: [const Padding(padding: EdgeInsets.all(8), child: Text('الديون لنا')), Padding(padding: EdgeInsets.all(8), child: Text(money(currentReceivables)))]),
                    TableRow(children: [const Padding(padding: EdgeInsets.all(8), child: Text('الديون علينا')), Padding(padding: EdgeInsets.all(8), child: Text(money(currentPayables)))]),
                    TableRow(children: [const Padding(padding: EdgeInsets.all(8), child: Text('رأس المال الحالي', style: TextStyle(fontWeight: FontWeight.bold))), Padding(padding: EdgeInsets.all(8), child: Text(money(currentCapital), style: const TextStyle(fontWeight: FontWeight.bold)))]),
                    TableRow(children: [const Padding(padding: EdgeInsets.all(8), child: Text('رأس المال السابق (بداية الفترة)')), Padding(padding: EdgeInsets.all(8), child: Text(hasOpening ? money(openingCapital) : 'غير متوفر'))]),
                    TableRow(children: [const Padding(padding: EdgeInsets.all(8), child: Text('مقدار التغير')), Padding(padding: EdgeInsets.all(8), child: Text(capitalChange == null ? 'غير متوفر' : money(capitalChange)))]),
                    TableRow(children: [
                      const Padding(padding: EdgeInsets.all(8), child: Text('السحب الشخصي خلال الفترة')),
                      Padding(padding: EdgeInsets.all(8), child: Text(money(withdrawalTotal))),
                    ]),
                    TableRow(children: [
                      const Padding(padding: EdgeInsets.all(8), child: Text('المصاريف التشغيلية خلال الفترة')),
                      Padding(padding: EdgeInsets.all(8), child: Text(money(operatingExpenses))),
                    ]),
                    TableRow(children: [
                      const Padding(padding: EdgeInsets.all(8), child: Text('مصاريف التالف خلال الفترة')),
                      Padding(padding: EdgeInsets.all(8), child: Text(money(damagedExpenses))),
                    ]),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('السحب الشخصي بند توضيحي ولا يُخصم مرة ثانية من رأس المال.'),
                if (!hasOpening)
                  const Padding(padding: EdgeInsets.only(top: 10), child: Text('تنبيه: لا توجد لقطة رأس مال محفوظة قبل بداية الفترة؛ لا يخمّن التطبيق رصيداً تاريخياً غير مسجل.', style: TextStyle(color: Colors.deepOrange))),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
          FilledButton.icon(onPressed: () => printPdfReport(title, lines, start, end), icon: const Icon(Icons.print), label: const Text('طباعة / PDF')),
        ],
      ),
    );
  }

  Future<void> _showStockItemMovementHistory(String name, String type) async {
    final item = findItem(name, type);
    final baseUnit = item?['unit']?.toString() ?? 'وحدة';
    final events = <Map<String, dynamic>>[];
    void addEvent(Map<String, dynamic> row, String kind, double incoming, double outgoing, double cost, String reference, String note) {
      final date = rowDate(row);
      if (date == null) return;
      events.add({
        'date': date,
        'kind': kind,
        'incoming': incoming,
        'outgoing': outgoing,
        'cost': cost,
        'reference': reference,
        'note': note,
      });
    }

    for (final row in data['purchases']!) {
      if (row['name'] != name || normalizeType(row['type']) != type) continue;
      final quantity = n(row['baseQuantity'] ?? row['quantity']);
      final cost = n(row['price']) > 0 ? n(row['price']) : (quantity > 0 ? n(row['total']) / quantity : 0.0);
      addEvent(row, 'شراء', quantity, 0.0, cost.toDouble(), (row['invoiceId'] ?? row['purchaseId'] ?? '—').toString(), 'فاتورة شراء');
    }
    for (final row in data['productions']!) {
      if (row['name'] == name && type == 'مصنّع') {
        final quantity = n(row['quantity']);
        addEvent(row, 'إنتاج', quantity, 0, n(row['unitCost']), (row['productionId'] ?? row['invoiceId'] ?? '—').toString(), 'ناتج تصنيع');
      }
      final consumed = row['consumed'];
      if (consumed is! List) continue;
      for (final material in consumed.whereType<Map>()) {
        if (material['name'] != name || normalizeType(material['type']) != type) continue;
        final quantity = n(material['baseQuantity'] ?? material['quantity']);
        final cost = n(material['unitCost']);
        addEvent(row, 'استهلاك في التصنيع', 0, quantity, cost, (row['productionId'] ?? row['invoiceId'] ?? '—').toString(), 'تصنيع ${row['name'] ?? 'منتج'}');
      }
    }
    for (final row in data['sales']!) {
      if (row['name'] == name && normalizeType(row['type']) == type) {
        final quantity = n(row['baseQuantity'] ?? row['quantity']);
        final cost = n(row['unitCost']) > 0 ? n(row['unitCost']) : unitCost(name, type);
        addEvent(row, 'بيع', 0, quantity, cost, (row['invoiceId'] ?? row['saleId'] ?? '—').toString(), 'فاتورة بيع');
      }
      final packaging = row['packaging'];
      if (packaging is List) for (final pack in packaging.whereType<Map>()) {
        if (pack['name'] != name || normalizeType(pack['type']) != type) continue;
        final quantity = n(pack['baseQuantity'] ?? pack['quantity']);
        final cost = n(pack['unitCost']) > 0 ? n(pack['unitCost']) : unitCost(name, type);
        addEvent(row, 'صرف تغليف مع البيع', 0, quantity, cost, (row['invoiceId'] ?? row['saleId'] ?? '—').toString(), 'تغليف فاتورة بيع');
      }
    }
    for (final row in data['stockIssues']!) {
      if (row['name'] != name || normalizeType(row['type']) != type) continue;
      final quantity = n(row['baseQuantity'] ?? row['quantity']);
      addEvent(row, row['reason']?.toString() == 'هدر/تالف' ? 'هدر/تالف' : 'صرف', 0, quantity, n(row['unitCost']), (row['issueId'] ?? '—').toString(), (row['note'] ?? row['reason'] ?? '').toString());
    }

    for (final row in data['stockAdjustments']!) {
      if (row['name'] != name || normalizeType(row['type']) != type) continue;
      final delta = n(row['deltaBaseQuantity']);
      addEvent(
        row,
        'تسوية جرد (${row['reason'] ?? 'تعديل'})',
        delta > 0 ? delta : 0.0,
        delta < 0 ? -delta : 0.0,
        n(row['unitCost']),
        (row['adjustmentId'] ?? '—').toString(),
        'الرصيد قبل التسوية: ${n(row['previousBaseQuantity']).toStringAsFixed(3)}، الفعلي: ${n(row['countedBaseQuantity']).toStringAsFixed(3)} ${row['baseUnit'] ?? baseUnit}. ${row['note'] ?? ''}',
      );
    }

    events.sort((a, b) => (a['date'] as DateTime).compareTo(b['date'] as DateTime));
    final net = events.fold<double>(0, (sum, e) => sum + n(e['incoming']) - n(e['outgoing']));
    var balance = stock(name, type) - net;
    final rows = <Map<String, dynamic>>[];
    for (final event in events) {
      balance += n(event['incoming']) - n(event['outgoing']);
      rows.add({...event, 'balance': balance});
    }
    final lines = <String>[
      'الصنف: $name',
      'التصنيف: $type',
      'الوحدة الأساسية: $baseUnit',
      'الرصيد الحالي: ${stock(name, type).toStringAsFixed(3)} $baseUnit',
      ...rows.map((r) => '${(r['date'] as DateTime).toIso8601String().substring(0, 16)} — ${r['kind']} — وارد ${n(r['incoming']).toStringAsFixed(3)} — صادر ${n(r['outgoing']).toStringAsFixed(3)} — الرصيد ${n(r['balance']).toStringAsFixed(3)} — تكلفة الوحدة ${money(n(r['cost']))} — ${r['reference']} — ${r['note']}'),
    ];
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Scaffold(
      appBar: AppBar(title: Text('حركة $name'), actions: [
        IconButton(tooltip: 'طباعة / PDF', icon: const Icon(Icons.picture_as_pdf_outlined), onPressed: () => printPdfReport('سجل حركة $name', lines, rows.isEmpty ? dateOnly(DateTime.now()) : dateOnly(rows.first['date'] as DateTime), dateOnly(DateTime.now()))),
      ]),
      body: Column(children: [
        Card(margin: const EdgeInsets.all(10), child: ListTile(title: Text('$name • $type'), subtitle: Text('الوحدة الأساسية: $baseUnit'), trailing: Text('${stock(name, type).toStringAsFixed(3)} $baseUnit', style: const TextStyle(fontWeight: FontWeight.bold)))),
        Expanded(child: rows.isEmpty ? const Center(child: Text('لا توجد حركات مسجلة لهذا الصنف.')) : SingleChildScrollView(scrollDirection: Axis.horizontal, child: SingleChildScrollView(child: ResponsiveDataTable(
          columns: const [
            DataColumn(label: Text('التاريخ')),
            DataColumn(label: Text('نوع الحركة')),
            DataColumn(label: Text('رقم الفاتورة / السند')),
            DataColumn(label: Text('وارد')),
            DataColumn(label: Text('صادر')),
            DataColumn(label: Text('الرصيد')),
            DataColumn(label: Text('تكلفة الوحدة')),
            DataColumn(label: Text('إجمالي تكلفة الحركة')),
            DataColumn(label: Text('البيان')),
          ],
          rows: rows.map((r) => DataRow(cells: [
            DataCell(Text((r['date'] as DateTime).toIso8601String().substring(0, 16))),
            DataCell(Text(r['kind'].toString())),
            DataCell(Text(r['reference'].toString())),
            DataCell(Text(n(r['incoming']).toStringAsFixed(3))),
            DataCell(Text(n(r['outgoing']).toStringAsFixed(3))),
            DataCell(Text(n(r['balance']).toStringAsFixed(3))),
            DataCell(Text(money(n(r['cost'])))),
            DataCell(Text(money((n(r['incoming']) + n(r['outgoing'])) * n(r['cost'])))),
            DataCell(Text(r['note'].toString())),
          ])).toList(),
        )))),
      ]),
    )));
  }

  Future<void> _openSalesPeriodDetails(String title, DateTime start, DateTime end) async {
    final allRows = data['sales']!.where((row) {
      final date = rowDate(row);
      if (date == null) return false;
      final day = dateOnly(date);
      return !day.isBefore(dateOnly(start)) && !day.isAfter(dateOnly(end));
    }).toList();
    String itemSearch = '';
    String customerSearch = '';
    String paymentFilter = 'الكل';
    String salesTypeFilter = 'الكل';
    String sortKey = 'date';
    bool sortAscending = false;
    String dateText(Map<String, dynamic> row) => rowDate(row)?.toIso8601String().substring(0, 16) ?? '';
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (pageContext) => StatefulBuilder(
      builder: (pageContext, refresh) {
        final rows = allRows.where((row) {
          final name = (row['name'] ?? '').toString().toLowerCase();
          final customer = (row['customer'] ?? row['party'] ?? '').toString().toLowerCase();
          final payment = (row['payment'] ?? 'نقدي').toString();
          final rowType = normalizeType(row['type']);
          return name.contains(itemSearch.trim().toLowerCase()) &&
              customer.contains(customerSearch.trim().toLowerCase()) &&
              (paymentFilter == 'الكل' || payment == paymentFilter) &&
              (salesTypeFilter == 'الكل' || rowType == salesTypeFilter);
        }).toList();
        int compareRows(Map<String, dynamic> a, Map<String, dynamic> b) {
          dynamic value(Map<String, dynamic> row) {
            switch (sortKey) {
              case 'name': return (row['name'] ?? '').toString();
              case 'qty': return n(row['quantity']);
              case 'total': return n(row['total']);
              case 'customer': return (row['customer'] ?? row['party'] ?? '').toString();
              case 'payment': return (row['payment'] ?? '').toString();
              default: return rowDate(row) ?? DateTime(2000);
            }
          }
          final x = value(a), y = value(b);
          final result = x is DateTime && y is DateTime ? x.compareTo(y) : x is num && y is num ? x.compareTo(y) : x.toString().compareTo(y.toString());
          return sortAscending ? result : -result;
        }
        rows.sort(compareRows);
        final periodTotal = allRows.fold<double>(0, (sum, row) => sum + n(row['total']));
        final filteredTotal = rows.fold<double>(0, (sum, row) => sum + n(row['total']));
        final total = filteredTotal;
        final cashTotal = rows.where((row) => row['payment'] != 'آجل').fold<double>(0, (sum, row) => sum + n(row['total']));
        final creditTotal = rows.where((row) => row['payment'] == 'آجل').fold<double>(0, (sum, row) => sum + n(row['total']));
        final lines = <String>[
          'إجمالي مبيعات الفترة: ${money(periodTotal)}',
          'إجمالي النتائج بعد التصفية: ${money(filteredTotal)}',
          'المبيعات النقدية ضمن النتائج: ${money(cashTotal)}',
          'المبيعات الآجلة: ${money(creditTotal)}',
          'عدد بنود الفواتير: ${rows.length}',
          ...rows.map((row) => '${dateText(row)} — ${row['name'] ?? 'صنف'} — ${n(row['quantity']).toStringAsFixed(2)} ${row['unit'] ?? ''} — ${money(n(row['total']))} — ${row['customer'] ?? row['party'] ?? 'زبون نقدي'} — ${row['payment'] ?? ''}'),
        ];
        void sortBy(String key) => refresh(() { if (sortKey == key) { sortAscending = !sortAscending; } else { sortKey = key; sortAscending = true; } });
        return Scaffold(
          appBar: AppBar(title: Text(title), actions: [
            IconButton(tooltip: 'تصدير Excel', icon: const Icon(Icons.table_view_outlined), onPressed: () => exportReportExcel(title, lines)),
            IconButton(tooltip: 'طباعة / PDF', icon: const Icon(Icons.picture_as_pdf_outlined), onPressed: () => printPdfReport(title, lines, start, end)),
          ]),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('إجمالي مبيعات الفترة: ${money(periodTotal)}', style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 5),
              Text('إجمالي النتائج بعد التصفية: ${money(filteredTotal)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.teal)),
              const Divider(height: 16),
              Text('المبيعات النقدية ضمن النتائج: ${money(cashTotal)}'),
              Text('المبيعات الآجلة: ${money(creditTotal)}'),
              Text('عدد بنود الفواتير: ${rows.length}'),
            ]))),
            TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'بحث باسم المادة', border: OutlineInputBorder(), isDense: true), onChanged: (v) => refresh(() => itemSearch = v)),
            const SizedBox(height: 8),
            TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.person_search), labelText: 'بحث باسم الزبون', border: OutlineInputBorder(), isDense: true), onChanged: (v) => refresh(() => customerSearch = v)),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(value: paymentFilter, decoration: const InputDecoration(labelText: 'نوع الدفع', border: OutlineInputBorder(), isDense: true), items: const ['الكل', 'نقدي', 'آجل'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(), onChanged: (v) { if (v != null) refresh(() => paymentFilter = v); }),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(value: salesTypeFilter, decoration: const InputDecoration(labelText: 'تصفية حسب نوع المادة', border: OutlineInputBorder(), isDense: true), items: ['الكل', ...types].map((v) => DropdownMenuItem(value: v, child: Text(v == 'مصنّع' ? 'مصنع' : v))).toList(), onChanged: (v) { if (v != null) refresh(() => salesTypeFilter = v); }),
            const SizedBox(height: 10),
            if (rows.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('لا توجد فواتير مطابقة للفلاتر المحددة.'))
            else SingleChildScrollView(scrollDirection: Axis.horizontal, child: ResponsiveDataTable(
              sortColumnIndex: const ['date','name','qty','total','customer','payment'].indexOf(sortKey),
              sortAscending: sortAscending,
              columns: [
                DataColumn(label: const Text('التاريخ'), onSort: (_, __) => sortBy('date')),
                DataColumn(label: const Text('المادة'), onSort: (_, __) => sortBy('name')),
                DataColumn(label: const Text('الكمية'), onSort: (_, __) => sortBy('qty')),
                DataColumn(label: const Text('الإجمالي'), onSort: (_, __) => sortBy('total')),
                DataColumn(label: const Text('الزبون'), onSort: (_, __) => sortBy('customer')),
                DataColumn(label: const Text('الدفع'), onSort: (_, __) => sortBy('payment')),
              ],
              rows: rows.map((row) => DataRow(cells: [
                DataCell(Text(dateText(row))),
                DataCell(Text((row['name'] ?? 'صنف').toString())),
                DataCell(Text('${n(row['quantity']).toStringAsFixed(2)} ${row['unit'] ?? ''}')),
                DataCell(Text(money(n(row['total'])))),
                DataCell(Text((row['customer'] ?? row['party'] ?? 'زبون نقدي').toString())),
                DataCell(Text((row['payment'] ?? 'نقدي').toString())),
              ])).toList(),
            )),
          ]),
        );
      },
    )));
  }

  Future<void> showSalesOverviewReport() async {
    DateTime selectedDay = dateOnly(DateTime.now());
    DateTime rangeStart = dateOnly(DateTime.now());
    DateTime rangeEnd = dateOnly(DateTime.now());
    double totalFor(DateTime start, DateTime end) => data['sales']!.where((row) {
      final date = rowDate(row);
      if (date == null) return false;
      final day = dateOnly(date);
      return !day.isBefore(dateOnly(start)) && !day.isAfter(dateOnly(end));
    }).fold<double>(0, (sum, row) => sum + n(row['total']));
    final now = dateOnly(DateTime.now());
    final weekStart = weekStartFor(now);
    final monthStart = DateTime(now.year, now.month, 1);
    final monthEnd = DateTime(now.year, now.month + 1, 0);
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (pageContext) => StatefulBuilder(
      builder: (pageContext, refresh) => Scaffold(
        appBar: AppBar(title: const Text('تقرير المبيعات')),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          heading('ملخص المبيعات', 'اضغط على إجمالي أي فترة لعرض تفاصيل الفواتير'),
          Card(child: ListTile(title: const Text('مبيعات اليوم'), subtitle: Text(now.toIso8601String().substring(0, 10)), trailing: Text(money(totalFor(now, now)), style: const TextStyle(fontWeight: FontWeight.bold)), onTap: () => _openSalesPeriodDetails('تفاصيل مبيعات اليوم', now, now))),
          Card(child: ListTile(title: const Text('مبيعات الأسبوع'), subtitle: Text('${weekStart.toIso8601String().substring(0, 10)} إلى ${now.toIso8601String().substring(0, 10)}'), trailing: Text(money(totalFor(weekStart, now)), style: const TextStyle(fontWeight: FontWeight.bold)), onTap: () => _openSalesPeriodDetails('تفاصيل مبيعات الأسبوع', weekStart, now))),
          Card(child: ListTile(title: const Text('مبيعات الشهر'), subtitle: Text('${monthStart.toIso8601String().substring(0, 10)} إلى ${monthEnd.toIso8601String().substring(0, 10)}'), trailing: Text(money(totalFor(monthStart, monthEnd)), style: const TextStyle(fontWeight: FontWeight.bold)), onTap: () => _openSalesPeriodDetails('تفاصيل مبيعات الشهر', monthStart, monthEnd))),
          const Divider(height: 30),
          heading('مبيعات يوم آخر', 'اختر يوماً من التقويم لعرض إجمالي مبيعاته'),
          Card(child: ListTile(leading: const Icon(Icons.calendar_month), title: const Text('اختيار يوم آخر'), subtitle: Text(selectedDay.toIso8601String().substring(0, 10)), trailing: const Icon(Icons.chevron_right), onTap: () async {
            final picked = await showDatePicker(context: pageContext, initialDate: selectedDay, firstDate: DateTime(2000), lastDate: DateTime(2100));
            if (picked != null) refresh(() => selectedDay = dateOnly(picked));
          })),
          Card(child: ListTile(title: const Text('إجمالي مبيعات اليوم المحدد'), trailing: Text(money(totalFor(selectedDay, selectedDay)), style: const TextStyle(fontWeight: FontWeight.bold)), onTap: () => _openSalesPeriodDetails('تفاصيل مبيعات ${selectedDay.toIso8601String().substring(0, 10)}', selectedDay, selectedDay))),
          const Divider(height: 30),
          heading('تحديد فترة زمنية', 'اختر تاريخ البداية والنهاية ثم اضغط على الإجمالي لفتح الفواتير'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: () async { final d = await showDatePicker(context: pageContext, initialDate: rangeStart, firstDate: DateTime(2000), lastDate: DateTime(2100), helpText: 'من تاريخ'); if (d != null) refresh(() { rangeStart = dateOnly(d); if (rangeEnd.isBefore(rangeStart)) rangeEnd = rangeStart; }); }, icon: const Icon(Icons.calendar_today), label: Text('من: ${rangeStart.toIso8601String().substring(0, 10)}')),
            OutlinedButton.icon(onPressed: () async { final d = await showDatePicker(context: pageContext, initialDate: rangeEnd, firstDate: rangeStart, lastDate: DateTime(2100), helpText: 'إلى تاريخ'); if (d != null) refresh(() => rangeEnd = dateOnly(d)); }, icon: const Icon(Icons.event), label: Text('إلى: ${rangeEnd.toIso8601String().substring(0, 10)}')),
          ]),
          Card(child: ListTile(title: const Text('إجمالي مبيعات الفترة المحددة'), subtitle: Text('${rangeStart.toIso8601String().substring(0, 10)} إلى ${rangeEnd.toIso8601String().substring(0, 10)}'), trailing: Text(money(totalFor(rangeStart, rangeEnd)), style: const TextStyle(fontWeight: FontWeight.bold)), onTap: () => _openSalesPeriodDetails('تفاصيل مبيعات الفترة المحددة', rangeStart, rangeEnd))),
        ]),
      ),
    )));
  }

  Future<void> showPurchasesExpensesChooser(String title) async {
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (pageContext) => Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        heading(title, 'اختر نوع التقرير الذي تريد عرضه'),
        Card(child: ListTile(leading: const Icon(Icons.shopping_bag_outlined), title: const Text('المشتريات'), trailing: const Icon(Icons.chevron_left), onTap: () { Navigator.pop(pageContext); openReport('purchaseItems', 'تقرير المشتريات'); })),
        Card(child: ListTile(leading: const Icon(Icons.receipt_long), title: const Text('المصاريف'), trailing: const Icon(Icons.chevron_left), onTap: () { Navigator.pop(pageContext); openReport('expensesOnly', 'تقرير المصاريف'); })),
        Card(child: ListTile(leading: const Icon(Icons.person_remove_alt_1), title: const Text('السحوبات الشخصية'), trailing: const Icon(Icons.chevron_left), onTap: () { Navigator.pop(pageContext); showWithdrawalsReport('تقرير السحوبات الشخصية'); })),
      ]),
    )));
  }

  Future<void> showCapitalReport(String title) async {
    final now = dateOnly(DateTime.now());
    final weekStart = weekStartFor(now);
    final previousSnapshots = data['capitalSnapshots']!.where((row) {
      final date = rowDate(row);
      return date != null && dateOnly(date).isBefore(weekStart);
    }).toList()..sort((a, b) => rowDate(b)!.compareTo(rowDate(a)!));
    final previous = previousSnapshots.isEmpty ? null : previousSnapshots.first;
    final previousCapital = previous == null ? null : n(previous['capital']);
    final change = previousCapital == null ? null : operatingCapital - previousCapital;
    final weeklyWithdrawals = data['cashMovements']!.where((row) {
      final date = rowDate(row);
      if (row['type'] != 'سحب شخصي' || date == null) return false;
      final day = dateOnly(date);
      return !day.isBefore(weekStart) && !day.isAfter(now);
    }).fold<double>(0, (sum, row) => sum + n(row['amount']));
    final weeklyOperatingExpenses = data['expenses']!.where((row) {
      final d = rowDate(row);
      if (d == null) return false;
      final day = dateOnly(d);
      return !day.isBefore(weekStart) && !day.isAfter(now) &&
          row['isStockIssue'] != true;
    }).fold<double>(0, (sum, row) => sum + n(row['amount']));
    final weeklyDamagedExpenses = data['expenses']!.where((row) {
      final d = rowDate(row);
      if (d == null) return false;
      final day = dateOnly(d);
      final category = '${row['name'] ?? ''} ${row['note'] ?? ''}';
      return !day.isBefore(weekStart) && !day.isAfter(now) &&
          row['isStockIssue'] == true && category.contains('تالف');
    }).fold<double>(0, (sum, row) => sum + n(row['amount']));
    final values = <(String, String)>[
      ('رصيد الصندوق', money(cashBalance)),
      ('قيمة المخزون', money(currentStockValue)),
      ('ديون لنا', money(receivables)),
      ('ديون علينا', money(payables)),
      ('إجمالي رأس المال', money(operatingCapital)),
      ('رأس مال الأسبوع الماضي', previousCapital == null ? 'غير متوفر' : money(previousCapital)),
      ('مقدار التغير', change == null ? 'غير متوفر' : money(change)),
      ('السحوبات الشخصية خلال هذا الأسبوع', money(weeklyWithdrawals)),
      ('المصاريف التشغيلية خلال هذا الأسبوع', money(weeklyOperatingExpenses)),
      ('مصاريف التالف خلال هذا الأسبوع', money(weeklyDamagedExpenses)),
    ];
    final lines = <String>['تقرير رأس المال', ...values.map((entry) => '${entry.$1}: ${entry.$2}')];
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (pageContext) => Scaffold(
      appBar: AppBar(title: Text(title), actions: [
        IconButton(tooltip: 'طباعة / PDF', icon: const Icon(Icons.picture_as_pdf_outlined), onPressed: () => printPdfReport(title, lines, weekStart, now)),
      ]),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        heading('ملخص رأس المال', 'القيم الحالية حتى ${now.toIso8601String().substring(0, 10)}'),
        ...values.map((entry) => Card(margin: const EdgeInsets.symmetric(vertical: 4), child: ListTile(title: Text(entry.$1), trailing: Text(entry.$2, style: const TextStyle(fontWeight: FontWeight.bold))))),
        if (previous == null) const Padding(padding: EdgeInsets.all(8), child: Text('لا توجد لقطة محفوظة من الأسبوع الماضي؛ ستظهر المقارنة بعد توفر سجل سابق.', style: TextStyle(color: Colors.deepOrange))),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: () => showCapitalComparisonReport('تقرير مقارنة رأس المال'), icon: const Icon(Icons.compare_arrows), label: const Text('مقارنة رأس المال')),
      ]),
    )));
  }

  Future<void> openReport(String id, String title) async {
    if (id == 'sales') {
      await showSalesOverviewReport();
      return;
    }
    if (id == 'purchases') {
      await showPurchasesExpensesChooser(title);
      return;
    }
    if (id == 'capital') {
      await showCapitalReport(title);
      return;
    }
    if (id == 'debts') {
      await showDebtsSummaryReport(title);
      return;
    }
    if (id == 'withdrawals') {
      await showWithdrawalsReport(title);
      return;
    }
    if (id == 'capitalComparison') {
      await showCapitalComparisonReport(title);
      return;
    }
    final today = dateOnly(DateTime.now());
    final earliestSaleDate = data['sales']!.map(rowDate).whereType<DateTime>().map(dateOnly).fold<DateTime?>(null, (earliest, date) => earliest == null || date.isBefore(earliest) ? date : earliest);
    DateTime start = id == 'profit' ? (earliestSaleDate ?? today) : today;
    DateTime end = today;
    String period = 'اليوم';
    final chosen = (id == 'profit' || id == 'inventory') ? <String, dynamic>{'start': start, 'end': end} : await showDialog<Map<String,dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, refresh) => AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          searchableDropdownField(value: period, options: const ['اليوم','هذا الأسبوع','هذا الشهر','فترة مخصصة'], decoration: const InputDecoration(labelText: 'الفترة الزمنية', border: OutlineInputBorder()), onChanged: (v) async { if(v==null)return; if(v=='فترة مخصصة'){ final a=await showDatePicker(context:ctx,initialDate:start,firstDate:DateTime(2000),lastDate:DateTime(2100),helpText:'تاريخ البداية'); if(a==null)return; final b=await showDatePicker(context:ctx,initialDate:end.isBefore(a)?a:end,firstDate:a,lastDate:DateTime(2100),helpText:'تاريخ النهاية'); if(b==null)return; refresh((){period=v;start=dateOnly(a);end=dateOnly(b);}); return;} refresh(() {period=v; final now=dateOnly(DateTime.now()); if(v=='اليوم'){start=now;end=now;} else if(v=='هذا الأسبوع'){start=weekStartFor(now);end=now;} else {start=DateTime(now.year,now.month,1);end=DateTime(now.year,now.month+1,0);} });}),
          if(period=='فترة مخصصة') Padding(padding:const EdgeInsets.only(top:10),child:Text('من ${start.toIso8601String().substring(0,10)} إلى ${end.toIso8601String().substring(0,10)}')),
        ]),
        actions: [TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('إلغاء')), FilledButton(onPressed:()=>Navigator.pop(ctx,{'start':start,'end':end}),child:const Text('عرض التقرير'))],
      )),
    );
    if(chosen==null)return;
    start=chosen['start']; end=chosen['end'];
    if(!mounted)return;
    String inventorySearch = '';
    String purchaseSearch = '';
    String purchasePaymentFilter = 'الكل';
    String purchaseTypeFilter = 'الكل';
    String expenseSearch = '';
    String expensePaymentFilter = 'الكل';
    String productionSearch = '';
    String profitTypeFilter = 'الكل';
    String reportSortKey = '';
    bool reportSortAscending = true;
    final List<Map<String, dynamic>> reportSortRules = [];
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (reportContext) => StatefulBuilder(
        builder: (reportContext, refreshReport) {
          final lines = reportLines(id, start, end);
          final profitSalesRows = data['sales']!.where((row) {
            final date = rowDate(row);
            if (date == null) return false;
            final day = dateOnly(date);
            return !day.isBefore(dateOnly(start)) && !day.isAfter(dateOnly(end));
          }).toList();
          final purchasePeriodRows = data['purchases']!.where((row) {
            final date = rowDate(row); if (date == null) return false;
            final day = dateOnly(date);
            return !day.isBefore(dateOnly(start)) && !day.isAfter(dateOnly(end));
          }).toList();
          final purchaseRows = purchasePeriodRows.where((row) {
            final query = purchaseSearch.trim().toLowerCase();
            final searchable = '${row['name'] ?? ''} ${row['type'] ?? ''} ${row['supplier'] ?? row['party'] ?? ''} ${row['note'] ?? ''}'.toLowerCase();
            return searchable.contains(query) &&
                (purchasePaymentFilter == 'الكل' || (row['payment'] ?? 'نقدي') == purchasePaymentFilter) &&
                (purchaseTypeFilter == 'الكل' || normalizeType(row['type']) == purchaseTypeFilter);
          }).toList();
          final expenseRows = data['expenses']!.where((row) {
            final date = rowDate(row); if (date == null) return false;
            final day = dateOnly(date);
            if (day.isBefore(dateOnly(start)) || day.isAfter(dateOnly(end))) return false;
            final query = expenseSearch.trim().toLowerCase();
            final searchable = '${row['name'] ?? ''} ${row['note'] ?? ''} ${row['supplier'] ?? row['party'] ?? ''}'.toLowerCase();
            return searchable.contains(query) && (expensePaymentFilter == 'الكل' || (row['payment'] ?? 'نقدي') == expensePaymentFilter);
          }).toList();
          double estimatedSalesRowCost(Map<String, dynamic> row) {
            final name = (row['name'] ?? 'صنف').toString();
            var cost = n(row['quantity']) * unitCost(name, normalizeType(row['type']));
            return cost;
          }
          final profitGroupedRows = <String, Map<String, dynamic>>{};
          final filteredProfitSalesRows = profitSalesRows.where((row) =>
            profitTypeFilter == 'الكل' || normalizeType(row['type']) == profitTypeFilter
          ).toList();
          for (final row in filteredProfitSalesRows) {
            final name = (row['name'] ?? 'صنف').toString();
            final type = normalizeType(row['type']);
            final groupKey = '$name\u0000$type';
            final entry = profitGroupedRows.putIfAbsent(groupKey, () => {
              'name': name, 'type': type, 'quantity': 0.0, 'sales': 0.0, 'cost': 0.0,
            });
            entry['quantity'] = (entry['quantity'] as double) + n(row['quantity']);
            entry['sales'] = (entry['sales'] as double) + n(row['total']);
            entry['cost'] = (entry['cost'] as double) + estimatedSalesRowCost(row);
          }
          final profitRows = profitGroupedRows.entries.toList();
          final filteredEstimatedProfit = profitRows.fold<double>(0, (sum, entry) =>
            sum + (entry.value['sales'] as double) - (entry.value['cost'] as double)) - periodSum('expenses', 'amount', start, end);
          final bestGroupedRows = <String, Map<String, double>>{};
          for (final row in profitSalesRows) {
            final name = (row['name'] ?? 'صنف').toString();
            final entry = bestGroupedRows.putIfAbsent(name, () => {'quantity': 0, 'sales': 0});
            entry['quantity'] = entry['quantity']! + n(row['quantity']);
            entry['sales'] = entry['sales']! + n(row['total']);
          }
          final bestRows = bestGroupedRows.entries.toList()
            ..sort((a, b) => b.value['quantity']!.compareTo(a.value['quantity']!));
          int compareSortValues(dynamic a, dynamic b) {
            if (a is num && b is num) return a.compareTo(b);
            return a.toString().toLowerCase().compareTo(b.toString().toLowerCase());
          }
          void changeReportSort(String key) {
            refreshReport(() {
              final index = reportSortRules.indexWhere((rule) => rule['key'] == key);
              if (index >= 0) {
                reportSortRules[index]['ascending'] = !(reportSortRules[index]['ascending'] as bool);
              } else {
                reportSortRules.add({'key': key, 'ascending': true});
              }
              reportSortKey = reportSortRules.isEmpty ? '' : reportSortRules.first['key'] as String;
              reportSortAscending = reportSortRules.isEmpty ? true : reportSortRules.first['ascending'] as bool;
            });
          }
          List<Map<String, dynamic>> sortRulesFor(String prefix) => reportSortRules
              .where((rule) => (rule['key'] as String).startsWith(prefix))
              .toList();
          int compareByRules(List<Map<String, dynamic>> rules, dynamic Function(String key, dynamic row) valueOf, dynamic a, dynamic b) {
            for (final rule in rules) {
              final result = compareSortValues(valueOf(rule['key'] as String, a), valueOf(rule['key'] as String, b));
              if (result != 0) return (rule['ascending'] as bool) ? result : -result;
            }
            return 0;
          }
          // عرّف دوال الفرز قبل أول استخدام لها داخل builder؛ Dart لا يرفع
          // تعريف الدالة المحلية إلى ما قبل موضعها.
          final bestRules = sortRulesFor('best_');
          if (bestRules.isNotEmpty) {
            bestRows.sort((a, b) => compareByRules(bestRules, (key, raw) {
              final entry = raw as MapEntry<String, Map<String, double>>;
              switch (key) {
                case 'best_name': return entry.key;
                case 'best_sales': return entry.value['sales']!;
                default: return entry.value['quantity']!;
              }
            }, a, b));
          }
          final profitRules = sortRulesFor('profit_');
          if (profitRules.isNotEmpty) {
            profitRows.sort((a, b) => compareByRules(profitRules, (key, row) {
              final entry = row as MapEntry<String, Map<String, dynamic>>;
              switch (key) {
                case 'profit_name': return entry.value['name'];
                case 'profit_type': return entry.value['type'];
                case 'profit_qty': return entry.value['quantity'];
                case 'profit_sales': return entry.value['sales'];
                case 'profit_unitcost': return entry.value['quantity'] > 0 ? entry.value['cost'] / entry.value['quantity'] : 0.0;
                case 'profit_cost': return entry.value['cost'];
                default: return entry.value['sales'] - entry.value['cost'];
              }
            }, a, b));
          }
          final allInventoryRows = stockItems.toList();
          final inventoryRows = allInventoryRows.where((item) =>
            item['name'].toString().toLowerCase().contains(inventorySearch.trim().toLowerCase())
          ).toList();
          int compareReportRows(Map<String, dynamic> a, Map<String, dynamic> b, String key) {
            dynamic value(Map<String, dynamic> row) {
              switch (key) {
                case 'buy_name': case 'exp_name': return (row['name'] ?? '').toString();
                case 'buy_type': return (row['type'] ?? '').toString();
                case 'buy_qty': return n(row['quantity']);
                case 'buy_total': return n(row['total']);
                case 'buy_payment': case 'exp_payment': return (row['payment'] ?? '').toString();
                case 'exp_amount': return n(row['amount']);
                default: return rowDate(row) ?? DateTime(2000);
              }
            }
            final x = value(a), y = value(b);
            final result = x is DateTime && y is DateTime ? x.compareTo(y) : x is num && y is num ? x.compareTo(y) : x.toString().compareTo(y.toString());
            return reportSortAscending ? result : -result;
          }
          if (reportSortKey.startsWith('buy_')) purchaseRows.sort((a, b) => compareReportRows(a, b, reportSortKey));
          if (reportSortKey.startsWith('exp_')) expenseRows.sort((a, b) => compareReportRows(a, b, reportSortKey));
          final productionRows = data['productions']!.where((row) {
            final date = rowDate(row); if (date == null) return false;
            final day = dateOnly(date);
            if (day.isBefore(dateOnly(start)) || day.isAfter(dateOnly(end))) return false;
            final query = productionSearch.trim().toLowerCase();
            if (query.isEmpty) return true;
            final searchableValues = <String>[
              date.toIso8601String(),
              (row['name'] ?? row['product'] ?? '').toString(),
              n(row['quantity']).toString(),
              (row['unit'] ?? '').toString(),
              n(row['totalCost']).toString(),
              n(row['unitCost']).toString(),
              (row['productionId'] ?? row['invoiceId'] ?? '').toString(),
            ];
            return searchableValues.any((value) => value.toLowerCase().contains(query));
          }).toList();
          final productionQuantityByUnit = <String, double>{};
          for (final row in productionRows) {
            final unit = (row['unit'] ?? 'بدون وحدة').toString();
            productionQuantityByUnit[unit] = (productionQuantityByUnit[unit] ?? 0) + n(row['quantity']);
          }
          final productionTotalCost = productionRows.fold<double>(0, (sum, row) => sum + n(row['totalCost']));
          final productionRules = sortRulesFor('prod_');
          if (productionRules.isNotEmpty) {
            productionRows.sort((a, b) => compareByRules(productionRules, (key, raw) {
              final row = raw as Map<String, dynamic>;
              switch (key) {
                case 'prod_date': return rowDate(row)?.millisecondsSinceEpoch ?? 0;
                case 'prod_name': return (row['name'] ?? row['product'] ?? '').toString();
                case 'prod_qty': return n(row['quantity']);
                case 'prod_unit': return (row['unit'] ?? '').toString();
                case 'prod_cost': return n(row['totalCost']);
                default: return n(row['unitCost']);
              }
            }, a, b));
          }
          final cashRows = _cashLedgerRows(start, end);
          final cashFilteredIncoming = cashRows.fold<double>(0, (sum, row) => sum + n(row['incoming']));
          final cashFilteredOutgoing = cashRows.fold<double>(0, (sum, row) => sum + n(row['outgoing']));
          final cashOpeningLine = lines.firstWhere((line) => line.startsWith('رصيد بداية الفترة:'), orElse: () => 'رصيد بداية الفترة: —');
          final cashClosingLine = lines.firstWhere((line) => line.startsWith('رصيد نهاية الفترة:'), orElse: () => 'رصيد نهاية الفترة: —');
          final reportOutputLines = <String>[
            ...lines.where((line) =>
              (id != 'cash' || (!line.contains(' — مقبوض: ') && !line.contains(' — مدفوع: ') && !line.startsWith('رصيد بداية الفترة:') && !line.startsWith('إجمالي المقبوضات') && !line.startsWith('إجمالي المدفوعات') && !line.startsWith('رصيد نهاية الفترة:'))) &&
              (id != 'inventory' || !line.contains(' — القيمة:')) &&
              (id != 'production' || (!line.startsWith('تفاصيل عمليات التصنيع:') && !line.contains(' — الكمية:') && !line.startsWith('  مادة:'))) &&
              (id != 'profit' || (!line.contains(' — كمية ') && !line.startsWith('  تغليف ')))
            ),
            if (id == 'inventory') ...allInventoryRows.map((item) {
              final name=item['name'].toString(); final type=normalizeType(item['type']);
              final qty=stock(name,type); final cost=unitCost(name,type);
              final status=qty<=0.000001?'نافد':'متوفر';
              return '$name ($type): ${qty.toStringAsFixed(2)} ${item['unit'] ?? ''} — القيمة: ${money(qty*cost)} — الحالة: $status';
            }),
            if (id == 'cash') ...[
              cashOpeningLine,
              'إجمالي المقبوضات: ${money(cashFilteredIncoming)}',
              'إجمالي المدفوعات: ${money(cashFilteredOutgoing)}',
              cashClosingLine,
              ...cashRows.map((r) => '${r['date']} — ${r['type']} — ${r['note']} — ${r['party']} — مقبوض: ${money(r['incoming'] as double)} — مدفوع: ${money(r['outgoing'] as double)} — الرصيد: ${money(r['balance'] as double)}'),
            ],
            if (id == 'profit') ...profitRows.map((entry) => '${entry.value['name']} — النوع: ${entry.value['type']} — الكمية المباعة: ${entry.value['quantity'].toStringAsFixed(2)} — إجمالي المبيعات: ${money(entry.value['sales'])} — متوسط تكلفة المادة للوحدة: ${money(entry.value['quantity'] > 0 ? entry.value['cost'] / entry.value['quantity'] : 0)} — تكلفة المواد: ${money(entry.value['cost'])} — الربح التقديري: ${money(entry.value['sales'] - entry.value['cost'])}'),
            if (id == 'profit') ...data['expenses']!.where((row) { final d = rowDate(row); if (d == null) return false; final day = dateOnly(d); return !day.isBefore(dateOnly(start)) && !day.isAfter(dateOnly(end)); }).map((row) => 'مصروف — ${rowDate(row)?.toIso8601String().substring(0, 10) ?? ''} — ${row['name'] ?? row['category'] ?? 'مصروف'} — ${money(n(row['amount']))} — ${row['note'] ?? ''}'),
            if (id == 'best') ...bestRows.asMap().entries.map((entry) => '${entry.key + 1} — ${entry.value.key} — الكمية المباعة: ${entry.value.value['quantity']!.toStringAsFixed(2)} — إجمالي المبيعات: ${money(entry.value.value['sales']!)}'),
            if (id == 'production') ...productionRows.expand((row) => <String>[
              '${rowDate(row)?.toIso8601String().substring(0, 10) ?? 'غير محدد'} — ${row['name'] ?? row['product'] ?? 'إنتاج'} — الكمية: ${n(row['quantity']).toStringAsFixed(2)} ${row['unit'] ?? ''} — تكلفة الإنتاج: ${money(n(row['totalCost']))} — تكلفة الوحدة: ${money(n(row['unitCost']))}',
              if (row['consumed'] is List) ...((row['consumed'] as List).whereType<Map>().map((material) => '  مادة: ${material['name'] ?? ''} — كمية: ${n(material['quantity']).toStringAsFixed(3)} ${material['unit'] ?? ''} — تكلفة الوحدة: ${money(n(material['unitCost']))} — إجمالي التكلفة: ${money(n(material['totalCost']))}')),
            ]),
          ];
          Future<void> chooseReportDate(bool isStart) async {
            final picked = await showDatePicker(
              context: reportContext,
              initialDate: isStart ? start : end,
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
              helpText: isStart ? 'تاريخ بداية التقرير' : 'تاريخ نهاية التقرير',
            );
            if (picked == null) return;
            refreshReport(() {
              if (isStart) {
                start = dateOnly(picked);
                if (end.isBefore(start)) end = start;
              } else {
                end = dateOnly(picked);
                if (end.isBefore(start)) start = end;
              }
            });
          }
          return Scaffold(
            appBar: AppBar(
              title: Text(title),
              actions: [
                IconButton(tooltip: 'تصدير Excel', icon: const Icon(Icons.table_view_outlined), onPressed: () => exportReportExcel(title, reportOutputLines)),
                IconButton(tooltip: 'طباعة / PDF', icon: const Icon(Icons.picture_as_pdf_outlined), onPressed: () => printPdfReport(title, reportOutputLines, start, end)),
              ],
            ),
            body: SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  if (id != 'inventory') Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => chooseReportDate(true),
                            icon: const Icon(Icons.calendar_today),
                            label: Text('من: ${start.toIso8601String().substring(0, 10)}'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => chooseReportDate(false),
                            icon: const Icon(Icons.event),
                            label: Text('إلى: ${end.toIso8601String().substring(0, 10)}'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (const ['production', 'best'].contains(id))
                    const Padding(padding: EdgeInsets.symmetric(horizontal: 4, vertical: 3), child: Text('للفرز متعدد المستويات: اضغط عناوين الأعمدة بالترتيب الذي تريده؛ العمود الأول هو الأساسي، وما بعده معايير فرعية. اضغط العنوان مرة أخرى لعكس اتجاهه.', style: TextStyle(fontSize: 12, color: Colors.black54))),
                  if (!const ['inventory', 'cash', 'profit'].contains(id) && reportSortRules.any((rule) => (rule['key'] as String).startsWith({'inventory':'inv_', 'cash':'cash_', 'profit':'profit_', 'production':'prod_', 'best':'best_'}[id] ?? '__none__'))) ...[
                    Card(child: Padding(padding: const EdgeInsets.all(9), child: Wrap(
                      spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text('ترتيب حسب:'),
                        ...reportSortRules.where((rule) => (rule['key'] as String).startsWith({'inventory':'inv_', 'cash':'cash_', 'profit':'profit_', 'production':'prod_', 'best':'best_'}[id] ?? '__none__')).toList().asMap().entries.map((entry) {
                          final rule = entry.value; final key = rule['key'] as String;
                          final label = key.replaceFirst(RegExp(r'^(inv_|cash_|profit_|prod_|best_)'), '').replaceAll('_', ' ');
                          return Chip(label: Text('${entry.key + 1}. $label ${rule['ascending'] == true ? '↑' : '↓'}'));
                        }),
                        TextButton.icon(onPressed: () => refreshReport(() { reportSortRules.removeWhere((rule) => (rule['key'] as String).startsWith({'inventory':'inv_', 'cash':'cash_', 'profit':'profit_', 'production':'prod_', 'best':'best_'}[id] ?? '__none__')); reportSortKey = reportSortRules.isEmpty ? '' : reportSortRules.first['key'] as String; reportSortAscending = reportSortRules.isEmpty ? true : reportSortRules.first['ascending'] as bool; }), icon: const Icon(Icons.clear), label: const Text('مسح الترتيب')),
                      ],
                    ))),
                    const SizedBox(height: 6),
                  ],
                  if (id == 'inventory') ...[
                    Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(
                      'إجمالي قيمة المواد بالمستودع: ${money(currentStockValue)}',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                    ))),
                    Padding(padding: const EdgeInsets.fromLTRB(10, 8, 10, 10), child: TextField(
                      decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'بحث عن مادة محددة', border: OutlineInputBorder(), isDense: true),
                      onChanged: (value) => refreshReport(() => inventorySearch = value),
                    )),
                    if (inventoryRows.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('لا توجد مواد مطابقة للبحث.'))
                    else SingleChildScrollView(scrollDirection: Axis.horizontal, child: ResponsiveDataTable(
                      columns: const [
                        DataColumn(label: Text('التسلسل')),
                        DataColumn(label: Text('اسم الصنف')),
                        DataColumn(label: Text('النوع')),
                        DataColumn(label: Text('الكمية المتوفرة')),
                        DataColumn(label: Text('القيمة')),
                        DataColumn(label: Text('الحالة')),
                      ],
                      rows: inventoryRows.asMap().entries.map((entry) {
                        final item = entry.value;
                        final name = item['name'].toString();
                        final type = normalizeType(item['type']);
                        final quantity = stock(name, type);
                        final cost = unitCost(name, type);
                        final available = quantity > 0.000001;
                        final typeLabel = type == 'مصنّع' ? 'مصنع' : type;
                        return DataRow(cells: [
                          DataCell(Text('${entry.key + 1}')),
                          DataCell(Text(name), onTap: () => _showStockItemMovementHistory(name, type)),
                          DataCell(Text(typeLabel)),
                          DataCell(Text('${quantity.toStringAsFixed(2)} ${item['unit'] ?? ''}')),
                          DataCell(Text(money(quantity * cost))),
                          DataCell(Text(available ? 'متوفر' : 'نافذ', style: TextStyle(color: available ? Colors.green : Colors.red, fontWeight: FontWeight.bold))),
                        ]);
                      }).toList(),
                    )),
                  ] else if (id == 'purchaseItems') ...[
                    Card(child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text('إجمالي مشتريات الفترة: ${money(purchasePeriodRows.fold<double>(0, (sum, row) => sum + n(row['total'])))}', style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 5),
                        Text('إجمالي النتائج بعد التصفية: ${money(purchaseRows.fold<double>(0, (sum, row) => sum + n(row['total'])))}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.teal)),
                      ]),
                    )),
                    TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'بحث عن صنف أو مورد', border: OutlineInputBorder(), isDense: true), onChanged: (v) => refreshReport(() => purchaseSearch = v)),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(value: purchasePaymentFilter, decoration: const InputDecoration(labelText: 'طريقة الدفع', border: OutlineInputBorder(), isDense: true), items: const ['الكل', 'نقدي', 'آجل'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(), onChanged: (v) { if (v != null) refreshReport(() => purchasePaymentFilter = v); }),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(value: purchaseTypeFilter, decoration: const InputDecoration(labelText: 'تصفية حسب نوع المادة', border: OutlineInputBorder(), isDense: true), items: ['الكل', ...types].map((v) => DropdownMenuItem(value: v, child: Text(v == 'مصنّع' ? 'مصنع' : v))).toList(), onChanged: (v) { if (v != null) refreshReport(() => purchaseTypeFilter = v); }),
                    const SizedBox(height: 8),
                    if (purchaseRows.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('لا توجد مشتريات مطابقة.'))
                    else SingleChildScrollView(scrollDirection: Axis.horizontal, child: ResponsiveDataTable(
                      sortColumnIndex: reportSortKey.startsWith('buy_') ? const ['buy_date','buy_name','buy_type','buy_qty','buy_total','buy_payment'].indexOf(reportSortKey) : null,
                      sortAscending: reportSortAscending,
                      columns: [
                        DataColumn(label: const Text('التاريخ'), onSort: (_, __) => changeReportSort('buy_date')),
                        DataColumn(label: const Text('اسم الصنف'), onSort: (_, __) => changeReportSort('buy_name')),
                        DataColumn(label: const Text('النوع'), onSort: (_, __) => changeReportSort('buy_type')),
                        DataColumn(label: const Text('الكمية'), onSort: (_, __) => changeReportSort('buy_qty')),
                        DataColumn(label: const Text('الإجمالي'), onSort: (_, __) => changeReportSort('buy_total')),
                        DataColumn(label: const Text('الدفع'), onSort: (_, __) => changeReportSort('buy_payment')),
                      ],
                      rows: purchaseRows.map((row) => DataRow(cells: [
                        DataCell(Text(rowDate(row)?.toIso8601String().substring(0, 10) ?? '')),
                        DataCell(Text((row['name'] ?? '').toString())),
                        DataCell(Text((row['type'] ?? '').toString())),
                        DataCell(Text(n(row['quantity']).toStringAsFixed(2))),
                        DataCell(Text(money(n(row['total'])))),
                        DataCell(Text((row['payment'] ?? 'نقدي').toString())),
                      ])).toList(),
                    )),
                  ] else if (id == 'expensesOnly') ...[
                    Card(child: ListTile(title: const Text('إجمالي المصاريف'), trailing: Text(money(expenseRows.fold<double>(0, (sum, row) => sum + n(row['amount']))), style: const TextStyle(fontWeight: FontWeight.bold)))),
                    TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'بحث عن نوع مصروف أو بيان', border: OutlineInputBorder(), isDense: true), onChanged: (v) => refreshReport(() => expenseSearch = v)),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(value: expensePaymentFilter, decoration: const InputDecoration(labelText: 'طريقة الدفع', border: OutlineInputBorder(), isDense: true), items: const ['الكل', 'نقدي', 'آجل', 'داخلي'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(), onChanged: (v) { if (v != null) refreshReport(() => expensePaymentFilter = v); }),
                    const SizedBox(height: 8),
                    if (expenseRows.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('لا توجد مصاريف مطابقة.'))
                    else SingleChildScrollView(scrollDirection: Axis.horizontal, child: ResponsiveDataTable(
                      sortColumnIndex: reportSortKey.startsWith('exp_') ? const ['exp_date','exp_name','exp_amount','exp_payment'].indexOf(reportSortKey) : null,
                      sortAscending: reportSortAscending,
                      columns: [
                        DataColumn(label: const Text('التاريخ'), onSort: (_, __) => changeReportSort('exp_date')),
                        DataColumn(label: const Text('نوع المصروف'), onSort: (_, __) => changeReportSort('exp_name')),
                        DataColumn(label: const Text('المبلغ'), onSort: (_, __) => changeReportSort('exp_amount')),
                        DataColumn(label: const Text('الدفع'), onSort: (_, __) => changeReportSort('exp_payment')),
                        const DataColumn(label: Text('البيان')),
                      ],
                      rows: expenseRows.map((row) => DataRow(cells: [
                        DataCell(Text(rowDate(row)?.toIso8601String().substring(0, 10) ?? '')),
                        DataCell(Text((row['name'] ?? 'مصروف').toString())),
                        DataCell(Text(money(n(row['amount'])))),
                        DataCell(Text((row['payment'] ?? 'نقدي').toString())),
                        DataCell(Text((row['note'] ?? '').toString())),
                      ])).toList(),
                    )),
                  ] else if (id == 'cash') ...[
                    Card(child: Padding(padding: const EdgeInsets.all(10), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(cashOpeningLine),
                      Text('إجمالي المقبوضات: ${money(cashFilteredIncoming)}'),
                      Text('إجمالي المدفوعات: ${money(cashFilteredOutgoing)}'),
                      Text(cashClosingLine),
                    ]))),
                    if (cashRows.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('لا توجد حركات نقدية ضمن الفترة المحددة.'))
                    else ...[
                      const Padding(padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8), child: Text('تُعرض المقبوضات والمدفوعات على مستوى الفاتورة، اضغط على صف الفاتورة لعرض جميع موادها وتفاصيلها.', style: TextStyle(fontSize: 12, color: Colors.black54))),
                      SingleChildScrollView(scrollDirection: Axis.horizontal, child: ResponsiveDataTable(
                      showCheckboxColumn: false,
                      sortColumnIndex: null,
                      sortAscending: true,
                      columns: [
                        DataColumn(label: const Text('التاريخ')),
                        DataColumn(label: const Text('نوع الحركة')),
                        DataColumn(label: const Text('البيان')),
                        DataColumn(label: const Text('الجهة')),
                        DataColumn(label: const Text('مقبوض')),
                        DataColumn(label: const Text('مدفوع')),
                        DataColumn(label: const Text('الرصيد')),
                      ],
                      rows: cashRows.map((r) {
                        return DataRow(onSelectChanged: (_) {
                          final invoice = r['invoice'];
                          final invoiceKey = r['invoiceKey'];
                          if (invoice is Map<String, dynamic> && invoiceKey is String) {
                            showInvoiceDetails(invoiceKey, invoice);
                          } else {
                            _showCashMovementDetails(r);
                          }
                        }, cells: [
                          DataCell(Text(r['dateText'].toString())),
                          DataCell(Text(r['type'].toString())),
                          DataCell(Text(r['note'].toString())),
                          DataCell(Text(r['party'].toString())),
                          DataCell(Text(money(r['incoming'] as double))),
                          DataCell(Text(money(r['outgoing'] as double))),
                          DataCell(Text(money(r['balance'] as double))),
                        ]);
                      }).toList(),
                    )),
                    ],
                    ...lines.where((line) => !line.contains(' — مقبوض: ') && !line.contains(' — مدفوع: ') && !line.startsWith('رصيد بداية الفترة:') && !line.startsWith('إجمالي المقبوضات') && !line.startsWith('إجمالي المدفوعات') && !line.startsWith('رصيد نهاية الفترة:')).map((line) => Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(line, textDirection: TextDirection.rtl))),
                  ] else if (id == 'profit') ...[
                    Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('إجمالي الربح التقديري: ${money(filteredEstimatedProfit)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                      const SizedBox(height: 4),
                      Text('الفترة: ${start.toIso8601String().substring(0, 10)} إلى ${end.toIso8601String().substring(0, 10)}'),
                      const Text('التغليف يعالج ضمن مصاريف التشغيل ولا يدخل في تكلفة المادة المباعة.', style: TextStyle(color: Colors.black54, fontSize: 12)),
                    ]))),
                    heading('المواد المباعة والربح التقديري', 'الربح لكل مادة خلال الفترة المحددة'),
                    searchableDropdownField(
                      value: profitTypeFilter,
                      options: ['الكل', ...types],
                      decoration: const InputDecoration(labelText: 'تصفية حسب نوع المادة', border: OutlineInputBorder(), prefixIcon: Icon(Icons.filter_list)),
                      onChanged: (value) => refreshReport(() => profitTypeFilter = value ?? 'الكل'),
                    ),
                    const SizedBox(height: 8),
                    if (profitRows.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('لا توجد مواد مباعة مطابقة للتصفية خلال الفترة المحددة.'))
                    else SingleChildScrollView(scrollDirection: Axis.horizontal, child: ResponsiveDataTable(
                      sortColumnIndex: reportSortKey.startsWith('profit_') ? const ['profit_name','profit_type','profit_qty','profit_sales','profit_unitcost','profit_cost'].indexOf(reportSortKey) : null,
                      sortAscending: reportSortAscending,
                      columns: [
                        DataColumn(label: const Text('اسم المادة'), onSort: (_,__) => changeReportSort('profit_name')),
                        DataColumn(label: const Text('نوع المادة'), onSort: (_,__) => changeReportSort('profit_type')),
                        DataColumn(label: const Text('الكمية المباعة'), onSort: (_,__) => changeReportSort('profit_qty')),
                        DataColumn(label: const Text('الربح التقديري'), onSort: (_,__) => changeReportSort('profit_sales')),
                      ],
                      rows: profitRows.map((entry) => DataRow(cells: [
                        DataCell(Text(entry.value['name'].toString())),
                        DataCell(Text(entry.value['type'].toString())),
                        DataCell(Text((entry.value['quantity'] as double).toStringAsFixed(2))),
                        DataCell(Text(money((entry.value['sales'] as double) - (entry.value['cost'] as double)))),
                      ])).toList(),
                    )),
                  ] else if (id == 'production') ...[
                    Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('عدد عمليات التصنيع: ${productionRows.length}'),
                      Text('إجمالي تكلفة الإنتاج: ${money(productionTotalCost)}'),
                      const SizedBox(height: 6),
                      const Text('إجمالي كميات الإنتاج حسب الوحدة:', style: TextStyle(fontWeight: FontWeight.bold)),
                      if (productionQuantityByUnit.isEmpty) const Text('لا توجد عمليات تصنيع خلال الفترة.'),
                      ...productionQuantityByUnit.entries.map((entry) => Text('${entry.value.toStringAsFixed(2)} ${entry.key}')),
                    ]))),
                    Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: TextField(
                      decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'بحث في أعمدة تقرير الإنتاج (التاريخ، المنتج، الكمية، الوحدة، التكلفة، رقم السند)', border: OutlineInputBorder(), isDense: true),
                      onChanged: (value) => refreshReport(() => productionSearch = value),
                    )),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ResponsiveDataTable(
                        sortColumnIndex: reportSortKey.startsWith('prod_') ? const ['prod_date','prod_name','prod_qty','prod_unit','prod_cost','prod_unitcost'].indexOf(reportSortKey) : null,
                        sortAscending: reportSortAscending,
                        columns: [
                          DataColumn(label: const Text('التاريخ'), onSort: (_,__) => changeReportSort('prod_date')),
                          DataColumn(label: const Text('المنتج'), onSort: (_,__) => changeReportSort('prod_name')),
                          DataColumn(label: const Text('كمية الإنتاج'), onSort: (_,__) => changeReportSort('prod_qty')),
                          DataColumn(label: const Text('الوحدة'), onSort: (_,__) => changeReportSort('prod_unit')),
                          DataColumn(label: const Text('تكلفة الإنتاج'), onSort: (_,__) => changeReportSort('prod_cost')),
                          DataColumn(label: const Text('تكلفة الوحدة'), onSort: (_,__) => changeReportSort('prod_unitcost')),
                        ],
                        rows: productionRows.map((row) => DataRow(onSelectChanged: (_) => _showProductionDetails(row), cells: [
                          DataCell(Text(rowDate(row)?.toIso8601String().substring(0, 10) ?? '')),
                          DataCell(Text((row['name'] ?? row['product'] ?? '').toString())),
                          DataCell(Text(n(row['quantity']).toStringAsFixed(2))),
                          DataCell(Text((row['unit'] ?? '').toString())),
                          DataCell(Text(money(n(row['totalCost'])))),
                          DataCell(Text(money(n(row['unitCost'])))),
                        ])).toList(),
                      ),
                    ),
                    const Divider(),
                    heading('تفاصيل عمليات التصنيع', 'تعرض التفاصيل المطابقة للفترة والبحث الحاليين'),
                    ...reportOutputLines.where((line) => line.contains(' — الكمية:') || line.startsWith('  مادة:')).map((line) => Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(line, textDirection: TextDirection.rtl))),
                  ] else if (id == 'best') ...[
                    Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('عدد الأصناف المباعة: ${bestRows.length}'),
                        Text('إجمالي الكميات المباعة: ${bestRows.fold<double>(0, (sum, row) => sum + row.value['quantity']! ).toStringAsFixed(2)}'),
                        Text('إجمالي قيمة المبيعات: ${money(bestRows.fold<double>(0, (sum, row) => sum + row.value['sales']!))}'),
                      ],
                    ))),
                    heading('ترتيب الأصناف حسب الكمية المباعة', 'من الأعلى مبيعاً إلى الأقل خلال الفترة المحددة'),
                    if (bestRows.isEmpty)
                      const Padding(padding: EdgeInsets.all(16), child: Text('لا توجد مبيعات خلال الفترة المحددة.'))
                    else
                      SingleChildScrollView(scrollDirection: Axis.horizontal, child: ResponsiveDataTable(
                        sortColumnIndex: reportSortKey.startsWith('best_') ? const ['','best_name','best_qty','best_sales'].indexOf(reportSortKey) : null,
                        sortAscending: reportSortAscending,
                        columns: [
                          const DataColumn(label: Text('الترتيب')),
                          DataColumn(label: const Text('الصنف'), onSort: (_,__) => changeReportSort('best_name')),
                          DataColumn(label: const Text('إجمالي الكمية المباعة'), onSort: (_,__) => changeReportSort('best_qty')),
                          DataColumn(label: const Text('إجمالي المبيعات'), onSort: (_,__) => changeReportSort('best_sales')),
                        ],
                        rows: bestRows.asMap().entries.map((entry) => DataRow(cells: [
                          DataCell(Text('${entry.key + 1}')),
                          DataCell(Text(entry.value.key)),
                          DataCell(Text(entry.value.value['quantity']!.toStringAsFixed(2))),
                          DataCell(Text(money(entry.value.value['sales']!))),
                        ])).toList(),
                      )),
                  ] else ...[
                    ...lines.map((line) => Card(
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        child: Text(line, textDirection: TextDirection.rtl),
                      ),
                    )),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    ));
  }

  Widget stockQuantityAuditSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading('كميات المخزون الحالية', 'يمكن تغيير وحدة العرض؛ الحساب الفعلي يبقى بالوحدة الأساسية'),
        ...stockItems.map((item) {
          final name = item['name'].toString();
          final type = normalizeType(item['type']);
          final baseUnit = item['unit']?.toString() ?? 'كغ';
          final definition = findItem(name, type);
          final options = itemUnits(definition);
          if (options.isEmpty) options.add({'name': baseUnit, 'factor': 1.0});
          final key = '$name|$type';
          final selectedUnit = options.any((entry) => entry['name'] == inventoryDisplayUnits[key])
              ? inventoryDisplayUnits[key]!
              : baseUnit;
          final factor = unitFactor(definition, selectedUnit);
          final baseQuantity = stock(name, type);
          final quantity = baseQuantity * factor;
          final minimum = n(item['minStock']);
          final status = baseQuantity <= 0.000001
              ? 'نافد'
              : (minimum > 0 && baseQuantity <= minimum ? 'منخفض' : 'متوفر');
          return Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
            child: ListTile(
              dense: true,
              title: Text(name),
              subtitle: Text('$type • الأساس: $baseUnit • الحد الأدنى: ${minimum.toStringAsFixed(2)} $baseUnit • $status'),
              trailing: SizedBox(
                width: 145,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Expanded(child: Text(quantity.toStringAsFixed(2), textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.bold))),
                    const SizedBox(width: 5),
                    Expanded(
                      child: searchableDropdownField(
                        value: selectedUnit,
                        options: options.map((entry) => entry['name'].toString()).toList(),
                        decoration: const InputDecoration(isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.zero),
                        onChanged: (value) { if (value != null) setState(() => inventoryDisplayUnits[key] = value); },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  // ---------------- الجرد التشغيلي المستعاد من النسخة السابقة ----------------

  Widget inventoryAuditPage() {
    final now = DateTime.now();
    final todayDate = dateOnly(now);
    final weekStart = weekStartFor(todayDate);
    final monthStart = DateTime(now.year, now.month, 1);
    final monthEnd = DateTime(now.year, now.month + 1, 0);

    return ListView(
      children: [
        heading('الجرد والتقارير', 'ملخص الحركة اليومية والأسبوعية والشهرية'),

        salesBreakdown('تفصيل مبيعات اليوم', todayDate, todayDate),

        salesBreakdown('تفصيل مبيعات الأسبوع', weekStart, todayDate),

        salesBreakdown('تفصيل مبيعات الشهر', monthStart, monthEnd),

        purchasesExpensesBreakdown('المشتريات والمصاريف – اليوم', todayDate, todayDate),
        purchasesExpensesBreakdown('المشتريات والمصاريف – الأسبوع', weekStart, todayDate),
        purchasesExpensesBreakdown('المشتريات والمصاريف – الشهر', monthStart, monthEnd),
        profitLossBreakdown(todayDate, todayDate, 'اليوم'),
        profitLossBreakdown(weekStart, todayDate, 'الأسبوع'),
        profitLossBreakdown(monthStart, monthEnd, 'الشهر'),

        heading('قيمة المخزون الحالي', 'تقدير حسب آخر سعر شراء وآخر تكلفة تصنيع'),
        ...['خام', 'جاهز', 'مصنّع', 'تغليف'].map((type) {
          double value = 0;
          for (final item in stockItems.where((e) => e['type'] == type)) {
            value += stock(item['name'].toString(), type) *
                unitCost(item['name'].toString(), type);
          }
          return reportCategory('قيمة مخزون $type', value);
        }),

        reportCategory('رصيد الصندوق الحالي', cashBalance),

        const Divider(height: 30),

        heading('جرد بنطاق مخصص', 'اختر تاريخ البداية والنهاية'),

        CustomRangeReport(
          onCalculate: (start, end) {
            setState(() {
              customStart = start;
              customEnd = end;
              customRangeSelected = true;
            });
          },
          initialStart: customStart,
          initialEnd: customEnd,
        ),

        if (customRangeSelected && customStart != null && customEnd != null) ...[
          salesBreakdown('تفصيل المبيعات للفترة المخصصة', customStart!, customEnd!),
          purchasesExpensesBreakdown('المشتريات والمصاريف – الفترة المخصصة', customStart!, customEnd!),
          profitLossBreakdown(customStart!, customEnd!, 'الفترة المخصصة'),
        ],

        const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'قيمة المخزون تقديرية حسب آخر تكلفة مسجلة، وليست جرداً تاريخياً للأيام السابقة.',
            style: TextStyle(color: Colors.grey),
          ),
        ),
      ],
    );
  }


  Widget reportsPage() {
    final reports = <(String,String,IconData)>[
      ('sales','تقرير المبيعات',Icons.point_of_sale),
      ('purchases','تقرير المشتريات والمصاريف',Icons.receipt_long),
      ('capital','تقرير رأس المال',Icons.account_balance),
      ('cash','تقرير حركة الصندوق',Icons.wallet),
      ('production','تقرير الإنتاج',Icons.precision_manufacturing),
      ('profit','تقرير الأرباح والخسائر',Icons.trending_up),
      ('best','الأصناف الأكثر مبيعاً',Icons.star),
    ];
    return ListView(padding: const EdgeInsets.only(bottom: 20), children: [
      heading('التقارير', 'اختر التقرير والفترة ثم اعرضه أو اطبعه أو احفظه PDF'),
      ...reports.map((r)=>Card(margin:const EdgeInsets.symmetric(horizontal:12,vertical:5),child:ListTile(leading:CircleAvatar(child:Icon(r.$3)),title:Text(r.$2,style:const TextStyle(fontWeight:FontWeight.w600)),subtitle:const Text('عرض التفاصيل • طباعة • حفظ PDF'),trailing:const Icon(Icons.chevron_right),onTap:()=>openReport(r.$1,r.$2)))),
      const Padding(padding:EdgeInsets.all(14),child:Text('ملاحظة: قيمة المخزون والربح تقديريان وفق تكلفة الوحدة المتاحة حالياً. لا تدخل المعدات والأصول الثابتة في رأس المال.',style:TextStyle(color:Colors.grey))),
    ]);
  }

  DateTime? customStart;
  DateTime? customEnd;
  bool customRangeSelected = false;

  // ---------------- النسخ الاحتياطي ----------------

  Widget backupPage() {
    return ListView(
      children: [
        heading('النسخ الاحتياطي', 'حفظ بيانات التطبيق واستعادتها'),
        Card(
          child: ListTile(
            leading: const Icon(Icons.file_upload_outlined),
            title: const Text('تصدير نسخة احتياطية'),
            subtitle: const Text('حفظ جميع البيانات في ملف JSON'),
            onTap: backupData,
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.restore),
            title: const Text('استعادة نسخة احتياطية'),
            subtitle: const Text('استبدال البيانات ببيانات ملف سابق'),
            onTap: restoreData,
          ),
        ),
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'احتفظ بنسخة خارج الهاتف بشكل دوري. البيانات محفوظة محلياً ولا تتم مزامنتها تلقائياً مع GitHub.',
            style: TextStyle(color: Colors.grey),
          ),
        ),
      ],
    );
  }

  Future<void> editUnitsSetting() async {
    final current = units.join('، ');
    final value = await form(
      title: 'تخصيص وحدات القياس',
      fields: [
        FormInput(
          'units',
          'الوحدات مفصولة بفاصلة عربية أو إنجليزية',
          initial: current,
        ),
      ],
    );
    if (value == null) return;

    final parsed = (value['units'] ?? '')
        .split(RegExp(r'[,،]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    if (parsed.isEmpty) {
      msg('يجب الاحتفاظ بوحدة قياس واحدة على الأقل');
      return;
    }

    setState(() {
      settings['units'] = parsed;
      if (!parsed.contains(settings['defaultUnit'])) {
        settings['defaultUnit'] = parsed.first;
      }
    });
    await saveData();
    msg('تم حفظ وحدات القياس الجديدة. السجلات السابقة لم تتغير.');
  }

  Future<void> editTypesSetting() async {
    final value = await form(
      title: 'تخصيص تصنيفات الأصناف',
      fields: [
        FormInput(
          'types',
          'التصنيفات الأساسية والإضافية مفصولة بفاصلة',
          initial: types.join('، '),
        ),
      ],
    );
    if (value == null) return;

    final parsed = (value['types'] ?? '')
        .split(RegExp(r'[,،]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    const requiredTypes = ['خام', 'جاهز', 'مصنّع', 'تغليف'];
    for (final requiredType in requiredTypes) {
      if (!parsed.contains(requiredType)) parsed.add(requiredType);
    }

    setState(() => settings['types'] = parsed);
    await saveData();
    msg('تم حفظ التصنيفات. التصنيفات الأساسية لا يمكن حذفها لضمان سلامة الحسابات.');
  }

  Future<void> editStoreDetails() async {
    final value = await form(
      title: 'تعديل بيانات المتجر',
      fields: [
        FormInput('storeName', 'اسم المحل', initial: (settings['storeName'] ?? 'حلويات عمار').toString()),
        FormInput('storePhone', 'رقم الهاتف', initial: (settings['storePhone'] ?? '').toString(), required: false),
        FormInput('storeAddress', 'عنوان المحل', initial: (settings['storeAddress'] ?? '').toString(), required: false),
      ],
    );
    if (value == null) return;
    settings['storeName'] = value['storeName']!.trim().isEmpty ? 'حلويات عمار' : value['storeName']!.trim();
    settings['storePhone'] = value['storePhone']!.trim();
    settings['storeAddress'] = value['storeAddress']!.trim();
    await saveData();
    if (mounted) setState(() {});
    msg('تم حفظ بيانات المتجر');
  }

  Future<void> editReportPrintSettings() async {
    const colors = <String, String>{
      'أسود': '#222222',
      'رمادي': '#666666',
      'أزرق': '#174EA6',
      'أخضر': '#26734D',
      'أحمر': '#A83232',
      'ذهبي': '#A17A32',
    };
    Map<String, dynamic> currentConfig(String key, Map<String, dynamic> fallback) {
      final value = settings[key];
      return value is Map ? {...fallback, ...Map<String, dynamic>.from(value)} : fallback;
    }

    final header = currentConfig('reportPrintHeader', {
      'content': '{اسم المحل}\nالهاتف: {الهاتف}\nالعنوان: {العنوان}',
      'fontSize': 9.0,
      'lineSpacing': 3.0,
      'alignment': 'وسط',
      'color': '#666666',
    });
    final footer = currentConfig('reportPrintFooter', {
      'content': 'صفحة {صفحة} من {عدد الصفحات}',
      'fontSize': 8.0,
      'lineSpacing': 2.0,
      'alignment': 'وسط',
      'color': '#666666',
    });
    final invoiceEnding = currentConfig('invoicePrintEnding', {
      'content': 'شكراً لثقتكم بـ{اسم المحل}',
      'fontSize': 12.0,
      'lineSpacing': 2.0,
      'alignment': 'وسط',
      'color': '#222222',
    });
    final headerController = TextEditingController(text: header['content'].toString());
    final footerController = TextEditingController(text: footer['content'].toString());
    final invoiceEndingController = TextEditingController(text: invoiceEnding['content'].toString());
    var headerSize = (header['fontSize'] as num).toDouble();
    var footerSize = (footer['fontSize'] as num).toDouble();
    var headerSpacing = (header['lineSpacing'] as num).toDouble();
    var footerSpacing = (footer['lineSpacing'] as num).toDouble();
    var headerAlignment = header['alignment'].toString();
    var footerAlignment = footer['alignment'].toString();
    var invoiceEndingSize = (invoiceEnding['fontSize'] as num).toDouble();
    var invoiceEndingSpacing = (invoiceEnding['lineSpacing'] as num).toDouble();
    var invoiceEndingAlignment = invoiceEnding['alignment'].toString();
    var headerColor = colors.values.contains(header['color']) ? header['color'].toString() : '#666666';
    var footerColor = colors.values.contains(footer['color']) ? footer['color'].toString() : '#666666';
    var invoiceEndingColor = colors.values.contains(invoiceEnding['color']) ? invoiceEnding['color'].toString() : '#222222';
    var invoicePaperWidth = (int.tryParse(settings['invoicePaperWidth']?.toString() ?? '') ?? 80) == 58 ? 58 : 80;
    var invoiceDefaultPrintFormat = settings['invoiceDefaultPrintFormat'] == 'a4' ? 'a4' : 'roll';
    var invoiceA4FontSize = (settings['invoiceA4FontSize'] as num?)?.toDouble() ?? 11.0;
    final invoiceA4Style = currentConfig('invoiceA4Style', {
      'alignment': 'يمين', 'lineSpacing': 1.0, 'bold': false, 'color': '#222222',
    });
    var invoiceA4Alignment = invoiceA4Style['alignment'].toString();
    var invoiceA4Spacing = (invoiceA4Style['lineSpacing'] as num).toDouble();
    var invoiceA4Bold = invoiceA4Style['bold'] == true;
    var invoiceA4Color = colors.values.contains(invoiceA4Style['color'])
        ? invoiceA4Style['color'].toString() : '#222222';

    String previewText(String value) => value
        .replaceAll('{اسم المحل}', (settings['storeName'] ?? 'حلويات عمار').toString())
        .replaceAll('{الهاتف}', (settings['storePhone'] ?? '').toString())
        .replaceAll('{العنوان}', (settings['storeAddress'] ?? '').toString())
        .replaceAll('{عنوان التقرير}', 'تقرير المبيعات')
        .replaceAll('{الفترة}', '2026-12-01 إلى 2026-12-11')
        .replaceAll('{تاريخ الطباعة}', DateTime.now().toIso8601String().substring(0, 16).replaceFirst('T', ' '))
        .replaceAll('{صفحة}', '1')
        .replaceAll('{عدد الصفحات}', '3');

    Widget colorDropdown(String value, ValueChanged<String?> onChanged) => DropdownButtonFormField<String>(
      value: value,
      decoration: const InputDecoration(labelText: 'لون النص', border: OutlineInputBorder(), isDense: true),
      items: colors.entries.map((entry) => DropdownMenuItem(
        value: entry.value,
        child: Row(children: [Container(width: 18, height: 18, decoration: BoxDecoration(color: Color(int.parse('FF${entry.value.substring(1)}', radix: 16)), shape: BoxShape.circle)), const SizedBox(width: 8), Text(entry.key)]),
      )).toList(),
      onChanged: onChanged,
    );

    Widget alignmentDropdown(String value, ValueChanged<String?> onChanged) => DropdownButtonFormField<String>(
      value: value,
      decoration: const InputDecoration(labelText: 'المحاذاة', border: OutlineInputBorder(), isDense: true),
      items: const ['يمين', 'وسط', 'يسار'].map((item) => DropdownMenuItem(value: item, child: Text(item))).toList(),
      onChanged: onChanged,
    );

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) => AlertDialog(
          title: const Text('تنسيق الطباعة'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('رأس التقرير', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 8),
                  TextField(controller: headerController, onChanged: (_) => refresh(() {}), minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'محتوى الرأس', helperText: 'يمكنك استخدام: {اسم المحل}، {الهاتف}، {العنوان}، {عنوان التقرير}، {الفترة}، {تاريخ الطباعة}', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  Row(children: [const Text('حجم الخط'), const Spacer(), Text('${headerSize.toStringAsFixed(0)}')]),
                  Slider(value: headerSize.clamp(8.0, 24.0).toDouble(), min: 8, max: 24, divisions: 16, onChanged: (v) => refresh(() => headerSize = v)),
                  Row(children: [const Text('تباعد الأسطر'), const Spacer(), Text('${headerSpacing.toStringAsFixed(0)}')]),
                  Slider(value: headerSpacing.clamp(0.0, 12.0).toDouble(), min: 0, max: 12, divisions: 12, onChanged: (v) => refresh(() => headerSpacing = v)),
                  Row(children: [Expanded(child: alignmentDropdown(headerAlignment, (v) { if (v != null) refresh(() => headerAlignment = v); })), const SizedBox(width: 8), Expanded(child: colorDropdown(headerColor, (v) { if (v != null) refresh(() => headerColor = v); }))]),
                  const SizedBox(height: 8),
                  Card(color: Theme.of(context).colorScheme.surface, child: Padding(padding: const EdgeInsets.all(10), child: Align(alignment: headerAlignment == 'يمين' ? Alignment.centerRight : headerAlignment == 'يسار' ? Alignment.centerLeft : Alignment.center, child: Text(previewText(headerController.text), textAlign: headerAlignment == 'يمين' ? TextAlign.right : headerAlignment == 'يسار' ? TextAlign.left : TextAlign.center, style: TextStyle(fontSize: headerSize, height: 1 + headerSpacing / 14, color: Color(int.parse('FF${headerColor.substring(1)}', radix: 16))))))),
                  const Divider(height: 28),
                  const Text('تذييل التقرير', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 8),
                  TextField(controller: footerController, onChanged: (_) => refresh(() {}), minLines: 1, maxLines: 4, decoration: const InputDecoration(labelText: 'محتوى التذييل', helperText: 'يمكنك استخدام: {اسم المحل}، {عنوان التقرير}، {تاريخ الطباعة}، {صفحة}، {عدد الصفحات}', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  Row(children: [const Text('حجم الخط'), const Spacer(), Text('${footerSize.toStringAsFixed(0)}')]),
                  Slider(value: footerSize.clamp(8.0, 24.0).toDouble(), min: 8, max: 24, divisions: 16, onChanged: (v) => refresh(() => footerSize = v)),
                  Row(children: [const Text('تباعد الأسطر'), const Spacer(), Text('${footerSpacing.toStringAsFixed(0)}')]),
                  Slider(value: footerSpacing.clamp(0.0, 12.0).toDouble(), min: 0, max: 12, divisions: 12, onChanged: (v) => refresh(() => footerSpacing = v)),
                  Row(children: [Expanded(child: alignmentDropdown(footerAlignment, (v) { if (v != null) refresh(() => footerAlignment = v); })), const SizedBox(width: 8), Expanded(child: colorDropdown(footerColor, (v) { if (v != null) refresh(() => footerColor = v); }))]),
                  const SizedBox(height: 8),
                  Card(color: Theme.of(context).colorScheme.surface, child: Padding(padding: const EdgeInsets.all(10), child: Align(alignment: footerAlignment == 'يمين' ? Alignment.centerRight : footerAlignment == 'يسار' ? Alignment.centerLeft : Alignment.center, child: Text(previewText(footerController.text), textAlign: footerAlignment == 'يمين' ? TextAlign.right : footerAlignment == 'يسار' ? TextAlign.left : TextAlign.center, style: TextStyle(fontSize: footerSize, height: 1 + footerSpacing / 14, color: Color(int.parse('FF${footerColor.substring(1)}', radix: 16))))))),
                  const Divider(height: 28),
                  const Text('إعدادات ورق الفاتورة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: invoiceDefaultPrintFormat,
                    decoration: const InputDecoration(labelText: 'صيغة الطباعة الافتراضية للفاتورة', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'roll', child: Text('رول حراري')),
                      DropdownMenuItem(value: 'a4', child: Text('PDF بحجم A4')),
                    ],
                    onChanged: (v) { if (v != null) refresh(() => invoiceDefaultPrintFormat = v); },
                  ),
                  const SizedBox(height: 10),
                  Row(children: [const Text('حجم خط فاتورة A4'), const Spacer(), Text(invoiceA4FontSize.toStringAsFixed(0))]),
                  Slider(value: invoiceA4FontSize.clamp(9.0, 13.0).toDouble(), min: 9, max: 13, divisions: 4, onChanged: (v) => refresh(() => invoiceA4FontSize = v)),
                  const Text('الافتراضي 11، مع تنسيق مضغوط للفاتورة لتقليل احتمال امتدادها إلى صفحة ثانية.'),
                  const SizedBox(height: 12),
                  const Text('تنسيقات نص فاتورة A4', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  alignmentDropdown(invoiceA4Alignment, (v) { if (v != null) refresh(() => invoiceA4Alignment = v); }),
                  const SizedBox(height: 10),
                  Row(children: [const Text('التباعد بين الأصناف'), const Spacer(), Text(invoiceA4Spacing.toStringAsFixed(1))]),
                  Slider(value: invoiceA4Spacing.clamp(0.0, 6.0).toDouble(), min: 0, max: 6, divisions: 12, onChanged: (v) => refresh(() => invoiceA4Spacing = v)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('خط غامق'),
                    subtitle: const Text('تطبيق الخط الغامق على تفاصيل الأصناف'),
                    value: invoiceA4Bold,
                    onChanged: (v) => refresh(() => invoiceA4Bold = v),
                  ),
                  colorDropdown(invoiceA4Color, (v) { if (v != null) refresh(() => invoiceA4Color = v); }),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(value: invoicePaperWidth, decoration: const InputDecoration(labelText: 'عرض رول الطابعة', border: OutlineInputBorder()), items: const [DropdownMenuItem(value: 58, child: Text('58 مم')), DropdownMenuItem(value: 80, child: Text('80 مم'))], onChanged: (v) { if (v != null) refresh(() => invoicePaperWidth = v); }),
                  const SizedBox(height: 16),
                  const Text('نهاية الفاتورة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 8),
                  TextField(controller: invoiceEndingController, onChanged: (_) => refresh(() {}), minLines: 1, maxLines: 4, decoration: const InputDecoration(labelText: 'عبارة نهاية الفاتورة', helperText: 'مثال: شكراً لثقتكم بـ{اسم المحل} — يمكنك استخدام {اسم المحل} و{الهاتف} و{العنوان}', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  Row(children: [const Text('حجم الخط'), const Spacer(), Text('${invoiceEndingSize.toStringAsFixed(0)}')]),
                  Slider(value: invoiceEndingSize.clamp(8.0, 24.0).toDouble(), min: 8, max: 24, divisions: 16, onChanged: (v) => refresh(() => invoiceEndingSize = v)),
                  Row(children: [const Text('تباعد الأسطر'), const Spacer(), Text('${invoiceEndingSpacing.toStringAsFixed(0)}')]),
                  Slider(value: invoiceEndingSpacing.clamp(0.0, 12.0).toDouble(), min: 0, max: 12, divisions: 12, onChanged: (v) => refresh(() => invoiceEndingSpacing = v)),
                  Row(children: [Expanded(child: alignmentDropdown(invoiceEndingAlignment, (v) { if (v != null) refresh(() => invoiceEndingAlignment = v); })), const SizedBox(width: 8), Expanded(child: colorDropdown(invoiceEndingColor, (v) { if (v != null) refresh(() => invoiceEndingColor = v); }))]),
                  const SizedBox(height: 8),
                  Card(color: Theme.of(context).colorScheme.surface, child: Padding(padding: const EdgeInsets.all(10), child: Align(alignment: invoiceEndingAlignment == 'يمين' ? Alignment.centerRight : invoiceEndingAlignment == 'يسار' ? Alignment.centerLeft : Alignment.center, child: Text(previewText(invoiceEndingController.text), textAlign: invoiceEndingAlignment == 'يمين' ? TextAlign.right : invoiceEndingAlignment == 'يسار' ? TextAlign.left : TextAlign.center, style: TextStyle(fontSize: invoiceEndingSize, height: 1 + invoiceEndingSpacing / 14, color: Color(int.parse('FF${invoiceEndingColor.substring(1)}', radix: 16))))))),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton.icon(
              onPressed: () async {
                settings['reportPrintHeader'] = {
                  'content': headerController.text,
                  'fontSize': headerSize,
                  'lineSpacing': headerSpacing,
                  'alignment': headerAlignment,
                  'color': headerColor,
                };
                settings['reportPrintFooter'] = {
                  'content': footerController.text,
                  'fontSize': footerSize,
                  'lineSpacing': footerSpacing,
                  'alignment': footerAlignment,
                  'color': footerColor,
                };
                settings['invoicePaperWidth'] = invoicePaperWidth;
                settings['invoiceDefaultPrintFormat'] = invoiceDefaultPrintFormat;
                settings['invoiceA4FontSize'] = invoiceA4FontSize;
                settings['invoiceA4Style'] = {
                  'alignment': invoiceA4Alignment,
                  'lineSpacing': invoiceA4Spacing,
                  'bold': invoiceA4Bold,
                  'color': invoiceA4Color,
                };
                settings['invoicePrintEnding'] = {
                  'content': invoiceEndingController.text,
                  'fontSize': invoiceEndingSize,
                  'lineSpacing': invoiceEndingSpacing,
                  'alignment': invoiceEndingAlignment,
                  'color': invoiceEndingColor,
                };
                await saveData();
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                if (mounted) setState(() {});
                msg('تم حفظ تنسيقات الطباعة وعبارة نهاية الفاتورة');
              },
              icon: const Icon(Icons.save),
              label: const Text('حفظ التنسيق'),
            ),
          ],
        ),
      ),
    );
    headerController.dispose();
    footerController.dispose();
    invoiceEndingController.dispose();
  }

  Future<void> editGeneralSettings() async {
    final value = await form(
      title: 'الإعدادات العامة',
      fields: [
        FormInput(
          'currencySymbol',
          'رمز العملة',
          initial: settings['currencySymbol']?.toString() ?? 'ل.س',
        ),
        FormInput(
          'decimalDigits',
          'عدد الخانات العشرية (0 إلى 4)',
          numeric: true,
          initial: settings['decimalDigits']?.toString() ?? '2',
        ),
        FormInput(
          'defaultUnit',
          'الوحدة الافتراضية',
          options: units,
          initial: units.contains(settings['defaultUnit'])
              ? settings['defaultUnit'].toString()
              : units.first,
        ),
      ],
    );
    if (value == null) return;

    final digits = int.tryParse(value['decimalDigits'] ?? '') ?? 2;
    setState(() {
      settings['currencySymbol'] =
          (value['currencySymbol'] ?? '').trim().isEmpty
              ? 'ل.س'
              : value['currencySymbol']!.trim();
      settings['decimalDigits'] = digits.clamp(0, 4).toInt();
      settings['defaultUnit'] = value['defaultUnit'] ?? units.first;
    });
    await saveData();
    msg('تم حفظ الإعدادات العامة');
  }

  Future<void> clearAllData() async {
    final savedPassword = settings['cashPassword']?.toString() ?? '';
    if (savedPassword.isEmpty) {
      msg('يجب تعيين كلمة مرور الصندوق من الإعدادات أولاً قبل تصفير البيانات');
      return;
    }
    final entered = await _promptCashPassword('أدخل كلمة المرور لتصفير كافة البيانات');
    if (entered == null) return;
    if (entered != savedPassword) {
      msg('كلمة المرور غير صحيحة، لم يتم حذف أي بيانات');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('تحذير: حذف كافة البيانات'),
        content: const Text('سيتم حذف جميع الفواتير والمخزون والوصفات والإنتاج والمبيعات والمشتريات والعملاء والموردين والديون وحركات الصندوق والمصاريف والتقارير والإعدادات. لا يمكن التراجع عن العملية. تأكد من إنشاء نسخة احتياطية قبل المتابعة.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red), onPressed: () => Navigator.pop(ctx, true), child: const Text('تأكيد حذف الكل')),
        ],
      ),
    );
    if (confirmed != true) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    setState(() {
      for (final key in data.keys) { data[key] = <Map<String, dynamic>>[]; }
      data['items']!.add({
        'name': 'كيك خام',
        'type': 'مصنّع',
        'unit': 'سم²',
        'units': <Map<String, dynamic>>[],
        'purchasePrice': 0.0,
        'salePrice': 0.0,
        'isRawCake': true,
        'date': today(),
      });
      settings = defaultSettings();
      tabHistory.clear();
      tab = 0;
    });
    await saveData();
    msg('تم تصفير كافة البيانات. يمكنك البدء من جديد.');
  }

  Future<void> editDisplaySettings() async {
    final current = <String, dynamic>{
      ...defaultDisplaySettings(),
      if (settings['displaySettings'] is Map)
        ...Map<String, dynamic>.from(settings['displaySettings']),
    };
    var draft = Map<String, dynamic>.from(current);

    const palette = <String, Color>{
      'فحمي': Color(0xFF333333),
      'أسود': Color(0xFF111111),
      'رمادي': Color(0xFF666666),
      'أزرق': Color(0xFF245A85),
      'أخضر': Color(0xFF287A55),
      'بني': Color(0xFF805B35),
      'أبيض': Color(0xFFFFFFFF),
      'عاجي': Color(0xFFF8F7F4),
      'رمادي فاتح': Color(0xFFF0F1F3),
      'أزرق فاتح': Color(0xFFEAF1F8),
      'أخضر فاتح': Color(0xFFEAF3EC),
    };

    Color colorFor(String key, Color fallback) =>
        displayColorFromHex(draft[key], fallback: fallback);

    String hexFor(Color color) =>
        '#${color.value.toRadixString(16).substring(2).toUpperCase()}';

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refresh) {
          final dark = draft['darkMode'] == true;

          Widget colorChoices(String key, List<String> names) {
            return Wrap(
              spacing: 9,
              runSpacing: 8,
              children: names.map((name) {
                final color = palette[name]!;
                final selected = colorFor(key, color) == color;
                return InkWell(
                  borderRadius: BorderRadius.circular(22),
                  onTap: () => refresh(() => draft[key] = hexFor(color)),
                  child: Tooltip(
                    message: name,
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected
                              ? Theme.of(dialogContext).colorScheme.primary
                              : Theme.of(dialogContext).dividerColor,
                          width: selected ? 3 : 1,
                        ),
                      ),
                      child: selected
                          ? Icon(
                              Icons.check,
                              size: 18,
                              color: color.computeLuminance() > 0.5
                                  ? Colors.black
                                  : Colors.white,
                            )
                          : null,
                    ),
                  ),
                );
              }).toList(),
            );
          }

          Widget sizeSlider({
            required String title,
            required String key,
            required double min,
            required double max,
          }) {
            final value = ((draft[key] as num?)?.toDouble() ?? min)
                .clamp(min, max)
                .toDouble();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(title)),
                    Text(
                      '${value.toStringAsFixed(0)}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                Slider(
                  value: value,
                  min: min,
                  max: max,
                  divisions: (max - min).round(),
                  label: value.toStringAsFixed(0),
                  onChanged: (next) => refresh(() => draft[key] = next),
                ),
              ],
            );
          }

          return AlertDialog(
            title: const Text('إعدادات العرض'),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('الوضع الليلي'),
                      subtitle: const Text(
                        'ألوان داكنة مريحة للعين مع نصوص واضحة',
                      ),
                      value: dark,
                      onChanged: (value) => refresh(() {
                        draft['darkMode'] = value;
                      }),
                    ),
                    const Divider(),
                    sizeSlider(
                      title: 'حجم خط العناوين',
                      key: 'headingFontSize',
                      min: 14,
                      max: 28,
                    ),
                    sizeSlider(
                      title: 'حجم خط النصوص',
                      key: 'bodyFontSize',
                      min: 11,
                      max: 22,
                    ),
                    const Divider(),
                    Text(
                      'لون خط العناوين',
                      style: Theme.of(dialogContext).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    colorChoices('headingColor', [
                      'فحمي', 'أسود', 'رمادي', 'أزرق', 'أخضر', 'بني',
                    ]),
                    const SizedBox(height: 14),
                    Text(
                      'لون خط النصوص',
                      style: Theme.of(dialogContext).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    colorChoices('bodyColor', [
                      'فحمي', 'أسود', 'رمادي', 'أزرق', 'أخضر', 'بني',
                    ]),
                    const SizedBox(height: 14),
                    Text(
                      'خلفية البرنامج',
                      style: Theme.of(dialogContext).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    colorChoices('backgroundColor', [
                      'أبيض', 'عاجي', 'رمادي فاتح', 'أزرق فاتح', 'أخضر فاتح',
                    ]),
                    if (dark) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'أثناء تفعيل الوضع الليلي تُستخدم لوحة ألوان داكنة تلقائياً، وتبقى اختيارات الألوان محفوظة للعودة إلى الوضع النهاري.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Card(
                      color: dark
                          ? const Color(0xFF252525)
                          : displayColorFromHex(
                              draft['backgroundColor'],
                              fallback: const Color(0xFFF8F7F4),
                            ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'معاينة العنوان',
                              style: TextStyle(
                                fontSize:
                                    (draft['headingFontSize'] as num).toDouble(),
                                fontWeight: FontWeight.bold,
                                color: dark
                                    ? Colors.white
                                    : colorFor(
                                        'headingColor',
                                        const Color(0xFF222222),
                                      ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'هذا مثال على النصوص داخل البرنامج',
                              style: TextStyle(
                                fontSize:
                                    (draft['bodyFontSize'] as num).toDouble(),
                                color: dark
                                    ? const Color(0xFFE0E0E0)
                                    : colorFor(
                                        'bodyColor',
                                        const Color(0xFF333333),
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => refresh(() {
                  draft = defaultDisplaySettings();
                }),
                child: const Text('استعادة الافتراضي'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () async {
                  setState(() {
                    settings['displaySettings'] = Map<String, dynamic>.from(draft);
                  });
                  await saveData();
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                  msg('تم حفظ إعدادات العرض');
                },
                child: const Text('حفظ'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget settingsPage() {
    return ListView(
      children: [
        heading('الإعدادات', 'إعدادات التطبيق مع الحفاظ على السجلات المحاسبية'),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('إعدادات العرض'),
            subtitle: const Text('أحجام الخطوط والألوان وخلفية البرنامج والوضع الليلي'),
            trailing: const Icon(Icons.chevron_left),
            onTap: editDisplaySettings,
          ),
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: Column(
            children: [
              const ListTile(
                leading: Icon(Icons.tune),
                title: Text('الإعدادات العامة'),
                subtitle: Text('العملة، الخانات العشرية، والوحدة الافتراضية'),
              ),
              ListTile(
                title: const Text('تعديل بيانات المتجر'),
                subtitle: Text('${settings['storeName'] ?? 'حلويات عمار'} • ${settings['storePhone'] ?? ''}'),
                trailing: const Icon(Icons.storefront),
                onTap: editStoreDetails,
              ),
              ListTile(
                title: const Text('تنسيق الطباعة'),
                subtitle: const Text('تعديل رأس التقارير وتذييلها وعبارة نهاية الفاتورة'),
                trailing: const Icon(Icons.print_outlined),
                onTap: editReportPrintSettings,
              ),
              ListTile(
                title: const Text('تعديل الإعدادات العامة'),
                trailing: const Icon(Icons.edit),
                onTap: editGeneralSettings,
              ),
              ListTile(
                title: const Text('تخصيص وحدات القياس'),
                subtitle: Text(units.join(' • ')),
                trailing: const Icon(Icons.straighten),
                onTap: editUnitsSetting,
              ),
            ],
          ),
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: Column(
            children: [
              const ListTile(
                leading: Icon(Icons.calendar_month),
                title: Text('إعدادات الأسبوع'),
                subtitle: Text('تحديد اليوم الذي تبدأ منه الفترات الأسبوعية في التقارير والملخصات'),
              ),
              ListTile(
                title: const Text('بداية الأسبوع'),
                trailing: SizedBox(width: 145, child: searchableDropdownField(
                  value: ['السبت', 'الأحد', 'الاثنين'].contains(settings['weekStartDay']) ? settings['weekStartDay'].toString() : 'الاثنين',
                  options: const ['السبت', 'الأحد', 'الاثنين'],
                  decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                  onChanged: (value) async { if (value == null) return; setState(() => settings['weekStartDay'] = value); await saveData(); msg('تم حفظ بداية الأسبوع: $value'); },
                )),
              ),
            ],
          ),
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: Column(
            children: [
              const ListTile(
                leading: Icon(Icons.receipt_long),
                title: Text('إعدادات الفواتير'),
                subtitle: Text('تحديد طريقة الدفع الافتراضية للفواتير الجديدة'),
              ),
              ListTile(
                title: const Text('طريقة الدفع الافتراضية للمشتريات'),
                trailing: SizedBox(width: 145, child: searchableDropdownField(
                  value: ['نقدي', 'آجل'].contains(settings['defaultPurchasePayment']) ? settings['defaultPurchasePayment'].toString() : 'نقدي',
                  options: const ['نقدي', 'آجل'],
                  decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                  onChanged: (value) async { if (value == null) return; setState(() => settings['defaultPurchasePayment'] = value); await saveData(); },
                )),
              ),
              ListTile(
                title: const Text('طريقة القبض الافتراضية للمبيعات'),
                trailing: SizedBox(width: 145, child: searchableDropdownField(
                  value: ['نقدي', 'آجل'].contains(settings['defaultSalePayment']) ? settings['defaultSalePayment'].toString() : 'نقدي',
                  options: const ['نقدي', 'آجل'],
                  decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                  onChanged: (value) async { if (value == null) return; setState(() => settings['defaultSalePayment'] = value); await saveData(); },
                )),
              ),
            ],
          ),
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: Column(
            children: [
              const ListTile(
                leading: Icon(Icons.inventory_2),
                title: Text('إعدادات المخزون والتصنيع'),
                subtitle: Text('الوحدات والتصنيفات وكميات الوصفات'),
              ),
              const ListTile(
                title: Text('التصنيفات الأساسية'),
                subtitle: Text('خام • جاهز • مصنّع • تغليف'),
              ),
              ListTile(
                title: const Text('تخصيص التصنيفات وإضافة تصنيف جديد'),
                subtitle: Text(types.join(' • ')),
                trailing: const Icon(Icons.edit),
                onTap: editTypesSetting,
              ),
              const ListTile(
                title: Text('كمية التصنيع الافتراضية'),
                subtitle: Text('تُجلب من كمية الناتج المحددة داخل الوصفة، ويمكن تعديلها لكل دفعة.'),
              ),
            ],
          ),
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: Column(
            children: [
              const ListTile(
                leading: Icon(Icons.account_balance),
                title: Text('إعدادات الحسابات'),
                subtitle: Text('تُطبق العملة وطريقة الدفع الافتراضية على الإدخالات الجديدة والعرض فقط.'),
              ),
              ListTile(
                title: const Text('النسخ الاحتياطي والاستعادة'),
                subtitle: const Text('النسخ الجديدة تشمل الإعدادات، والنسخ القديمة تبقى قابلة للاستعادة.'),
                trailing: const Icon(Icons.backup),
                onTap: () => changeTab(15, keepPrevious: true),
              ),
            ],
          ),
        ),
        const Card(
          margin: EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('حول التطبيق'),
            subtitle: Text('محاسبة حلويات عمار • تخزين محلي على هذا الجهاز'),
          ),
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: Column(children: [
            const ListTile(
              leading: Icon(Icons.lock_outline),
              title: Text('حماية صفحة الصندوق'),
              subtitle: Text('تُطلب عند إضافة حركة الصندوق أو تعديلها أو حذفها، وتُستخدم أيضاً لتصفير كافة البيانات'),
            ),
            ListTile(
              title: Text((settings['cashPassword']?.toString().isNotEmpty ?? false) ? 'تغيير كلمة مرور الصندوق' : 'تعيين كلمة مرور الصندوق'),
              trailing: const Icon(Icons.password),
              onTap: setCashPassword,
            ),
          ]),
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: ListTile(
            leading: const Icon(Icons.delete_forever, color: Colors.red),
            title: const Text('تصفير كافة البيانات', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
            subtitle: const Text('حذف جميع بيانات التطبيق بعد التحقق من كلمة المرور والتأكيد النهائي'),
            trailing: const Icon(Icons.chevron_left),
            onTap: clearAllData,
          ),
        ),
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'تغيير الإعدادات لا يعدّل الفواتير أو الأرصدة أو الحركات السابقة. تخصيص الوحدات يؤثر على القوائم المستخدمة عند إدخال سجلات جديدة فقط.',
            style: TextStyle(color: Colors.grey),
          ),
        ),
      ],
    );
  }

  // ---------------- التنقل ----------------

  Widget buildPage() {
    switch (tab) {
      case 0:
        return homePage();

      case 1:
        return recordsPage(
          title: 'المشتريات',
          subtitle: 'فواتير المواد الخام والبضائع الجاهزة والتغليف',
          keyName: 'purchases',
          fields: const [
            'type', 'quantity', 'unit', 'price',
            'total', 'payment', 'date'
          ],
          onAdd: addPurchase,
        );

      case 2:
        return inventoryPage();

      case 3:
        return recordsPage(
          title: 'الوصفات',
          subtitle: 'الوصفات ومكوناتها وكميات الناتج المرجعية',
          keyName: 'recipes',
          fields: const ['baseOutput', 'unit', 'date'],
          onAdd: addRecipe,
        );

      case 4:
        return recordsPage(
          title: 'التصنيع',
          subtitle: 'دفعات الإنتاج واستهلاك المواد وتكلفة الدفعة',
          keyName: 'productions',
          fields: const [
            'quantity', 'unit', 'totalCost', 'unitCost', 'note', 'date'
          ],
          onAdd: addProduction,
        );

      case 5:
        return finishedGoodsPage();

      case 6:
        return recordsPage(
          title: 'المبيعات',
          subtitle: 'فواتير البيع النقدي والآجل',
          keyName: 'sales',
          fields: const [
            'type', 'quantity', 'unit', 'price',
            'total', 'payment', 'date'
          ],
          onAdd: addSale,
        );

      case 7:
        return recordsPage(
          title: 'المصاريف',
          subtitle: 'المصاريف التشغيلية والأجور',
          keyName: 'expenses',
          fields: const ['amount', 'payment', 'supplier', 'note', 'date'],
          onAdd: addExpense,
        );

      case 8:
        return debtsPage();

      case 9:
        return cashPage();

      case 10:
        return inventoryAuditPage();

      case 11:
        return reportsPage();

      case 12:
        return partiesPage('customers', 'العملاء');

      case 13:
        return partiesPage('suppliers', 'الموردون');

      case 14:
        return recordsPage(
          title: 'الأصناف',
          subtitle: 'الأسعار الافتراضية والوحدات والتصنيفات',
          keyName: 'items',
          fields: const [
            'type', 'unit', 'purchasePrice', 'salePrice'
          ],
          onAdd: addItem,
        );

      case 15:
        return backupPage();

      case 16:
        return settingsPage();

      case 17:
        return stockIssuesPage();

      default:
        return homePage();
    }
  }

  void changeTab(int index, {bool keepPrevious = false}) {
    if (index == tab) return;
    if (keepPrevious) {
      tabHistory.add(tab);
    } else {
      tabHistory.clear();
    }
    setState(() => tab = index);
  }

  void goBackWithinApp() {
    if (tabHistory.isNotEmpty) {
      final previous = tabHistory.removeLast();
      setState(() => tab = previous);
      return;
    }
    if (tab != 0) {
      setState(() => tab = 0);
      return;
    }
  }

  void openPage(int index) {
    changeTab(index);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        // إذا كانت القائمة الجانبية مفتوحة، فالرجوع يغلقها فقط ولا يغيّر الصفحة.
        if (_scaffoldKey.currentState?.isDrawerOpen == true) {
          _scaffoldKey.currentState?.closeDrawer();
          return;
        }
        if (tabHistory.isNotEmpty || tab != 0) {
          goBackWithinApp();
          return;
        }
        final leave = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('الخروج من التطبيق'),
            content: const Text('هل تريد إغلاق التطبيق؟'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('البقاء')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('خروج')),
            ],
          ),
        );
        if (leave == true && mounted) {
          // Let the platform handle the final app exit after explicit confirmation.
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
      key: _scaffoldKey,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: tab == 0
            ? IconButton(
                tooltip: 'الخيارات',
                icon: const Icon(Icons.menu),
                onPressed: () => _scaffoldKey.currentState?.openDrawer(),
              )
            : IconButton(
                tooltip: 'رجوع',
                icon: const Icon(Icons.arrow_back),
                onPressed: goBackWithinApp,
              ),
        title: Text(pageNames[tab]),
      ),
      drawer: tab == 0 ? Drawer(
        child: SafeArea(
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(22),
                color: const Color(0xFF171717),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.cake,
                        color: Color(0xFFD8BC7B), size: 38),
                    SizedBox(height: 10),
                    Text(
                      'حلويات عمار',
                      style: TextStyle(
                        color: Color(0xFFD8BC7B),
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'إدارة المحل والمحاسبة',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  // ترتيب العرض الجانبي مستقل عن أرقام الصفحات حتى لا تتأثر مسارات التنقل.
                  itemCount: drawerPageOrder.length,
                  itemBuilder: (context, index) {
                    final pageIndex = drawerPageOrder[index];
                    return ListTile(
                      selected: tab == pageIndex,
                      leading: Icon(pageIcons[pageIndex]),
                      title: Text(pageNames[pageIndex]),
                      onTap: () => openPage(pageIndex),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ) : null,
      body: buildPage(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab == 1
            ? 1
            : tab == 2
                ? 2
                : tab == 6
                    ? 3
                    : 0,
        onDestinationSelected: (index) {
          if (index == 0) {
            changeTab(0);
          } else if (index == 1) {
            changeTab(1);
          } else if (index == 2) {
            changeTab(2);
          } else if (index == 3) {
            changeTab(6);
          }
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'الرئيسية',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_cart_outlined),
            selectedIcon: Icon(Icons.shopping_cart),
            label: 'المشتريات',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'المخزون',
          ),
          NavigationDestination(
            icon: Icon(Icons.point_of_sale_outlined),
            selectedIcon: Icon(Icons.point_of_sale),
            label: 'المبيعات',
          ),
        ],
      ),
    ));
  }
}

// ---------------- نطاق الجرد المخصص ----------------

class CustomRangeReport extends StatefulWidget {
  final void Function(DateTime start, DateTime end) onCalculate;
  final DateTime? initialStart;
  final DateTime? initialEnd;

  const CustomRangeReport({
    super.key,
    required this.onCalculate,
    this.initialStart,
    this.initialEnd,
  });

  @override
  State<CustomRangeReport> createState() => _CustomRangeReportState();
}

class _CustomRangeReportState extends State<CustomRangeReport> {
  DateTime? start;
  DateTime? end;

  @override
  void initState() {
    super.initState();
    start = widget.initialStart;
    end = widget.initialEnd;
  }

  Future<void> chooseDate(bool isStart) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart
          ? start ?? DateTime.now()
          : end ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );

    if (picked == null) return;

    setState(() {
      if (isStart) {
        start = picked;
      } else {
        end = picked;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            ListTile(
              title: const Text('من تاريخ'),
              subtitle: Text(
                start?.toIso8601String().substring(0, 10) ??
                    'لم يتم التحديد',
              ),
              trailing: const Icon(Icons.calendar_month),
              onTap: () => chooseDate(true),
            ),
            const Divider(),
            ListTile(
              title: const Text('إلى تاريخ'),
              subtitle: Text(
                end?.toIso8601String().substring(0, 10) ??
                    'لم يتم التحديد',
              ),
              trailing: const Icon(Icons.calendar_month),
              onTap: () => chooseDate(false),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  if (start == null || end == null) {
                    showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        content: const Text('حدد تاريخ البداية والنهاية'),
                        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسناً'))],
                      ),
                    );
                    return;
                  }

                  if (end!.isBefore(start!)) {
                    showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        content: const Text('تاريخ النهاية يجب أن يكون بعد البداية'),
                        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسناً'))],
                      ),
                    );
                    return;
                  }

                  widget.onCalculate(start!, end!);
                },
                icon: const Icon(Icons.search),
                label: const Text('عرض الجرد للفترة المحددة'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FormInput {
  final String key;
  final String label;
  final bool numeric;
  final String? initial;
  final List<String>? options;
  final bool required;
  final bool isDate;
  final String? visibleWhenKey;
  final String? visibleWhenValue;
  final Future<String?> Function()? onAdd;

  const FormInput(
    this.key,
    this.label, {
    this.numeric = false,
    this.initial,
    this.options,
    this.required = true,
    this.isDate = false,
    this.visibleWhenKey,
    this.visibleWhenValue,
    this.onAdd,
  });
}
